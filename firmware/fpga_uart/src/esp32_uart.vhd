-- interface Basys 3 <-> ESP32 por UART (topo para o block design)
-- so transporta: quem aceita ou recusa os pedidos e o controle_central.
-- heartbeat, MODO_DEGRADADO e reset da ESP continuam em fios proprios (slide 18:
-- diagnostico separado da comunicacao), entao uma UART travada nao esconde a ESP morta.
--
-- quadro: A5 | tipo | tam | dados | chk (xor de tipo..dados), 115200 8N1
--   ESP -> FPGA: 0x10 PEDIDO   id, acao, zona
--   FPGA -> ESP: 0x01 ESTADO, 0x02 RESPOSTA, 0x03 NACK (ver esp_uart_quadro_tx)
-- pedido com o mesmo id do anterior nao e executado de novo: so repete a resposta.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity esp32_uart is
  generic (
    CLK_HZ         : positive := 100000000;
    BAUD           : positive := 115200;
    PERIODO_MS     : positive := 250;
    HB_TIMEOUT_MS  : positive := 2000;
    BOOT_MS        : positive := 5000;
    PULSO_RESET_MS : positive := 100
  );
  port (
    clk              : in  std_logic;
    rst              : in  std_logic;

    -- estado do alarme
    CENTRAL_EST      : in  std_logic_vector(2 downto 0);
    ORIGEM           : in  std_logic_vector(2 downto 0);
    ATRASO_S         : in  std_logic_vector(6 downto 0);
    SIRENE           : in  std_logic;
    ZONA1_EST        : in  std_logic_vector(2 downto 0);
    ZONA2_EST        : in  std_logic_vector(2 downto 0);
    ZONA3_EST        : in  std_logic_vector(2 downto 0);
    ZONA4_EST        : in  std_logic_vector(2 downto 0);
    TESTE_Z          : in  std_logic_vector(3 downto 0);
    DEG_Z            : in  std_logic_vector(3 downto 0);
    F_Z              : in  std_logic_vector(3 downto 0);
    EN_Z             : in  std_logic_vector(3 downto 0);

    -- pedidos para o controle_central
    PED_VALIDO       : out std_logic;
    PED_ACAO         : out std_logic_vector(2 downto 0);
    PED_ZONA         : out std_logic_vector(2 downto 0);
    RESP_VALIDA      : in  std_logic;
    RESP_ACEITO      : in  std_logic;
    RESP_MOTIVO      : in  std_logic_vector(2 downto 0);

    ESP_VIVA         : out std_logic;
    ESP_INDISPONIVEL : out std_logic;

    -- pinos
    UART_TX          : out std_logic;   -- FPGA -> RX2 da ESP
    UART_RX          : in  std_logic;   -- TX2 da ESP -> FPGA
    ESP_HEARTBEAT    : in  std_logic;
    ESP_MODO_DEGRADADO : out std_logic;
    ESP_RESET        : out std_logic
  );
  attribute X_INTERFACE_INFO : string;
  attribute X_INTERFACE_PARAMETER : string;
  attribute X_INTERFACE_INFO of rst : signal is "xilinx.com:signal:reset:1.0 rst RST";
  attribute X_INTERFACE_PARAMETER of rst : signal is "POLARITY ACTIVE_HIGH";
end entity;

architecture rtl of esp32_uart is
  constant DIV_MS : positive := CLK_HZ / 1000;

  signal rst_s   : std_logic_vector(0 downto 0);
  signal rst_i   : std_logic;
  signal div     : unsigned(19 downto 0) := (others => '0');
  signal tick_ms : std_logic := '0';
  signal hb_s    : std_logic_vector(0 downto 0);

  signal rx_byte : std_logic_vector(7 downto 0);
  signal rx_ok, rx_err : std_logic;
  signal tx_dado : std_logic_vector(7 downto 0);
  signal tx_env, tx_ocup : std_logic;

  signal q_ok, q_erro : std_logic;
  signal q_tipo  : std_logic_vector(7 downto 0);
  signal q_tam   : unsigned(7 downto 0);
  signal q_dados : std_logic_vector(31 downto 0);

  signal estado  : std_logic_vector(63 downto 0);
  signal viva, viva_ant : std_logic := '0';

  -- tratamento do pedido
  type ped_t is (H_LIVRE, H_ESPERA);
  signal hst : ped_t := H_LIVRE;
  signal id_atual  : std_logic_vector(7 downto 0) := (others => '0');
  signal ult_id    : std_logic_vector(7 downto 0) := (others => '0');
  signal ult_ok    : std_logic := '0';
  signal ult_mot   : std_logic_vector(2 downto 0) := (others => '0');
  signal tem_ult   : std_logic := '0';
  signal resp_req  : std_logic := '0';
  signal resp_id   : std_logic_vector(7 downto 0) := (others => '0');
  signal resp_ok   : std_logic := '0';
  signal resp_mot  : std_logic_vector(2 downto 0) := (others => '0');
  signal nack_req  : std_logic := '0';
  signal nack_mot  : std_logic_vector(1 downto 0) := (others => '0');
  signal r_ped     : std_logic := '0';
  signal r_acao, r_zona : std_logic_vector(2 downto 0) := (others => '0');
  signal r_deg     : std_logic := '0';
begin
  u_rst : entity work.sinc_2ff
    generic map (N => 1, VAL_RESET => '1')
    port map (clk => clk, rst => '0', d(0) => rst, q => rst_s);
  rst_i <= rst_s(0);

  process (clk)
  begin
    if rising_edge(clk) then
      tick_ms <= '0';
      if rst_i = '1' then
        div <= (others => '0');
      elsif div = DIV_MS - 1 then
        div     <= (others => '0');
        tick_ms <= '1';
      else
        div <= div + 1;
      end if;
    end if;
  end process;

  u_rx : entity work.uart_rx
    generic map (CLK_HZ => CLK_HZ, BAUD => BAUD)
    port map (clk => clk, rst => rst_i, rx => UART_RX,
              dado => rx_byte, valido => rx_ok, erro_quadro => rx_err);

  u_tx : entity work.uart_tx
    generic map (CLK_HZ => CLK_HZ, BAUD => BAUD)
    port map (clk => clk, rst => rst_i, dado => tx_dado, enviar => tx_env,
              ocupado => tx_ocup, tx => UART_TX);

  u_qrx : entity work.esp_uart_quadro_rx
    port map (clk => clk, rst => rst_i, tick_ms => tick_ms,
              byte => rx_byte, byte_ok => rx_ok, byte_err => rx_err,
              q_ok => q_ok, q_erro => q_erro, q_tipo => q_tipo,
              q_tam => q_tam, q_dados => q_dados);

  -- quadro de estado (8 bytes)
  estado <= ('0' & ATRASO_S)
            & (EN_Z & '0' & ORIGEM)
            & (DEG_Z & F_Z)
            & ("0000" & TESTE_Z(3) & ZONA4_EST)
            & ("0000" & TESTE_Z(2) & ZONA3_EST)
            & ("0000" & TESTE_Z(1) & ZONA2_EST)
            & ("0000" & TESTE_Z(0) & ZONA1_EST)
            & (SIRENE & "0000" & CENTRAL_EST);

  u_qtx : entity work.esp_uart_quadro_tx
    generic map (PERIODO_MS => PERIODO_MS)
    port map (clk => clk, rst => rst_i, tick_ms => tick_ms, estado => estado,
              resp_req => resp_req, resp_id => resp_id, resp_ok => resp_ok,
              resp_mot => resp_mot, nack_req => nack_req, nack_mot => nack_mot,
              tx_dado => tx_dado, tx_enviar => tx_env, tx_ocup => tx_ocup);

  u_hb : entity work.sinc_2ff
    generic map (N => 1, VAL_RESET => '0')
    port map (clk => clk, rst => rst_i, d(0) => ESP_HEARTBEAT, q => hb_s);

  u_sup : entity work.esp_supervisor
    generic map (HB_TIMEOUT_MS => HB_TIMEOUT_MS, PULSO_MS => PULSO_RESET_MS,
                 BOOT_MS => BOOT_MS)
    port map (clk => clk, rst => rst_i, tick_ms => tick_ms, heartbeat => hb_s(0),
              esp_reset => ESP_RESET, esp_viva => viva,
              esp_indisponivel => ESP_INDISPONIVEL, tentativas => open);

  -- pedidos
  process (clk)
  begin
    if rising_edge(clk) then
      resp_req <= '0';
      nack_req <= '0';
      r_ped    <= '0';
      viva_ant <= viva;
      if rst_i = '1' then
        hst     <= H_LIVRE;
        tem_ult <= '0';
      else
        -- ESP reiniciou: o proximo id e novo mesmo que repita o numero
        if viva = '0' and viva_ant = '1' then
          tem_ult <= '0';
        end if;

        case hst is
          when H_LIVRE =>
            if q_erro = '1' then
              nack_req <= '1';  nack_mot <= "01";
            elsif q_ok = '1' then
              if q_tipo /= x"10" or q_tam /= 3 or q_dados(7 downto 0) = x"00"
                 or q_dados(15 downto 11) /= "00000" or q_dados(23 downto 19) /= "00000" then
                nack_req <= '1';  nack_mot <= "10";
              elsif tem_ult = '1' and q_dados(7 downto 0) = ult_id then
                -- reenvio: devolve o resultado conhecido sem executar
                resp_req <= '1';
                resp_id  <= ult_id;  resp_ok <= ult_ok;  resp_mot <= ult_mot;
              elsif viva = '0' then
                resp_req <= '1';
                resp_id  <= q_dados(7 downto 0);  resp_ok <= '0';  resp_mot <= "100";
              else
                id_atual <= q_dados(7 downto 0);
                r_acao   <= q_dados(10 downto 8);
                r_zona   <= q_dados(18 downto 16);
                r_ped    <= '1';
                hst      <= H_ESPERA;
              end if;
            end if;

          when H_ESPERA =>
            if RESP_VALIDA = '1' then
              ult_id   <= id_atual;  ult_ok <= RESP_ACEITO;  ult_mot <= RESP_MOTIVO;
              tem_ult  <= '1';
              resp_req <= '1';
              resp_id  <= id_atual;  resp_ok <= RESP_ACEITO;  resp_mot <= RESP_MOTIVO;
              hst      <= H_LIVRE;
            end if;
        end case;
      end if;
    end if;
  end process;

  PED_VALIDO <= r_ped;
  PED_ACAO   <= r_acao;
  PED_ZONA   <= r_zona;
  ESP_VIVA   <= viva;

  -- MODO_DEGRADADO: alguma zona degradada ou isolada
  process (clk)
  begin
    if rising_edge(clk) then
      if DEG_Z /= "0000" or ZONA1_EST = "000" or ZONA2_EST = "000"
         or ZONA3_EST = "000" or ZONA4_EST = "000" then
        r_deg <= '1';
      else
        r_deg <= '0';
      end if;
    end if;
  end process;
  ESP_MODO_DEGRADADO <= r_deg;
end architecture;
