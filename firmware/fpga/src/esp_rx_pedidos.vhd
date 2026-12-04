-- Receptor de pedidos ESP32 -> FPGA (ARM_REQ / DISARM_REQ / ISO_REQ + CMD_ACK/CMD_RES).
--
-- Handshake de 4 fases:
--   1. ESP ajusta ISO_ZONA/ISO_SENTIDO e sobe um REQ
--   2. FPGA decide, coloca CMD_RES (1 aceito / 0 recusado) e sobe CMD_ACK
--   3. ESP lê CMD_RES e baixa o REQ
--   4. FPGA baixa CMD_ACK
--
-- Regras de segurança (o FPGA é quem decide, a ESP só pede):
--   * Só a BORDA de subida conta. Os registradores "anteriores" começam em 1 no reset, então
--     um REQ que já estava alto quando o FPGA ligou é ignorado até voltar a 0.
--   * Pedido só é atendido com a ESP viva (heartbeat ok). Com a ESP em reset/boot os pinos
--     flutuam (PULLDOWN segura em 0) e nada é aceito.
--   * Armar: só com a central DESARMADA. Gera um pulso PED_ARMAR para a MEF central.
--   * Desarmar: recusado sempre, a não ser que DESARME_REMOTO = true (o professor proibiu
--     desarme pela nuvem; o desarme oficial é o botão físico da casa).
--   * Isolar/reintegrar zona: só com a central DESARMADA (a nuvem não enfraquece o alarme
--     armado). O isolamento remoto fica em ISO_REMOTO e EN_Z = SW_EN and not ISO_REMOTO, ou
--     seja, a chave da Basys 3 sempre consegue isolar, mesmo sem rede.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity esp_rx_pedidos is
  generic (
    DESARME_REMOTO : boolean  := false;
    TIMEOUT_MS     : positive := 3000   -- ESP não baixou o REQ: libera mesmo assim
  );
  port (
    clk           : in  std_logic;
    rst           : in  std_logic;
    tick_ms       : in  std_logic;
    -- da ESP (já sincronizados)
    arm_req       : in  std_logic;
    disarm_req    : in  std_logic;
    iso_req       : in  std_logic;
    iso_zona      : in  std_logic_vector(1 downto 0);  -- zona - 1
    iso_sentido   : in  std_logic;                     -- 1 isolar / 0 reintegrar
    -- contexto
    esp_viva      : in  std_logic;
    central_desarmada : in std_logic;
    -- para a ESP
    cmd_ack       : out std_logic;
    cmd_res       : out std_logic;
    -- para a central / zonas
    ped_armar     : out std_logic;                     -- pulso de 1 ciclo
    ped_desarmar  : out std_logic;                     -- pulso de 1 ciclo (só com DESARME_REMOTO)
    iso_remoto    : out std_logic_vector(3 downto 0)
  );
end entity;

architecture rtl of esp_rx_pedidos is
  type estado_t is (R_LIVRE, R_DECIDE, R_RESPONDE, R_FIM);
  signal est : estado_t := R_LIVRE;

  type tipo_t is (P_ARMAR, P_DESARMAR, P_ISOLAR);
  signal tipo : tipo_t := P_ARMAR;

  signal arm_ant, dis_ant, iso_ant : std_logic := '1';
  signal zona_l   : unsigned(1 downto 0) := (others => '0');
  signal sent_l   : std_logic := '0';
  signal r_ack, r_res : std_logic := '0';
  signal r_iso    : std_logic_vector(3 downto 0) := (others => '0');
  signal to_ms    : unsigned(12 downto 0) := (others => '0');
  signal req_sel  : std_logic;
begin
  cmd_ack    <= r_ack;
  cmd_res    <= r_res;
  iso_remoto <= r_iso;

  with tipo select req_sel <=
    arm_req    when P_ARMAR,
    disarm_req when P_DESARMAR,
    iso_req    when P_ISOLAR;

  process (clk)
  begin
    if rising_edge(clk) then
      ped_armar    <= '0';
      ped_desarmar <= '0';
      if rst = '1' then
        est     <= R_LIVRE;
        arm_ant <= '1';  dis_ant <= '1';  iso_ant <= '1';
        r_ack   <= '0';
        r_res   <= '0';
        r_iso   <= (others => '0');
        to_ms   <= (others => '0');
      else
        arm_ant <= arm_req;
        dis_ant <= disarm_req;
        iso_ant <= iso_req;
        if tick_ms = '1' and to_ms /= (to_ms'range => '1') then
          to_ms <= to_ms + 1;
        end if;

        case est is
          when R_LIVRE =>
            r_ack <= '0';
            if esp_viva = '1' then
              -- prioridade fixa se chegarem juntos (a ESP manda um de cada vez)
              if arm_req = '1' and arm_ant = '0' then
                tipo <= P_ARMAR;     est <= R_DECIDE;
              elsif disarm_req = '1' and dis_ant = '0' then
                tipo <= P_DESARMAR;  est <= R_DECIDE;
              elsif iso_req = '1' and iso_ant = '0' then
                tipo <= P_ISOLAR;    est <= R_DECIDE;
                zona_l <= unsigned(iso_zona);
                sent_l <= iso_sentido;
              end if;
            end if;

          when R_DECIDE =>
            r_res <= '0';
            case tipo is
              when P_ARMAR =>
                if central_desarmada = '1' then
                  r_res <= '1';  ped_armar <= '1';
                end if;
              when P_DESARMAR =>
                if DESARME_REMOTO then
                  r_res <= '1';  ped_desarmar <= '1';
                end if;
              when P_ISOLAR =>
                if central_desarmada = '1' then
                  r_res <= '1';
                  r_iso(to_integer(zona_l)) <= sent_l;
                end if;
            end case;
            to_ms <= (others => '0');
            est   <= R_RESPONDE;

          when R_RESPONDE =>                   -- CMD_ACK=1 até a ESP baixar o REQ
            r_ack <= '1';
            if req_sel = '0' or to_ms >= TIMEOUT_MS then
              est <= R_FIM;
            end if;

          when R_FIM =>                        -- fase 4: baixa CMD_ACK
            r_ack <= '0';
            r_res <= '0';
            est   <= R_LIVRE;
        end case;
      end if;
    end if;
  end process;
end architecture;
