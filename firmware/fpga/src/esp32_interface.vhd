-- Interface GPIO Basys 3 <-> ESP32 (G7). Bloco único para o Block Design (module reference).
--
-- Junta: sincronizadores das entradas da ESP, base de tempo de 1 ms, transmissor de quadros,
-- receptor de pedidos e supervisor de heartbeat. Tudo num clock só (clk), sem clock gerado
-- por lógica: os tempos saem de um tick_ms (clock enable).
--
-- Protocolo: ver firmware/README.md ("Protocolo GPIO") e firmware/lib/nucleo/quadro.h.
-- Codificações que a MEF central precisa respeitar:
--   CENTRAL_EST : 0 DESARMADA, 1 ARMANDO, 2 ARMADA, 3 ATRASO, 4 DISPARO
--   ZONAn_EST   : ESTADO(2:0) da MEF_ZONA (0 ISOLADA ... 5 AL_DEG)
--   ORIGEM      : 0 ?, 1 comando da ESP, 2 botão local, 3 chave da placa, 4 temporização
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity esp32_interface is
  generic (
    CLK_HZ         : positive := 100000000;
    DESARME_REMOTO : boolean  := false;
    PERIODO_MS     : positive := 500;    -- quadro pelo menos a cada 0,5 s
    HB_TIMEOUT_MS  : positive := 2000;
    BOOT_MS        : positive := 5000;
    PULSO_RESET_MS : positive := 100
  );
  port (
    clk               : in  std_logic;
    rst               : in  std_logic;   -- ativo em 1 (ex.: BTNC)

    -- ===== estado do alarme (vem da central e das zonas) =====
    CENTRAL_EST       : in  std_logic_vector(2 downto 0);
    SIRENE            : in  std_logic;
    ZONA1_EST         : in  std_logic_vector(2 downto 0);
    ZONA2_EST         : in  std_logic_vector(2 downto 0);
    ZONA3_EST         : in  std_logic_vector(2 downto 0);
    ZONA4_EST         : in  std_logic_vector(2 downto 0);
    TESTE_Z           : in  std_logic_vector(3 downto 0);   -- bit0 = zona 1
    F_Z               : in  std_logic_vector(3 downto 0);
    DEG_Z             : in  std_logic_vector(3 downto 0);
    ORIGEM            : in  std_logic_vector(2 downto 0);
    ATRASO_S          : in  std_logic_vector(6 downto 0);   -- 0..120

    -- ===== chaves de habilitação das zonas =====
    SW_EN             : in  std_logic_vector(3 downto 0);
    EN_Z              : out std_logic_vector(3 downto 0);   -- = SW_EN and not ISO_REMOTO

    -- ===== para a central =====
    PED_ARMAR         : out std_logic;   -- pulso: arme pedido pelo app e aceito
    PED_DESARMAR      : out std_logic;   -- pulso: só se DESARME_REMOTO = true
    ISO_REMOTO        : out std_logic_vector(3 downto 0);
    ESP_VIVA          : out std_logic;
    ESP_INDISPONIVEL  : out std_logic;   -- desistiu depois de 3 resets (LED)
    QUADRO_OK         : out std_logic;   -- pulso por quadro entregue (ILA / LED)

    -- ===== pinos da ESP32 =====
    ESP_DADOS         : out std_logic_vector(3 downto 0);
    ESP_REQ           : out std_logic;
    ESP_ACK           : in  std_logic;
    ESP_ARM_REQ       : in  std_logic;
    ESP_DISARM_REQ    : in  std_logic;
    ESP_ISO_REQ       : in  std_logic;
    ESP_ISO_ZONA      : in  std_logic_vector(1 downto 0);
    ESP_ISO_SENTIDO   : in  std_logic;
    ESP_HEARTBEAT     : in  std_logic;
    ESP_CMD_ACK       : out std_logic;
    ESP_CMD_RES       : out std_logic;
    ESP_MODO_DEGRADADO: out std_logic;
    ESP_RESET         : out std_logic
  );
end entity;

architecture rtl of esp32_interface is
  constant DIV_MS : positive := CLK_HZ / 1000;

  signal rst_s    : std_logic_vector(0 downto 0);
  signal rst_i    : std_logic;
  signal tick_ms  : std_logic := '0';
  signal div_cnt  : unsigned(19 downto 0) := (others => '0');

  signal esp_in, esp_s : std_logic_vector(7 downto 0);
  alias s_ack     : std_logic is esp_s(0);
  alias s_arm     : std_logic is esp_s(1);
  alias s_dis     : std_logic is esp_s(2);
  alias s_iso     : std_logic is esp_s(3);
  alias s_hb      : std_logic is esp_s(7);
  signal s_zona   : std_logic_vector(1 downto 0);
  signal s_sent   : std_logic;

  signal quadro   : std_logic_vector(35 downto 0);
  signal viva, desarmada : std_logic;
  signal iso_r    : std_logic_vector(3 downto 0);
  signal r_deg    : std_logic := '0';
  signal n0, n5, n6, n7, n8 : std_logic_vector(3 downto 0);
  signal atraso_ok : std_logic_vector(7 downto 0);
begin
  -- reset sincronizado (botão é assíncrono)
  u_rst : entity work.sinc_2ff
    generic map (N => 1, VAL_RESET => '1')
    port map (clk => clk, rst => '0', d(0) => rst, q => rst_s);
  rst_i <= rst_s(0);

  -- base de tempo: 1 pulso de 1 ciclo por ms (clock enable, não é clock)
  process (clk)
  begin
    if rising_edge(clk) then
      tick_ms <= '0';
      if rst_i = '1' then
        div_cnt <= (others => '0');
      elsif div_cnt = DIV_MS - 1 then
        div_cnt <= (others => '0');
        tick_ms <= '1';
      else
        div_cnt <= div_cnt + 1;
      end if;
    end if;
  end process;

  -- sincronizador de todas as entradas da ESP
  esp_in <= ESP_HEARTBEAT & ESP_ISO_SENTIDO & ESP_ISO_ZONA & ESP_ISO_REQ
            & ESP_DISARM_REQ & ESP_ARM_REQ & ESP_ACK;
  u_sinc : entity work.sinc_2ff
    generic map (N => 8, VAL_RESET => '0')
    port map (clk => clk, rst => rst_i, d => esp_in, q => esp_s);
  s_zona <= esp_s(5 downto 4);
  s_sent <= esp_s(6);

  -- monta o quadro (n0 nos bits 3..0); atraso saturado em 120 (a ESP recusa > 120)
  atraso_ok <= std_logic_vector(to_unsigned(120, 8)) when unsigned(ATRASO_S) > 120
               else '0' & ATRASO_S;
  n0 <= SIRENE & CENTRAL_EST;
  n5 <= F_Z;
  n6 <= '0' & ORIGEM;
  n7 <= atraso_ok(7 downto 4);
  n8 <= atraso_ok(3 downto 0);
  quadro <= n8 & n7 & n6 & n5
            & (TESTE_Z(3) & ZONA4_EST) & (TESTE_Z(2) & ZONA3_EST)
            & (TESTE_Z(1) & ZONA2_EST) & (TESTE_Z(0) & ZONA1_EST)
            & n0;

  u_tx : entity work.esp_tx_quadro
    generic map (PERIODO_MS => PERIODO_MS)
    port map (
      clk => clk, rst => rst_i, tick_ms => tick_ms,
      quadro => quadro, ack => s_ack,
      dados => ESP_DADOS, req => ESP_REQ,
      quadro_ok => QUADRO_OK, quadro_err => open);

  desarmada <= '1' when CENTRAL_EST = "000" else '0';

  u_rx : entity work.esp_rx_pedidos
    generic map (DESARME_REMOTO => DESARME_REMOTO)
    port map (
      clk => clk, rst => rst_i, tick_ms => tick_ms,
      arm_req => s_arm, disarm_req => s_dis, iso_req => s_iso,
      iso_zona => s_zona, iso_sentido => s_sent,
      esp_viva => viva, central_desarmada => desarmada,
      cmd_ack => ESP_CMD_ACK, cmd_res => ESP_CMD_RES,
      ped_armar => PED_ARMAR, ped_desarmar => PED_DESARMAR,
      iso_remoto => iso_r);

  u_sup : entity work.esp_supervisor
    generic map (HB_TIMEOUT_MS => HB_TIMEOUT_MS, PULSO_MS => PULSO_RESET_MS,
                 BOOT_MS => BOOT_MS)
    port map (
      clk => clk, rst => rst_i, tick_ms => tick_ms, heartbeat => s_hb,
      esp_reset => ESP_RESET, esp_viva => viva,
      esp_indisponivel => ESP_INDISPONIVEL, tentativas => open);

  ISO_REMOTO <= iso_r;
  EN_Z       <= SW_EN and not iso_r;
  ESP_VIVA   <= viva;

  -- MODO_DEGRADADO: alguma zona degradada ou isolada (vale mesmo se a MEF_ZONA deixar
  -- de pôr DEG = 1 em ISOLADA)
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
