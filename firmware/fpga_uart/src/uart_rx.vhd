-- receptor uart 8N1 com sobreamostragem de 16x
-- a entrada passa por 2 FFs e cada bit e decidido por maioria de 3 amostras no meio do bit
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity uart_rx is
  generic (
    CLK_HZ : positive := 100000000;
    BAUD   : positive := 115200
  );
  port (
    clk         : in  std_logic;
    rst         : in  std_logic;
    rx          : in  std_logic;
    dado        : out std_logic_vector(7 downto 0);
    valido      : out std_logic;   -- pulso de 1 ciclo com byte novo
    erro_quadro : out std_logic    -- stop bit em 0
  );
end entity;

architecture rtl of uart_rx is
  constant DIV_OS : positive := CLK_HZ / (BAUD * 16);   -- 54 para 115200 (erro 0,5 %)

  type estado_t is (R_LIVRE, R_INICIO, R_DADOS, R_PARADA, R_ESPERA_UM);
  signal est : estado_t := R_LIVRE;

  signal rx_s     : std_logic_vector(0 downto 0);
  signal div      : unsigned(15 downto 0) := (others => '0');
  signal tick_os  : std_logic := '0';
  signal cont_os  : unsigned(3 downto 0) := (others => '0');
  signal amostras : std_logic_vector(2 downto 0) := (others => '1');
  signal maioria  : std_logic;
  signal idx      : unsigned(2 downto 0) := (others => '0');
  signal reg      : std_logic_vector(7 downto 0) := (others => '0');
begin
  u_sinc : entity work.sinc_2ff
    generic map (N => 1, VAL_RESET => '1')
    port map (clk => clk, rst => rst, d(0) => rx, q => rx_s);

  maioria <= (amostras(0) and amostras(1)) or (amostras(0) and amostras(2))
             or (amostras(1) and amostras(2));

  process (clk)
  begin
    if rising_edge(clk) then
      valido      <= '0';
      erro_quadro <= '0';
      tick_os     <= '0';
      if rst = '1' then
        est      <= R_LIVRE;
        div      <= (others => '0');
        cont_os  <= (others => '0');
        amostras <= (others => '1');
      else
        -- base de 16x o baud; zera na borda de descida do start para alinhar
        if est = R_LIVRE or est = R_ESPERA_UM then
          div <= (others => '0');
        elsif div = DIV_OS - 1 then
          div     <= (others => '0');
          tick_os <= '1';
        else
          div <= div + 1;
        end if;

        if tick_os = '1' then
          amostras <= amostras(1 downto 0) & rx_s(0);
        end if;

        case est is
          when R_LIVRE =>
            cont_os  <= (others => '0');
            amostras <= (others => '1');
            if rx_s(0) = '0' then
              est <= R_INICIO;
            end if;

          -- meio do start bit: se voltou para 1 era ruido
          when R_INICIO =>
            if tick_os = '1' then
              cont_os <= cont_os + 1;
              if cont_os = 8 then
                cont_os <= (others => '0');
                idx     <= (others => '0');
                if maioria = '0' then
                  est <= R_DADOS;
                else
                  est <= R_LIVRE;
                end if;
              end if;
            end if;

          when R_DADOS =>
            if tick_os = '1' then
              cont_os <= cont_os + 1;
              if cont_os = 15 then
                reg <= maioria & reg(7 downto 1);   -- lsb primeiro
                if idx = 7 then
                  est <= R_PARADA;
                end if;
                idx <= idx + 1;
              end if;
            end if;

          when R_PARADA =>
            if tick_os = '1' then
              cont_os <= cont_os + 1;
              if cont_os = 15 then
                if maioria = '1' then
                  valido <= '1';
                  est    <= R_LIVRE;
                else
                  erro_quadro <= '1';
                  est         <= R_ESPERA_UM;
                end if;
              end if;
            end if;

          -- depois de erro de quadro so aceita novo start com a linha de volta em repouso
          when R_ESPERA_UM =>
            if rx_s(0) = '1' then
              est <= R_LIVRE;
            end if;
        end case;
      end if;
    end if;
  end process;

  dado <= reg;
end architecture;
