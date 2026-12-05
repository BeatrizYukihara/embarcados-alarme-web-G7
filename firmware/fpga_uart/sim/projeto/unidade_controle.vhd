----------------------------------------------------------------------------------
-- Company: 
-- Engineer: 
-- 
-- Create Date: 13.11.2024 21:01:28
-- Design Name: 
-- Module Name: unidade_controle - Behavioral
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
--use IEEE.NUMERIC_STD.ALL;

-- Uncomment the following library declaration if instantiating
-- any Xilinx leaf cells in this code.
--library UNISIM;
--use UNISIM.VComponents.all;

entity unidade_controle is
    Port ( clk : in STD_LOGIC;
           stemp : in STD_LOGIC;
           dtemp : out STD_LOGIC;
           z1, z2, z3, z4 : in STD_LOGIC;
           alarme : out STD_LOGIC;
           esp32 : out STD_LOGIC;
        --   eao: out std_logic_vector(3 downto 0);
           seg : in STD_LOGIC);
           
   signal ea: std_logic_vector(3 downto 0) := "0000";
   signal clk1, clk2, clk3, spulso: std_logic;
   signal stempi, z1i, z2i, z3i, z4i, segi: std_logic;
   signal dtempi, esp32i: std_logic;
   
end unidade_controle;

architecture Behavioral of unidade_controle is

component atrasador is  
    Port ( clk : in STD_LOGIC;
       clk1 : out STD_LOGIC;
       clk2 : out STD_LOGIC;
       clk3 : out STD_LOGIC;
       spulso : out STD_LOGIC);
end component;


begin

atrasadori: atrasador
  port map(
    clk => clk,
    clk1 => clk1,
    clk2 => clk2,
    clk3 => clk3,
    spulso => spulso
    );

process(clk1)
begin
   if rising_edge(clk1) then
      stempi <= stemp;
      z1i <= z1;
      z2i <= z2;
      z3i <= z3;
      z4i <= z4;
      segi <= seg;
  end if;
end process;

process(clk2)
begin
   if rising_edge(clk2) then

if (ea="1001" or ea="1010" or ea="1011" or ea="1100" or ea="1101" or ea="1110" or ea="1111") then
    ea <= "0000";
end if;

if (ea="0000") then
    if (segi='0') then
        ea <="0000";
    else
        ea <="0001";
    end if;
end if;

if (ea="0001") then
  ea <= "0010";
end if;

if (ea="0010") then
  if stempi='0' then
      ea <= "0010";
      else
      ea <= "0011";
  end if;
end if;

if (ea="0011") then
  if stempi='1' then
      ea <= "0011";
      else
      ea <= "0100";
  end if;
end if;

if (ea="0100") then
  if (segi='1' and z1i='0' and z2i='0' and z3i='0' and z4i='0') then
  ea <= "0100"; 
  elsif (segi='0') then
  ea <= "0000";
  elsif (z1i='1') then
  ea <= "0101";
  elsif (z2i='1' or z3i='1' or z4i='1') then
  ea <= "1000";
  else
  ea <= "1000";
  end if;
end if;

if (ea="0101") then
   ea <= "0110";
end if;
  
if (ea="0110") then
  if stempi='0' then
      ea <= "0110";
      else
      ea <= "0111";
  end if;
end if;

if (ea="0111") then
  if stempi='1' then
      ea <= "0111";
      elsif (segi='0' or z1i='0') then
      ea <= "0000";
      else
      ea <= "1000";
  end if;
end if;

if (ea="1000") then
  if (segi='1') then
    ea <= "1000";
    else
    ea <= "0000";
  end if;
end if;
end if;
end process;

process(clk3)
begin
if rising_edge(clk3) then

if (ea="0000") then
   dtempi <= '0';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="0001") then
   dtempi <= '1';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="0010") then
   dtempi <= '0';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="0011") then
   dtempi <= '0';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="0100") then
   dtempi <= '0';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="0101") then
   dtempi <= '1';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="0110") then
   dtempi <= '0';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="0111") then
   dtempi <= '0';
   alarme <= '0';
   esp32i <= '0';
end if;

if (ea="1000") then
   dtempi <= '0';
   alarme <= '1';
   esp32i <= '1';
end if;

if (ea="1001" or ea="1010" or ea="1011" or ea="1100" or ea="1101" or ea="1110" or ea="1111") then
dtempi <= '0';
alarme <= '0';
esp32i <= '0';
end if;

end if;
end process;       

esp32 <= spulso and esp32i;
dtemp <= dtempi and spulso;
--eao <= ea;

end Behavioral;
