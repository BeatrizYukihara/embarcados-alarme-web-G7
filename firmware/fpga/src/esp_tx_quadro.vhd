-- envio do quadro de estado para a ESP32 (DADOS + REQ/ACK)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity esp_tx_quadro is
  generic (
    PERIODO_MS   : positive := 500;
    INTERVALO_MS : positive := 10;
    RETRY_MS     : positive := 50;
    TIMEOUT_MS   : positive := 50
  );
  port (
    clk        : in  std_logic;
    rst        : in  std_logic;
    tick_ms    : in  std_logic;
    quadro     : in  std_logic_vector(35 downto 0);
    ack        : in  std_logic;
    dados      : out std_logic_vector(3 downto 0);
    req        : out std_logic;
    quadro_ok  : out std_logic;
    quadro_err : out std_logic
  );
end entity;

architecture rtl of esp_tx_quadro is
  type estado_t is (T_ESPERA, T_CARREGA, T_DADO, T_REQ, T_SOLTA, T_FIM, T_ABORTA);
  signal est : estado_t := T_ESPERA;

  signal foto    : std_logic_vector(39 downto 0) := (others => '0');
  signal enviado : std_logic_vector(35 downto 0) := (others => '0');
  signal ja_enviou, falhou : std_logic := '0';
  signal idx     : unsigned(3 downto 0) := (others => '0');
  signal cont_ms : unsigned(15 downto 0) := (others => '0');
  signal to_ms   : unsigned(15 downto 0) := (others => '0');
  signal r_dados : std_logic_vector(3 downto 0) := (others => '0');
  signal r_req   : std_logic := '0';

  function xor_nibbles(q : std_logic_vector(35 downto 0)) return std_logic_vector is
    variable x : std_logic_vector(3 downto 0) := (others => '0');
  begin
    for i in 0 to 8 loop
      x := x xor q(4*i+3 downto 4*i);
    end loop;
    return x;
  end function;

  signal pendente, pode_enviar : std_logic;
begin
  dados <= r_dados;
  req   <= r_req;

  pendente <= '1' when (ja_enviou = '0' or quadro /= enviado) else '0';
  pode_enviar <= '1' when cont_ms >= PERIODO_MS
                       or (falhou = '1' and cont_ms >= RETRY_MS)
                       or (falhou = '0' and pendente = '1' and cont_ms >= INTERVALO_MS)
                 else '0';

  process (clk)
  begin
    if rising_edge(clk) then
      quadro_ok  <= '0';
      quadro_err <= '0';
      if rst = '1' then
        est       <= T_ESPERA;
        r_req     <= '0';
        r_dados   <= (others => '0');
        ja_enviou <= '0';
        falhou    <= '0';
        cont_ms   <= (others => '0');
        to_ms     <= (others => '0');
        idx       <= (others => '0');
      else
        if tick_ms = '1' then
          if cont_ms /= x"FFFF" then cont_ms <= cont_ms + 1; end if;
          if to_ms   /= x"FFFF" then to_ms   <= to_ms + 1;   end if;
        end if;

        case est is
          when T_ESPERA =>
            r_req <= '0';
            if pode_enviar = '1' then
              est <= T_CARREGA;
            end if;

          when T_CARREGA =>
            foto  <= xor_nibbles(quadro) & quadro;
            idx   <= (others => '0');
            to_ms <= (others => '0');
            est   <= T_DADO;

          when T_DADO =>
            r_dados <= foto(to_integer(idx)*4+3 downto to_integer(idx)*4);
            r_req   <= '0';
            if ack = '0' then
              to_ms <= (others => '0');
              est   <= T_REQ;
            elsif to_ms >= TIMEOUT_MS then
              est <= T_ABORTA;
            end if;

          when T_REQ =>
            r_req <= '1';
            if ack = '1' then
              to_ms <= (others => '0');
              est   <= T_SOLTA;
            elsif to_ms >= TIMEOUT_MS then
              est <= T_ABORTA;
            end if;

          when T_SOLTA =>
            r_req <= '0';
            if ack = '0' then
              to_ms <= (others => '0');
              if idx = 9 then
                est <= T_FIM;
              else
                idx <= idx + 1;
                est <= T_DADO;
              end if;
            elsif to_ms >= TIMEOUT_MS then
              est <= T_ABORTA;
            end if;

          when T_FIM =>
            enviado   <= foto(35 downto 0);
            ja_enviou <= '1';
            falhou    <= '0';
            quadro_ok <= '1';
            cont_ms   <= (others => '0');
            est       <= T_ESPERA;

          when T_ABORTA =>
            r_req      <= '0';
            falhou     <= '1';
            quadro_err <= '1';
            cont_ms    <= (others => '0');
            est        <= T_ESPERA;
        end case;
      end if;
    end if;
  end process;
end architecture;
