-- Supervisão da ESP32 pelo heartbeat, com reset pelo pino EN (via NPN).
--
--   S_BOOT     : espera BOOT_MS a ESP iniciar (heartbeat ainda não vale)
--   S_MONITORA : cada borda do HEARTBEAT zera o contador; sem borda por HB_TIMEOUT_MS
--                -> reseta a ESP (se ainda há tentativas) ou vai para S_FALHA
--   S_RESET    : ESP_RESET = 1 por PULSO_MS (segura o EN em 0), conta a tentativa
--   S_FALHA    : desistiu depois de MAX_TENT resets seguidos; ESP_INDISPONIVEL = 1.
--                Se o heartbeat voltar sozinho (alguém resetou a ESP na mão), volta a monitorar.
-- As tentativas zeram depois de ESTAVEL_MS de heartbeat bom.
-- Nada aqui mexe na central: a ESP só é "ponte", a central continua decidindo.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity esp_supervisor is
  generic (
    HB_TIMEOUT_MS : positive := 2000;
    PULSO_MS      : positive := 100;
    BOOT_MS       : positive := 5000;
    MAX_TENT      : integer range 1 to 3 := 3;
    ESTAVEL_MS    : positive := 30000
  );
  port (
    clk              : in  std_logic;
    rst              : in  std_logic;
    tick_ms          : in  std_logic;
    heartbeat        : in  std_logic;   -- já sincronizado
    esp_reset        : out std_logic;   -- 1 = segura a ESP em reset
    esp_viva         : out std_logic;   -- heartbeat ok: pedidos podem ser aceitos
    esp_indisponivel : out std_logic;
    tentativas       : out std_logic_vector(1 downto 0)
  );
end entity;

architecture rtl of esp_supervisor is
  type estado_t is (S_BOOT, S_MONITORA, S_RESET, S_FALHA);
  signal est : estado_t := S_BOOT;
  signal cont    : unsigned(15 downto 0) := (others => '0');
  signal estavel : unsigned(15 downto 0) := (others => '0');
  signal tent    : unsigned(1 downto 0)  := (others => '0');
  signal hb_ant, visto : std_logic := '0';
  signal borda   : std_logic;
begin
  borda <= heartbeat xor hb_ant;       -- qualquer borda (o heartbeat alterna)

  esp_reset        <= '1' when est = S_RESET else '0';
  esp_viva         <= '1' when est = S_MONITORA and visto = '1' else '0';
  esp_indisponivel <= '1' when est = S_FALHA else '0';
  tentativas       <= std_logic_vector(tent);

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        est     <= S_BOOT;
        cont    <= (others => '0');
        estavel <= (others => '0');
        tent    <= (others => '0');
        hb_ant  <= heartbeat;
        visto   <= '0';
      else
        hb_ant <= heartbeat;
        if tick_ms = '1' and cont /= x"FFFF" then
          cont <= cont + 1;
        end if;

        case est is
          when S_BOOT =>
            visto <= '0';
            if cont >= BOOT_MS then
              cont <= (others => '0');
              estavel <= (others => '0');
              est  <= S_MONITORA;
            end if;

          when S_MONITORA =>
            if borda = '1' then
              cont  <= (others => '0');
              visto <= '1';
            elsif cont >= HB_TIMEOUT_MS then
              cont  <= (others => '0');
              visto <= '0';
              if tent < MAX_TENT then
                est <= S_RESET;
              else
                est <= S_FALHA;
              end if;
            end if;
            -- heartbeat bom por ESTAVEL_MS: recuperou de verdade, zera tentativas
            if visto = '1' and tick_ms = '1' then
              if estavel >= ESTAVEL_MS then
                tent <= (others => '0');
              else
                estavel <= estavel + 1;
              end if;
            end if;

          when S_RESET =>
            if cont >= PULSO_MS then
              cont <= (others => '0');
              tent <= tent + 1;
              est  <= S_BOOT;
            end if;

          when S_FALHA =>
            if borda = '1' then
              cont  <= (others => '0');
              tent  <= (others => '0');
              visto <= '1';
              estavel <= (others => '0');
              est   <= S_MONITORA;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
