

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity temporizador is
    Port ( clk : in STD_LOGIC;
           dtemp : in STD_LOGIC;
           seg: in std_logic;
           stemp : out STD_LOGIC;
           ajuste : in STD_LOGIC_VECTOR (1 downto 0));
           
  signal cont: integer :=0;
  signal clk2, stemp2: std_logic :='0';
  signal timer: integer range 0 to 1000 :=15; -- segundos
  signal timer2, timer3: integer range 0 to 1000 :=0; -- segundos
  signal status: std_logic :='0';
           
end temporizador;

architecture Behavioral of temporizador is

begin

with ajuste select
    timer <= 15 when "00",
             30 when "01",
             45 when "10",
             60 when others;


process(clk)
begin
if rising_edge(clk) then
     cont <= cont +1;
     if cont >= 5000000 then -- 50 milhoes
          cont <= 1;
          clk2 <= not(clk2);
     end if;
 end if;
 end process;
 
process (clk2, seg)
begin
if rising_edge(clk2) then
      timer2 <= timer2 +1;
 end if;
 end process;

process (dtemp, clk2, seg) 
 begin
 if rising_edge(dtemp) then
    timer3 <= timer2 + timer;
    stemp2 <= '1'; 
 end if;
 if rising_edge(clk2) then
  if (seg='0') then
        stemp2 <='0';
        else
        if timer3 < timer2 then
            stemp2 <='0';
          end if;
 end if;
 end if;
end process; 

stemp <= stemp2;
 
end Behavioral;
