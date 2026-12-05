-- uart_tx -> uart_rx em laco e uart_rx com baud fora do nominal (+-3 %)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_uart is
end entity;

architecture sim of tb_uart is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal fim : boolean := false;
  signal linha, tx_linha, ext : std_logic := '1';
  signal usar_ext : boolean := false;
  signal tx_dado, rx_dado : std_logic_vector(7 downto 0) := (others => '0');
  signal tx_env, tx_ocup, rx_ok, rx_err : std_logic := '0';
  signal falhas : natural := 0;
begin
  clk <= not clk after 5 ns when not fim;
  linha <= ext when usar_ext else tx_linha;

  u_tx : entity work.uart_tx port map (clk, rst, tx_dado, tx_env, tx_ocup, tx_linha);
  u_rx : entity work.uart_rx port map (clk, rst, linha, rx_dado, rx_ok, rx_err);

  process
    variable nf : natural := 0;
    procedure confere(cond : boolean; msg : string) is
    begin
      if cond then report "ok: " & msg;
      else report "FALHOU: " & msg severity error; nf := nf + 1; end if;
    end procedure;

    procedure byte_ext(v : std_logic_vector(7 downto 0); t_bit : time; stop : std_logic) is
    begin
      ext <= '0';  wait for t_bit;
      for i in 0 to 7 loop ext <= v(i); wait for t_bit; end loop;
      ext <= stop;  wait for t_bit;
      ext <= '1';   wait for 2 * t_bit;
    end procedure;

    type lista is array (natural range <>) of std_logic_vector(7 downto 0);
    constant teste : lista := (x"A5", x"00", x"FF", x"5A", x"81", x"3C");
    constant tbits : time := 8680.6 ns;
  begin
    wait for 100 ns;  rst <= '0';  wait for 1 us;

    for i in teste'range loop
      wait until rising_edge(clk);
      tx_dado <= teste(i);  tx_env <= '1';
      wait until rising_edge(clk);
      tx_env <= '0';
      wait until rx_ok = '1' for 200 us;
      confere(rx_ok = '1' and rx_dado = teste(i), "laco tx->rx byte " & integer'image(to_integer(unsigned(teste(i)))));
      wait until tx_ocup = '0';
    end loop;

    usar_ext <= true;
    for k in -3 to 3 loop
      for i in teste'range loop
        byte_ext(teste(i), tbits * (1.0 + real(k) / 100.0), '1');
        -- rx_ok ja pulsou no meio do stop; confere o ultimo byte
        confere(rx_dado = teste(i), "baud " & integer'image(k) & "% byte " & integer'image(to_integer(unsigned(teste(i)))));
      end loop;
    end loop;

    -- stop bit errado
    byte_ext(x"33", tbits, '0');
    wait for 30 us;
    byte_ext(x"C3", tbits, '1');
    confere(rx_dado = x"C3", "volta a receber depois de erro de quadro");

    report "fim tb_uart: " & integer'image(nf) & " falha(s)";
    fim <= true;
    wait;
  end process;

  -- conta erros de quadro
  process (clk)
    variable n : natural := 0;
  begin
    if rising_edge(clk) and rx_err = '1' then
      n := n + 1;
      report "erro de quadro detectado (" & integer'image(n) & ")";
    end if;
  end process;
end architecture;
