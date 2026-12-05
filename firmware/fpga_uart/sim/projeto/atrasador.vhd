----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 19.05.2023 19:31:18
-- Design Name: 
-- Module Name: atrasador - Behavioral
-- Project Name: 
-- Target Devices: 
-- Tool Versions: 
-- Description: 
-- 
-- Dependencies: 
-- 
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
-- 
----------------------------------------------------------------------------------


library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- Uncomment the following library declaration if using
-- arithmetic functions with Signed or Unsigned values
use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity atrasador is
    Port ( clk : in STD_LOGIC;
           clk1 : out STD_LOGIC;
           clk2 : out STD_LOGIC;
           clk3 : out STD_LOGIC;
           spulso : out STD_LOGIC);


    signal cont: integer range 0 to 51 := 1; -- so na copia de simulacao: 0 to 50 estoura em cont + 1 --50milhões
    signal clki: std_logic := '0';
    signal ea: std_logic_vector(2 downto 0) := "000";

end atrasador;

architecture Behavioral of atrasador is

begin

process(clk)
begin
if rising_edge(clk) then
    cont <= cont + 1;
    if (cont >= 50) then
        cont <= 1;
        clki <= not(clki);
    end if;
    end if;
end process;

process(clki)
begin

if rising_edge(clki) then

if ea = "000" then
    ea <= "001";
    clk1 <='1';
    clk2 <='0';
    clk3 <='0';
    spulso <='0';
end if;

if ea = "001" then
    ea <= "010";
    clk1 <='1';
    clk2 <='1';
    clk3 <='0';
    spulso <='0';
end if;

if ea = "010" then
    ea <= "011";
    clk1 <='1';
    clk2 <='1';
    clk3 <='1';
    spulso <='0';
end if;

if ea = "011" then
    ea <= "100";
    clk1 <='1';
    clk2 <='1';
    clk3 <='1';
    spulso <='1';
end if;

if ea = "100" then
    ea <= "101";
    clk1 <='0';
    clk2 <='1';
    clk3 <='1';
    spulso <='1';
end if;

if ea = "101" then
    ea <= "110";
    clk1 <='0';
    clk2 <='0';
    clk3 <='1';
    spulso <='0';
end if;

if ea = "110" then
    ea <= "111";
    clk1 <='0';
    clk2 <='0';
    clk3 <='0';
    spulso <='0';
end if;

if ea = "111" then
    ea <= "000";
    clk1 <='0';
    clk2 <='0';
    clk3 <='0';
    spulso <='0';
end if;

end if;

end process;

end Behavioral;
