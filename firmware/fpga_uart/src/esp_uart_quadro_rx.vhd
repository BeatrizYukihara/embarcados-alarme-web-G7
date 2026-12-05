-- monta os quadros recebidos da ESP32: A5 | tipo | tam | dados(tam) | chk
-- chk = xor de tipo, tam e dados. quadro truncado (>3 ms entre bytes) ou chk errado gera q_erro
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity esp_uart_quadro_rx is
  generic (
    INICIO     : std_logic_vector(7 downto 0) := x"A5";
    MAX_TAM    : positive := 4;
    TIMEOUT_MS : positive := 3
  );
  port (
    clk      : in  std_logic;
    rst      : in  std_logic;
    tick_ms  : in  std_logic;
    byte     : in  std_logic_vector(7 downto 0);
    byte_ok  : in  std_logic;
    byte_err : in  std_logic;
    q_ok     : out std_logic;
    q_erro   : out std_logic;
    q_tipo   : out std_logic_vector(7 downto 0);
    q_tam    : out unsigned(7 downto 0);
    q_dados  : out std_logic_vector(8*MAX_TAM-1 downto 0)   -- byte 0 nos bits 7..0
  );
end entity;

architecture rtl of esp_uart_quadro_rx is
  type estado_t is (P_INICIO, P_TIPO, P_TAM, P_DADOS, P_CHK);
  signal est   : estado_t := P_INICIO;
  signal chk   : std_logic_vector(7 downto 0) := (others => '0');
  signal tipo  : std_logic_vector(7 downto 0) := (others => '0');
  signal tam   : unsigned(7 downto 0) := (others => '0');
  signal idx   : unsigned(7 downto 0) := (others => '0');
  signal dados : std_logic_vector(8*MAX_TAM-1 downto 0) := (others => '0');
  signal to_ms : unsigned(3 downto 0) := (others => '0');
begin
  process (clk)
  begin
    if rising_edge(clk) then
      q_ok   <= '0';
      q_erro <= '0';
      if rst = '1' then
        est   <= P_INICIO;
        to_ms <= (others => '0');
      else
        if byte_ok = '1' then
          to_ms <= (others => '0');
        elsif tick_ms = '1' and to_ms /= 15 then
          to_ms <= to_ms + 1;
        end if;

        if est /= P_INICIO and (byte_err = '1' or to_ms >= TIMEOUT_MS) then
          q_erro <= '1';
          est    <= P_INICIO;
        elsif byte_ok = '1' then
          case est is
            when P_INICIO =>
              if byte = INICIO then
                est <= P_TIPO;
              end if;

            when P_TIPO =>
              tipo <= byte;
              chk  <= byte;
              est  <= P_TAM;

            when P_TAM =>
              tam   <= unsigned(byte);
              chk   <= chk xor byte;
              idx   <= (others => '0');
              dados <= (others => '0');
              if unsigned(byte) > MAX_TAM then
                q_erro <= '1';
                est    <= P_INICIO;
              elsif unsigned(byte) = 0 then
                est <= P_CHK;
              else
                est <= P_DADOS;
              end if;

            when P_DADOS =>
              dados(8*to_integer(idx)+7 downto 8*to_integer(idx)) <= byte;
              chk <= chk xor byte;
              idx <= idx + 1;
              if idx = tam - 1 then
                est <= P_CHK;
              end if;

            when P_CHK =>
              if byte = chk then
                q_ok <= '1';
              else
                q_erro <= '1';
              end if;
              est <= P_INICIO;
          end case;
        end if;
      end if;
    end if;
  end process;

  q_tipo  <= tipo;
  q_tam   <= tam;
  q_dados <= dados;
end architecture;
