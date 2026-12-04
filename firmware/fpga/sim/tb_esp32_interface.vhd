-- Testbench da interface FPGA <-> ESP32.
-- Modela a ESP32 como o firmware faz (fpga_if.cpp): lê quadros com handshake de 4 fases,
-- confere o checksum, manda pedidos e gera heartbeat. Clock reduzido (100 kHz) para a
-- simulação ficar rápida; os tempos em ms são os reais.
--   ghdl -a ../src/*.vhd tb_esp32_interface.vhd && ghdl -r tb_esp32_interface --stop-time=40sec
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_esp32_interface is
end entity;

architecture sim of tb_esp32_interface is
  constant T_CLK : time := 10 us;   -- 100 kHz

  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal fim : boolean := false;

  -- estado do alarme (o TB faz o papel da central)
  signal central_est : std_logic_vector(2 downto 0) := "000";
  signal sirene      : std_logic := '0';
  signal z1, z2, z3, z4 : std_logic_vector(2 downto 0) := "001";
  signal teste_z, f_z, deg_z : std_logic_vector(3 downto 0) := "0000";
  signal origem      : std_logic_vector(2 downto 0) := "000";
  signal atraso      : std_logic_vector(6 downto 0) := std_logic_vector(to_unsigned(30, 7));
  signal sw_en       : std_logic_vector(3 downto 0) := "1111";

  signal en_z, iso_remoto : std_logic_vector(3 downto 0);
  signal ped_armar, ped_desarmar, esp_viva, esp_indisp, quadro_ok : std_logic;

  -- pinos
  signal dados : std_logic_vector(3 downto 0);
  signal req, cmd_ack, cmd_res, modo_deg, esp_reset : std_logic;
  signal ack, arm_req, dis_req, iso_req, iso_sent, hb : std_logic := '0';
  signal iso_zona : std_logic_vector(1 downto 0) := "00";

  -- modelo da ESP
  signal esp_rodando : boolean := true;    -- false = "travou" (sem heartbeat e sem ACK)
  type nib_arr is array (0 to 9) of std_logic_vector(3 downto 0);
  signal ult_quadro  : nib_arr := (others => x"0");
  signal n_quadros, n_ruins : natural := 0;
  signal n_armar, n_desarmar, n_resets : natural := 0;
  signal largura_reset : time := 0 ns;
  signal erros : natural := 0;
begin
  clk <= not clk after T_CLK/2 when not fim;

  dut : entity work.esp32_interface
    generic map (CLK_HZ => 100000, PERIODO_MS => 500, HB_TIMEOUT_MS => 2000,
                 BOOT_MS => 1000, PULSO_RESET_MS => 100)
    port map (
      clk => clk, rst => rst,
      CENTRAL_EST => central_est, SIRENE => sirene,
      ZONA1_EST => z1, ZONA2_EST => z2, ZONA3_EST => z3, ZONA4_EST => z4,
      TESTE_Z => teste_z, F_Z => f_z, DEG_Z => deg_z, ORIGEM => origem, ATRASO_S => atraso,
      SW_EN => sw_en, EN_Z => en_z,
      PED_ARMAR => ped_armar, PED_DESARMAR => ped_desarmar, ISO_REMOTO => iso_remoto,
      ESP_VIVA => esp_viva, ESP_INDISPONIVEL => esp_indisp, QUADRO_OK => quadro_ok,
      ESP_DADOS => dados, ESP_REQ => req, ESP_ACK => ack,
      ESP_ARM_REQ => arm_req, ESP_DISARM_REQ => dis_req, ESP_ISO_REQ => iso_req,
      ESP_ISO_ZONA => iso_zona, ESP_ISO_SENTIDO => iso_sent, ESP_HEARTBEAT => hb,
      ESP_CMD_ACK => cmd_ack, ESP_CMD_RES => cmd_res,
      ESP_MODO_DEGRADADO => modo_deg, ESP_RESET => esp_reset);

  -- ===== ESP: heartbeat a cada 250 ms (só se a "tarefa" está rodando e fora de reset) =====
  p_hb : process
  begin
    wait for 250 ms;
    if esp_rodando and esp_reset = '0' then hb <= not hb; end if;
    if fim then wait; end if;
  end process;

  -- ===== ESP: leitor de quadros (igual a lerQuadro do firmware) =====
  p_leitor : process
    variable n : nib_arr;
    variable x : std_logic_vector(3 downto 0);
    variable ok : boolean;
  begin
    ack <= '0';
    loop
      if not esp_rodando then
        ack <= '0';
        wait until esp_rodando;
      end if;
      ok := true;
      for i in 0 to 9 loop
        if req = '0' then
          if i = 0 then
            wait until req = '1' or not esp_rodando;
          else
            wait until req = '1' for 5 ms;          -- ENTRE_NIBBLES_MS
          end if;
        end if;
        if req = '0' or not esp_rodando then ok := false; exit; end if;
        wait for 20 us;                              -- ISR + leitura
        n(i) := dados;
        ack <= '1';
        wait until req = '0' for 2 ms;               -- NIBBLE_TIMEOUT_US
        if req = '1' then ack <= '0'; ok := false; exit; end if;
        wait for 5 us;
        ack <= '0';
      end loop;
      if ok then
        x := x"0";
        for i in 0 to 9 loop x := x xor n(i); end loop;
        if x = x"0" then
          ult_quadro <= n;
          n_quadros  <= n_quadros + 1;
        else
          n_ruins <= n_ruins + 1;
        end if;
      elsif esp_rodando then
        n_ruins <= n_ruins + 1;
      end if;
    end loop;
  end process;

  -- ===== contadores de pulsos =====
  p_cont : process (clk)
  begin
    if rising_edge(clk) then
      if ped_armar = '1' then n_armar <= n_armar + 1; end if;
      if ped_desarmar = '1' then n_desarmar <= n_desarmar + 1; end if;
    end if;
  end process;

  p_reset : process
    variable t0 : time;
  begin
    wait until esp_reset = '1';
    t0 := now;
    n_resets <= n_resets + 1;
    wait until esp_reset = '0';
    largura_reset <= now - t0;
  end process;

  -- ===== roteiro =====
  p_main : process
    -- pedido como pedirAoFpga(): sobe REQ, espera CMD_ACK até 2 s, lê CMD_RES, baixa REQ
    procedure pedir(tipo : in integer; zona : in integer; isolar : in std_logic;
                    teve_ack : out boolean; aceito : out boolean) is
    begin
      teve_ack := false; aceito := false;
      if tipo = 2 then
        iso_zona <= std_logic_vector(to_unsigned(zona - 1, 2));
        iso_sent <= isolar;
        wait for 1 ms;
      end if;
      case tipo is
        when 0 => arm_req <= '1';
        when 1 => dis_req <= '1';
        when others => iso_req <= '1';
      end case;
      wait until cmd_ack = '1' for 2 sec;
      if cmd_ack = '1' then
        teve_ack := true;
        aceito := (cmd_res = '1');
      end if;
      arm_req <= '0'; dis_req <= '0'; iso_req <= '0';
      if cmd_ack = '1' then wait until cmd_ack = '0' for 500 ms; end if;
      iso_zona <= "00"; iso_sent <= '0';
      wait for 1 ms;
    end procedure;

    procedure checa(c : in boolean; msg : in string) is
    begin
      if c then
        report "ok   : " & msg;
      else
        report "FALHA: " & msg severity error;
        erros <= erros + 1;
      end if;
      wait for 0 ns;
    end procedure;

    variable a, r : boolean;
    variable q0 : natural;
  begin
    -- ARM_REQ já está alto quando o FPGA sai do reset: tem que ser ignorado
    arm_req <= '1';
    wait for 1 ms;
    rst <= '0';
    wait until esp_viva = '1' for 3 sec;
    checa(esp_viva = '1', "ESP viva depois do boot");
    wait for 50 ms;
    checa(cmd_ack = '0' and n_armar = 0, "REQ que já estava alto no reset foi ignorado");
    arm_req <= '0';
    wait for 10 ms;

    -- quadros periódicos
    q0 := n_quadros;
    wait for 1100 ms;
    checa(n_quadros - q0 >= 2, "pelo menos 1 quadro a cada 0,5 s (" & integer'image(n_quadros - q0) & " em 1,1 s)");
    checa(ult_quadro(0) = x"0" and ult_quadro(1) = x"1" and ult_quadro(7) = x"1"
          and ult_quadro(8) = x"E", "conteúdo: central 0, zona MONITORA, atraso 30 s");

    -- mudança vai rápido (não espera o período)
    wait for 100 ms;
    z2 <= "100"; teste_z <= "0010"; f_z <= "1000"; deg_z <= "1000"; origem <= "010";
    wait for 30 ms;
    checa(ult_quadro(2) = x"C" and ult_quadro(5) = x"8" and ult_quadro(6) = x"2",
          "mudança chega em < 30 ms (zona 2 AL_NORMAL + teste, F_Z4, origem botão)");
    checa(modo_deg = '1', "MODO_DEGRADADO = 1 com DEG_Z4");
    z2 <= "001"; teste_z <= "0000"; f_z <= "0000"; deg_z <= "0000";

    -- armar com a central desarmada: aceito e gera PED_ARMAR
    pedir(0, 0, '0', a, r);
    checa(a and r and n_armar = 1, "ARMAR com central desarmada: aceito, 1 pulso PED_ARMAR");
    central_est <= "010";  sirene <= '0';  origem <= "001";
    wait for 30 ms;
    checa(ult_quadro(0) = x"2" and ult_quadro(6) = x"1", "quadro mostra ARMADA, origem comando ESP");

    -- armar de novo: recusado
    pedir(0, 0, '0', a, r);
    checa(a and not r and n_armar = 1, "ARMAR com central armada: recusado");

    -- desarmar pela ESP: sempre recusado
    pedir(1, 0, '0', a, r);
    checa(a and not r and n_desarmar = 0, "DESARMAR pela ESP: recusado (desarme só no botão)");

    -- isolar com a central armada: recusado
    pedir(2, 3, '1', a, r);
    checa(a and not r and en_z = "1111", "ISOLAR com central armada: recusado");

    -- desarma pelo botão (TB) e isola a zona 3
    central_est <= "000"; origem <= "010";
    wait for 10 ms;
    pedir(2, 3, '1', a, r);
    checa(a and r and iso_remoto = "0100" and en_z = "1011", "ISOLAR zona 3 desarmada: EN_Z3 = 0");
    sw_en <= "0111";
    wait for 1 ms;
    checa(en_z = "0011", "chave da placa continua isolando a zona 4 sozinha");
    sw_en <= "1111";
    pedir(2, 3, '0', a, r);
    checa(a and r and iso_remoto = "0000" and en_z = "1111", "REINTEGRAR zona 3");

    -- ESP trava: sem heartbeat e sem ACK
    esp_rodando <= false;
    wait for 2500 ms;
    checa(n_resets = 1, "1º reset da ESP depois de ~2 s sem heartbeat");
    checa(largura_reset > 95 ms and largura_reset < 105 ms, "pulso de reset ~100 ms");
    checa(central_est = "000", "central não mudou");
    -- pedido com a ESP morta: ninguém responde
    pedir(0, 0, '0', a, r);
    checa(not a and n_armar = 1, "pedido com ESP sem heartbeat é ignorado");
    wait for 10 sec;
    checa(n_resets = 3 and esp_indisp = '1', "parou depois de 3 tentativas, ESP_INDISPONIVEL = 1");
    wait for 4 sec;
    checa(n_resets = 3, "não tenta uma 4ª vez");

    -- ESP volta (resetada na mão)
    esp_rodando <= true;
    wait for 600 ms;
    checa(esp_indisp = '0' and esp_viva = '1', "heartbeat voltou: ESP viva de novo");
    q0 := n_quadros;
    wait for 1100 ms;
    checa(n_quadros - q0 >= 2, "quadros voltaram");
    pedir(0, 0, '0', a, r);
    checa(a and r and n_armar = 2, "ARMAR funciona de novo");

    -- atraso fora da faixa vai saturado em 120
    atraso <= std_logic_vector(to_unsigned(127, 7));
    wait for 30 ms;
    checa(ult_quadro(7) = x"7" and ult_quadro(8) = x"8", "atraso > 120 sai como 120");

    report "quadros bons: " & integer'image(n_quadros) & ", ruins: " & integer'image(n_ruins);
    if erros = 0 then
      report "TB TERMINOU: TODOS OS TESTES PASSARAM";
    else
      report "TB TERMINOU COM " & integer'image(erros) & " FALHA(S)" severity error;
    end if;
    fim <= true;
    wait;
  end process;
end architecture;
