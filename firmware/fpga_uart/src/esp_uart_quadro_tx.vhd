-- envio de quadros para a ESP32, prioridade: resposta > nack > estado
--   0x01 ESTADO   (8 bytes) a cada mudanca (min. 10 ms entre quadros) e a cada PERIODO_MS
--   0x02 RESPOSTA (3 bytes) id, aceito, motivo
--   0x03 NACK     (1 byte)  motivo: 1 checksum/truncado, 2 formato
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity esp_uart_quadro_tx is
  generic (
    PERIODO_MS   : positive := 250;
    INTERVALO_MS : positive := 10
  );
  port (
    clk       : in  std_logic;
    rst       : in  std_logic;
    tick_ms   : in  std_logic;
    estado    : in  std_logic_vector(63 downto 0);   -- byte 0 nos bits 7..0
    resp_req  : in  std_logic;
    resp_id   : in  std_logic_vector(7 downto 0);
    resp_ok   : in  std_logic;
    resp_mot  : in  std_logic_vector(2 downto 0);
    nack_req  : in  std_logic;
    nack_mot  : in  std_logic_vector(1 downto 0);
    -- uart_tx
    tx_dado   : out std_logic_vector(7 downto 0);
    tx_enviar : out std_logic;
    tx_ocup   : in  std_logic
  );
end entity;

architecture rtl of esp_uart_quadro_tx is
  type estado_t is (T_LIVRE, T_BYTE, T_ESPERA_OCUP, T_ESPERA_FIM);
  signal est : estado_t := T_LIVRE;

  type buf_t is array (0 to 11) of std_logic_vector(7 downto 0);
  signal buf  : buf_t := (others => (others => '0'));
  signal nbuf : unsigned(3 downto 0) := (others => '0');
  signal idx  : unsigned(3 downto 0) := (others => '0');

  signal resp_pend, nack_pend : std_logic := '0';
  signal r_id   : std_logic_vector(7 downto 0) := (others => '0');
  signal r_ok   : std_logic := '0';
  signal r_mot  : std_logic_vector(2 downto 0) := (others => '0');
  signal n_mot  : std_logic_vector(1 downto 0) := (others => '0');
  signal enviado  : std_logic_vector(63 downto 0) := (others => '0');
  signal ja_enviou : std_logic := '0';
  signal cont_ms  : unsigned(15 downto 0) := (others => '0');
begin
  process (clk)
    variable x : std_logic_vector(7 downto 0);
    variable b : std_logic_vector(7 downto 0);
  begin
    if rising_edge(clk) then
      tx_enviar <= '0';
      if rst = '1' then
        est       <= T_LIVRE;
        resp_pend <= '0';
        nack_pend <= '0';
        ja_enviou <= '0';
        cont_ms   <= (others => '0');
      else
        if tick_ms = '1' and cont_ms /= x"FFFF" then
          cont_ms <= cont_ms + 1;
        end if;
        -- pedidos ficam guardados ate a vez deles
        if resp_req = '1' then
          resp_pend <= '1';
          r_id <= resp_id;  r_ok <= resp_ok;  r_mot <= resp_mot;
        end if;
        if nack_req = '1' then
          nack_pend <= '1';
          n_mot <= nack_mot;
        end if;

        case est is
          when T_LIVRE =>
            if resp_pend = '1' then
              buf(0) <= x"A5";  buf(1) <= x"02";  buf(2) <= x"03";
              buf(3) <= r_id;
              buf(4) <= "0000000" & r_ok;
              buf(5) <= "00000" & r_mot;
              buf(6) <= x"02" xor x"03" xor r_id xor ("0000000" & r_ok) xor ("00000" & r_mot);
              nbuf <= to_unsigned(7, 4);
              idx  <= (others => '0');
              if resp_req = '0' then resp_pend <= '0'; end if;
              est  <= T_BYTE;
            elsif nack_pend = '1' then
              buf(0) <= x"A5";  buf(1) <= x"03";  buf(2) <= x"01";
              buf(3) <= "000000" & n_mot;
              buf(4) <= x"03" xor x"01" xor ("000000" & n_mot);
              nbuf <= to_unsigned(5, 4);
              idx  <= (others => '0');
              if nack_req = '0' then nack_pend <= '0'; end if;
              est  <= T_BYTE;
            elsif cont_ms >= PERIODO_MS
                  or ((ja_enviou = '0' or estado /= enviado) and cont_ms >= INTERVALO_MS) then
              buf(0) <= x"A5";  buf(1) <= x"01";  buf(2) <= x"08";
              x := x"01" xor x"08";
              for i in 0 to 7 loop
                b := estado(8*i+7 downto 8*i);
                buf(3 + i) <= b;
                x := x xor b;
              end loop;
              buf(11)   <= x;
              enviado   <= estado;
              ja_enviou <= '1';
              cont_ms   <= (others => '0');
              nbuf <= to_unsigned(12, 4);
              idx  <= (others => '0');
              est  <= T_BYTE;
            end if;

          when T_BYTE =>
            if tx_ocup = '0' then
              tx_dado   <= buf(to_integer(idx));
              tx_enviar <= '1';
              est       <= T_ESPERA_OCUP;
            end if;

          when T_ESPERA_OCUP =>
            if tx_ocup = '1' then
              est <= T_ESPERA_FIM;
            end if;

          when T_ESPERA_FIM =>
            if tx_ocup = '0' then
              if idx = nbuf - 1 then
                est <= T_LIVRE;
              else
                idx <= idx + 1;
                est <= T_BYTE;
              end if;
            end if;
        end case;
      end if;
    end if;
  end process;
end architecture;
