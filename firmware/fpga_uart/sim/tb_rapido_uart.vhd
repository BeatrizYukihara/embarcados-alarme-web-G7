-- versao rapida do tb_rapido_uart: MEF_ZONA real com Tcorr curto e um modelo simples
-- da Zona_Geral (tempo de saida de 20 ms, disparo imediato). tempos do controle e da interface reduzidos.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_rapido_uart is
end entity;

architecture sim of tb_rapido_uart is
  constant T_CLK : time := 10 ns;
  constant T_BIT : time := 8680 ns;   -- 115200

  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal fim : boolean := false;

  -- placa
  signal sw_arme, btn_des, btn_rec : std_logic := '0';
  signal btn_casa_n : std_logic := '1';
  signal sw_en : std_logic_vector(3 downto 0) := "1111";
  signal r, u, f : std_logic_vector(3 downto 0) := "0000";

  -- ligacoes internas
  signal armada, rec_deg, alarme, stemp, dtemp, esp32_d : std_logic;
  signal en_z, al_z, deg_z, teste_z : std_logic_vector(3 downto 0);
  type est_arr is array (0 to 3) of std_logic_vector(2 downto 0);
  signal z_est : est_arr;
  signal central_est, origem, ped_acao, ped_zona, resp_mot : std_logic_vector(2 downto 0);
  signal atraso : std_logic_vector(6 downto 0);
  signal ped_valido, resp_valida, resp_aceito : std_logic;
  signal esp_viva, esp_indisp : std_logic;

  -- fios da ESP
  signal uart_tx, uart_rx : std_logic := '1';
  signal hb, modo_deg, esp_reset : std_logic := '0';
  signal hb_liga : boolean := true;

  -- o que a ESP recebeu
  type bytes_t is array (0 to 7) of std_logic_vector(7 downto 0);
  signal est_rx    : bytes_t := (others => (others => '0'));
  signal n_estado  : natural := 0;
  signal n_resp    : natural := 0;
  signal n_nack    : natural := 0;
  signal resp_id_rx, resp_ok_rx, resp_mot_rx, nack_mot_rx : std_logic_vector(7 downto 0) := (others => '0');
  signal n_ped     : natural := 0;
  signal n_reset   : natural := 0;
begin
  clk <= not clk after T_CLK / 2 when not fim;

  -- zonas (MEF_ZONA direto, sem o TOP_BASYS3)
  g_z : for i in 0 to 3 generate
    u_z : entity work.MEF_ZONA
      generic map (Tcorr_CYCLES => 1000)
      port map (
        CLK => clk, RESET => rst,
        ZONA_HABILITADA => en_z(i), CENTRAL => armada, ARM_ACEITO => armada,
        DIAGNOSTICO_OK => '1', SENSOR_R => r(i), SENSOR_U => u(i), FALHA => f(i),
        RECONHECE_DEG => rec_deg, MODO_TESTE => '0',
        INJECAO_R => '0', INJECAO_U => '0', INJECAO_F => '0',
        ALARME => al_z(i), DEGRADACAO => deg_z(i),
        EM_MODO_TESTE => teste_z(i), ESTADO_ZONA => z_est(i));
  end generate;

  -- modelo da Zona_Geral: stemp 20 ms depois do arme, alarme com qualquer AL
  process
  begin
    alarme <= '0';  stemp <= '0';
    wait until armada = '1';
    stemp <= '1';
    wait until armada = '0' for 20 ms;
    stemp <= '0';
    while armada = '1' loop
      if al_z /= "0000" then alarme <= '1'; end if;
      wait on armada, al_z;
    end loop;
    if fim then wait; end if;
  end process;

  u_ctl : entity work.controle_central
    generic map (DEBOUNCE_MS => 2, PARTIDA_MS => 10, RECONHECE_MS => 5)
    port map (
      clk => clk, rst => rst,
      SW_ARME => sw_arme, BTN_DESARME => btn_des, BTN_DESARME_N => btn_casa_n,
      BTN_RECONHECE => btn_rec, SW_EN => sw_en, SEL_ATRASO => "00",
      ALARME_CENTRAL => alarme, STEMP => stemp,
      PED_VALIDO => ped_valido, PED_ACAO => ped_acao, PED_ZONA => ped_zona,
      RESP_VALIDA => resp_valida, RESP_ACEITO => resp_aceito, RESP_MOTIVO => resp_mot,
      ARMADA => armada, EN_Z => en_z, RECONHECE_DEG => rec_deg,
      CENTRAL_EST => central_est, ORIGEM => origem, ATRASO_S => atraso, ISO_REMOTO => open);

  u_esp : entity work.esp32_uart
    generic map (PERIODO_MS => 5, HB_TIMEOUT_MS => 10, BOOT_MS => 3, PULSO_RESET_MS => 1)
    port map (
      clk => clk, rst => rst,
      CENTRAL_EST => central_est, ORIGEM => origem, ATRASO_S => atraso, SIRENE => alarme,
      ZONA1_EST => z_est(0), ZONA2_EST => z_est(1), ZONA3_EST => z_est(2), ZONA4_EST => z_est(3),
      TESTE_Z => teste_z, DEG_Z => deg_z, F_Z => f, EN_Z => en_z,
      PED_VALIDO => ped_valido, PED_ACAO => ped_acao, PED_ZONA => ped_zona,
      RESP_VALIDA => resp_valida, RESP_ACEITO => resp_aceito, RESP_MOTIVO => resp_mot,
      ESP_VIVA => esp_viva, ESP_INDISPONIVEL => esp_indisp,
      UART_TX => uart_tx, UART_RX => uart_rx, ESP_HEARTBEAT => hb,
      ESP_MODO_DEGRADADO => modo_deg, ESP_RESET => esp_reset);

  -- heartbeat da ESP: alterna a cada 5 ms
  process
  begin
    wait for 1 ms;
    if hb_liga then hb <= not hb; end if;
    if fim then wait; end if;
  end process;

  process (ped_valido, esp_reset)
  begin
    if rising_edge(ped_valido) then n_ped <= n_ped + 1; end if;
    if rising_edge(esp_reset) then n_reset <= n_reset + 1; end if;
  end process;

  -- receptor da ESP: decodifica os quadros que o FPGA manda
  process
    variable b : std_logic_vector(7 downto 0);
    variable buf : bytes_t;
    variable tipo, tam, chk : std_logic_vector(7 downto 0);
    variable p : integer := -1;   -- -1 espera A5, 0 tipo, 1 tam, 2.. dados, chk
    variable n : integer;
  begin
    wait until falling_edge(uart_tx);
    wait for T_BIT / 2;
    if uart_tx = '0' then
      for i in 0 to 7 loop
        wait for T_BIT;
        b(i) := uart_tx;
      end loop;
      wait for T_BIT;
      if uart_tx = '1' then
        if p = -1 then
          if b = x"A5" then p := 0; end if;
        elsif p = 0 then
          tipo := b;  chk := b;  p := 1;
        elsif p = 1 then
          tam := b;  chk := chk xor b;  n := 0;
          if unsigned(b) = 0 then p := 3; else p := 2; end if;
        elsif p = 2 then
          buf(n) := b;  chk := chk xor b;  n := n + 1;
          if n = to_integer(unsigned(tam)) then p := 3; end if;
        else
          if b = chk then
            if tipo = x"01" then
              est_rx <= buf;  n_estado <= n_estado + 1;
            elsif tipo = x"02" then
              resp_id_rx <= buf(0);  resp_ok_rx <= buf(1);  resp_mot_rx <= buf(2);
              n_resp <= n_resp + 1;
            elsif tipo = x"03" then
              nack_mot_rx <= buf(0);  n_nack <= n_nack + 1;
            end if;
          else
            report "ESP: checksum errado no quadro do FPGA" severity error;
          end if;
          p := -1;
        end if;
      end if;
    end if;
  end process;

  -- roteiro
  process
    variable nf : natural := 0;
    procedure byte_tx(v : std_logic_vector(7 downto 0); stop : std_logic := '1') is
    begin
      uart_rx <= '0';  wait for T_BIT;
      for i in 0 to 7 loop
        uart_rx <= v(i);  wait for T_BIT;
      end loop;
      uart_rx <= stop;  wait for T_BIT;
      uart_rx <= '1';   wait for T_BIT;
    end procedure;

    procedure pedido(id, acao, zona : natural) is
      variable a, b, c : std_logic_vector(7 downto 0);
    begin
      a := std_logic_vector(to_unsigned(id, 8));
      b := std_logic_vector(to_unsigned(acao, 8));
      c := std_logic_vector(to_unsigned(zona, 8));
      byte_tx(x"A5"); byte_tx(x"10"); byte_tx(x"03");
      byte_tx(a); byte_tx(b); byte_tx(c);
      byte_tx(x"10" xor x"03" xor a xor b xor c);
    end procedure;

    procedure confere(cond : boolean; msg : string) is
    begin
      if cond then
        report "ok: " & msg;
      else
        report "FALHOU: " & msg severity error;
        nf := nf + 1;
      end if;
    end procedure;

    -- manda o pedido e espera a resposta (ate 5 ms)
    procedure pede(id, acao, zona : natural; ok, mot : natural; msg : string) is
      variable antes : natural;
    begin
      antes := n_resp;
      pedido(id, acao, zona);
      wait until n_resp /= antes for 5 ms;
      confere(n_resp /= antes and to_integer(unsigned(resp_id_rx)) = id
              and to_integer(unsigned(resp_ok_rx)) = ok
              and to_integer(unsigned(resp_mot_rx)) = mot, msg);
    end procedure;

    procedure espera_estado is
      variable antes : natural;
    begin
      antes := n_estado;
      wait until n_estado >= antes + 2 for 30 ms;
    end procedure;

    function central(e : bytes_t) return natural is
    begin return to_integer(unsigned(e(0)(2 downto 0))); end function;
    function zona(e : bytes_t; i : natural) return natural is
    begin return to_integer(unsigned(e(i)(2 downto 0))); end function;

    variable antes : natural;
  begin
    wait for 1 us;
    rst <= '0';
    wait for 20 ms;   -- partida do controle_central + boot do supervisor

    espera_estado;
    confere(n_estado > 0 and central(est_rx) = 0, "estado inicial: central DESARMADA");
    confere(zona(est_rx, 1) = 1 and zona(est_rx, 2) = 1 and zona(est_rx, 3) = 1 and zona(est_rx, 4) = 1,
            "zonas habilitadas em MONITORA");
    confere(to_integer(unsigned(est_rx(7))) = 15, "atraso informado = 15 s (SW1/SW2 = 00)");
    confere(esp_viva = '1', "heartbeat visto, ESP viva");

    -- arme pela ESP
    pede(1, 1, 0, 1, 0, "pedido 1 armar: aceito");
    espera_estado;
    confere(central(est_rx) = 1, "central ARMANDO (tempo de saida)");
    confere(zona(est_rx, 2) = 2, "zona 2 em VIGIA");
    confere(to_integer(unsigned(est_rx(6)(2 downto 0))) = 1, "origem = ESP");

    -- reenvio com o mesmo id
    antes := n_ped;
    pede(1, 1, 0, 1, 0, "pedido 1 repetido: mesma resposta");
    confere(n_ped = antes, "pedido repetido nao chegou ao controle_central");

    pede(2, 2, 0, 0, 2, "pedido 2 desarmar pela ESP: recusado (motivo 2)");
    pede(3, 3, 3, 0, 1, "pedido 3 isolar Z3 armada: recusado (motivo 1)");
    pede(9, 3, 7, 0, 3, "pedido 9 zona 7: recusado (motivo 3)");

    -- erros de comunicacao
    antes := n_nack;
    byte_tx(x"A5"); byte_tx(x"10"); byte_tx(x"03");
    byte_tx(x"0A"); byte_tx(x"01"); byte_tx(x"00"); byte_tx(x"FF");
    wait until n_nack /= antes for 5 ms;
    confere(n_nack = antes + 1 and nack_mot_rx = x"01", "checksum errado: NACK 1");

    antes := n_nack;
    byte_tx(x"A5"); byte_tx(x"20"); byte_tx(x"00"); byte_tx(x"20");
    wait until n_nack /= antes for 5 ms;
    confere(n_nack = antes + 1 and nack_mot_rx = x"02", "tipo desconhecido: NACK 2");

    antes := n_nack;
    byte_tx(x"A5"); byte_tx(x"10"); byte_tx(x"03");
    wait until n_nack /= antes for 10 ms;
    confere(n_nack = antes + 1 and nack_mot_rx = x"01", "quadro cortado no meio: NACK 1 por timeout");

    byte_tx(x"55", '0');   -- byte com stop bit errado
    pede(4, 1, 0, 0, 1, "depois de ruido, pedido 4 volta a ser entendido (ja armada: motivo 1)");

    -- fim do tempo de saida (1,5 s no temporizador atual)
    wait until central_est = "010" for 100 ms;
    espera_estado;
    confere(central(est_rx) = 2, "central ARMADA depois do tempo de saida");

    -- invasao na zona 2 (imediata na unidade_controle)
    r(1) <= '1';  u(1) <= '1';
    wait for 2 ms;
    espera_estado;
    confere(zona(est_rx, 2) = 4, "zona 2 em AL_NORMAL (RU = 11)");
    wait until alarme = '1' for 50 ms;
    espera_estado;
    confere(central(est_rx) = 4 and est_rx(0)(7) = '1', "central em DISPARO com sirene");
    r(1) <= '0';  u(1) <= '0';

    -- desarme pelo botao fisico
    btn_des <= '1';  wait for 6 ms;  btn_des <= '0';
    espera_estado;
    confere(central(est_rx) = 0, "botao: central DESARMADA");
    confere(to_integer(unsigned(est_rx(6)(2 downto 0))) = 2, "origem = botao");
    confere(zona(est_rx, 2) = 1, "zona 2 de volta em MONITORA");

    -- isolamento remoto
    pede(5, 3, 3, 1, 0, "pedido 5 isolar Z3 desarmada: aceito");
    espera_estado;
    confere(zona(est_rx, 3) = 0 and est_rx(6)(6) = '0', "zona 3 ISOLADA e EN_Z3 = 0");
    confere(modo_deg = '1', "MODO_DEGRADADO = 1 com zona isolada");
    pede(6, 4, 3, 1, 0, "pedido 6 reintegrar Z3: aceito");
    espera_estado;
    confere(zona(est_rx, 3) = 1 and modo_deg = '0', "zona 3 em MONITORA e MODO_DEGRADADO = 0");

    -- isola de novo e devolve pela chave local
    pede(10, 3, 1, 1, 0, "pedido 10 isolar Z1: aceito");
    sw_en(0) <= '0';  wait for 5 ms;  sw_en(0) <= '1';
    espera_estado;
    confere(zona(est_rx, 1) = 1, "baixar e subir SW3 reintegra a Z1 isolada pela ESP");

    -- arme pela chave e AL_DEG por falha na zona 4
    sw_arme <= '1';
    wait for 6 ms;
    espera_estado;
    confere(central(est_rx) = 1 and to_integer(unsigned(est_rx(6)(2 downto 0))) = 3, "SW15: ARMANDO, origem chave");
    wait until central_est = "010" for 100 ms;
    f(3) <= '1';  r(3) <= '1';
    wait for 2 ms;
    espera_estado;
    confere(zona(est_rx, 4) = 5 and est_rx(5)(7) = '1', "zona 4 em AL_DEG com DEG = 1 (F = 1)");
    sw_arme <= '0';
    wait for 6 ms;
    f(3) <= '0';  r(3) <= '0';
    espera_estado;
    confere(central(est_rx) = 0, "SW15 abaixada: DESARMADA");
    confere(zona(est_rx, 4) = 5, "zona 4 continua em AL_DEG ate reconhecer");
    pede(7, 5, 0, 1, 0, "pedido 7 reconhecer DEG: aceito");
    espera_estado;
    confere(zona(est_rx, 4) = 1, "zona 4 volta para MONITORA depois do reconhecimento");

    -- ESP para de mandar heartbeat
    hb_liga <= false;
    antes := n_reset;
    wait until n_reset /= antes for 30 ms;
    confere(n_reset = antes + 1, "sem heartbeat: FPGA pulsa ESP_RESET");
    pede(8, 1, 0, 0, 4, "pedido 8 com ESP sem heartbeat: recusado (motivo 4)");
    sw_arme <= '1';
    wait for 6 ms;
    confere(armada = '1', "sem ESP o arme local continua funcionando");
    sw_arme <= '0';
    wait for 6 ms;
    confere(armada = '0', "sem ESP o desarme local continua funcionando");

    report "fim da simulacao: " & integer'image(nf) & " falha(s)";
    fim <= true;
    wait;
  end process;
end architecture;
