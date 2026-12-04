-- Sincronizador de 2 flip-flops para sinais assíncronos vindos da ESP32.
-- Evita metaestabilidade: nenhuma MEF lê o pino direto, só a saída do 2º FF.
library ieee;
use ieee.std_logic_1164.all;

entity sinc_2ff is
  generic (
    N         : positive  := 1;
    VAL_RESET : std_logic := '0'
  );
  port (
    clk  : in  std_logic;
    rst  : in  std_logic;
    d    : in  std_logic_vector(N-1 downto 0);
    q    : out std_logic_vector(N-1 downto 0)
  );
end entity;

architecture rtl of sinc_2ff is
  signal ff1, ff2 : std_logic_vector(N-1 downto 0) := (others => VAL_RESET);
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of ff1 : signal is "TRUE";
  attribute ASYNC_REG of ff2 : signal is "TRUE";
begin
  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        ff1 <= (others => VAL_RESET);
        ff2 <= (others => VAL_RESET);
      else
        ff1 <= d;
        ff2 <= ff1;
      end if;
    end if;
  end process;
  q <= ff2;
end architecture;
