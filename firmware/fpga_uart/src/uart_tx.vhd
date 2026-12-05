-- transmissor uart 8N1
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart_tx is
  generic (
    CLK_HZ : positive := 100000000;
    BAUD   : positive := 115200
  );
  port (
    clk     : in  std_logic;
    rst     : in  std_logic;
    dado    : in  std_logic_vector(7 downto 0);
    enviar  : in  std_logic;   -- pulso; ignorado se ocupado = 1
    ocupado : out std_logic;
    tx      : out std_logic
  );
end entity;

architecture rtl of uart_tx is
  constant DIV_BIT : positive := CLK_HZ / BAUD;   -- 868 para 115200

  signal div    : unsigned(15 downto 0) := (others => '0');
  signal quadro : std_logic_vector(9 downto 0) := (others => '1');
  signal nbits  : unsigned(3 downto 0) := (others => '0');
  signal r_tx   : std_logic := '1';
begin
  ocupado <= '1' when nbits /= 0 else '0';
  tx      <= r_tx;

  process (clk)
  begin
    if rising_edge(clk) then
      if rst = '1' then
        nbits <= (others => '0');
        div   <= (others => '0');
        r_tx  <= '1';
      elsif nbits = 0 then
        r_tx <= '1';
        if enviar = '1' then
          quadro <= '1' & dado & '0';   -- stop, dados, start
          nbits  <= to_unsigned(10, 4);
          div    <= (others => '0');
        end if;
      else
        r_tx <= quadro(0);
        if div = DIV_BIT - 1 then
          div    <= (others => '0');
          quadro <= '1' & quadro(9 downto 1);
          nbits  <= nbits - 1;
        else
          div <= div + 1;
        end if;
      end if;
    end if;
  end process;
end architecture;
