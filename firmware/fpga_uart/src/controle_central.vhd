-- controle de arme/desarme e isolamento da central (G7)
-- junta os comandos locais (SW15, BTND, botao da casa, BTNR) com os pedidos vindos da ESP32
-- e gera um unico sinal ARMADA para a Zona_Geral (seg) e para as MEF_ZONA (CENTRAL/ARM_ACEITO).
-- os pedidos remotos sao validados aqui, nao na ESP. sem ESP tudo continua funcionando.
--
-- acoes (PED_ACAO): 1 armar, 2 desarmar, 3 isolar, 4 reintegrar, 5 reconhecer DEG
-- motivo da resposta: 0 ok, 1 central nao esta desarmada, 2 desarme remoto proibido, 3 pedido invalido
-- CENTRAL_EST: 0 desarmada, 1 armando, 2 armada, 3 atraso, 4 disparo
-- ORIGEM: 1 esp, 2 botao, 3 chave
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity controle_central is
  generic (
    CLK_HZ         : positive := 100000000;
    DEBOUNCE_MS    : positive := 20;
    PARTIDA_MS     : positive := 100;
    RECONHECE_MS   : positive := 100;
    DESARME_REMOTO : boolean  := false   -- professor: desarme so pelo botao fisico
  );
  port (
    clk            : in  std_logic;
    rst            : in  std_logic;

    -- comandos locais
    SW_ARME        : in  std_logic;                     -- SW15: subida arma, descida desarma
    BTN_DESARME    : in  std_logic;                     -- BTND (ativo alto)
    BTN_DESARME_N  : in  std_logic;                     -- botao da casa, ativo baixo (pullup)
    BTN_RECONHECE  : in  std_logic;                     -- BTNR
    SW_EN          : in  std_logic_vector(3 downto 0);  -- SW3..SW6
    SEL_ATRASO     : in  std_logic_vector(1 downto 0);  -- SW1, SW2

    -- retorno da Zona_Geral
    ALARME_CENTRAL : in  std_logic;
    STEMP          : in  std_logic;

    -- pedido da interface da ESP (valido por 1 ciclo)
    PED_VALIDO     : in  std_logic;
    PED_ACAO       : in  std_logic_vector(2 downto 0);
    PED_ZONA       : in  std_logic_vector(2 downto 0);
    RESP_VALIDA    : out std_logic;
    RESP_ACEITO    : out std_logic;
    RESP_MOTIVO    : out std_logic_vector(2 downto 0);

    -- para a Zona_Geral e as zonas
    ARMADA         : out std_logic;
    EN_Z           : out std_logic_vector(3 downto 0);
    RECONHECE_DEG  : out std_logic;

    -- estado para a ESP
    CENTRAL_EST    : out std_logic_vector(2 downto 0);
    ORIGEM         : out std_logic_vector(2 downto 0);
    ATRASO_S       : out std_logic_vector(6 downto 0);
    ISO_REMOTO     : out std_logic_vector(3 downto 0)
  );
  attribute X_INTERFACE_INFO : string;
  attribute X_INTERFACE_PARAMETER : string;
  attribute X_INTERFACE_INFO of rst : signal is "xilinx.com:signal:reset:1.0 rst RST";
  attribute X_INTERFACE_PARAMETER of rst : signal is "POLARITY ACTIVE_HIGH";
end entity;

architecture rtl of controle_central is
  constant DIV_MS : positive := CLK_HZ / 1000;

  signal div      : unsigned(19 downto 0) := (others => '0');
  signal tick_ms  : std_logic := '0';
  signal partida  : unsigned(9 downto 0) := (others => '0');
  signal pronto   : std_logic := '0';

  -- entradas sincronizadas: 0 SW_ARME, 1 desarme (BTND ou casa), 2 reconhece, 3 alarme, 4 stemp
  signal ent, ent_s : std_logic_vector(4 downto 0);
  signal en_s       : std_logic_vector(3 downto 0);
  signal en_ant     : std_logic_vector(3 downto 0) := (others => '0');

  -- debounce dos 3 comandos locais
  type cont_arr is array (0 to 2) of unsigned(7 downto 0);
  signal deb_cont : cont_arr := (others => (others => '0'));
  signal deb      : std_logic_vector(2 downto 0) := (others => '0');
  signal deb_ant  : std_logic_vector(2 downto 0) := (others => '0');

  signal armada_r   : std_logic := '0';
  signal armando    : std_logic := '0';
  signal viu_stemp  : std_logic := '0';
  signal origem_r   : unsigned(2 downto 0) := (others => '0');
  signal iso_r      : std_logic_vector(3 downto 0) := (others => '0');
  signal rec_cont   : unsigned(7 downto 0) := (others => '0');
  signal est        : unsigned(2 downto 0);
  signal desarmada  : std_logic;
begin
  ent <= STEMP & ALARME_CENTRAL & BTN_RECONHECE
         & (BTN_DESARME or not BTN_DESARME_N) & SW_ARME;

  u_sinc : entity work.sinc_2ff
    generic map (N => 5, VAL_RESET => '0')
    port map (clk => clk, rst => '0', d => ent, q => ent_s);

  u_sinc_en : entity work.sinc_2ff
    generic map (N => 4, VAL_RESET => '0')
    port map (clk => clk, rst => '0', d => SW_EN, q => en_s);

  -- estado efetivo (a Zona_Geral nao tem saida de estado, entao e deduzido de alarme/stemp)
  est <= to_unsigned(0, 3) when armada_r = '0' else
         to_unsigned(4, 3) when ent_s(3) = '1' else
         to_unsigned(1, 3) when armando = '1' else
         to_unsigned(3, 3) when ent_s(4) = '1' else
         to_unsigned(2, 3);
  desarmada <= not armada_r;

  process (clk)
    variable armar, desarmar : boolean;
    variable z : integer range 0 to 7;
  begin
    if rising_edge(clk) then
      tick_ms     <= '0';
      RESP_VALIDA <= '0';
      if rst = '1' then
        div       <= (others => '0');
        partida   <= (others => '0');
        pronto    <= '0';
        armada_r  <= '0';
        armando   <= '0';
        viu_stemp <= '0';
        origem_r  <= (others => '0');
        iso_r     <= (others => '0');
        rec_cont  <= (others => '0');
        deb_cont  <= (others => (others => '0'));
        deb       <= ent_s(2 downto 0);
        deb_ant   <= ent_s(2 downto 0);
        en_ant    <= en_s;
      else
        if div = DIV_MS - 1 then
          div     <= (others => '0');
          tick_ms <= '1';
        else
          div <= div + 1;
        end if;

        -- debounce: a entrada tem que ficar DEBOUNCE_MS diferente do valor filtrado
        for i in 0 to 2 loop
          if ent_s(i) = deb(i) then
            deb_cont(i) <= (others => '0');
          elsif tick_ms = '1' then
            if deb_cont(i) >= DEBOUNCE_MS - 1 then
              deb(i)      <= ent_s(i);
              deb_cont(i) <= (others => '0');
            else
              deb_cont(i) <= deb_cont(i) + 1;
            end if;
          end if;
        end loop;
        deb_ant <= deb;
        en_ant  <= en_s;

        -- na partida ignora bordas: ligar a placa com SW15 em cima nao arma
        if pronto = '0' then
          deb_ant <= deb;
          if tick_ms = '1' then
            if partida >= PARTIDA_MS then
              pronto <= '1';
            else
              partida <= partida + 1;
            end if;
          end if;
        end if;

        armar    := false;
        desarmar := false;

        if pronto = '1' then
          -- desarme local tem prioridade sobre qualquer outro comando
          if deb(1) = '1' and deb_ant(1) = '0' then
            desarmar := true;
            origem_r <= to_unsigned(2, 3);
          elsif deb(0) = '0' and deb_ant(0) = '1' then
            desarmar := true;
            origem_r <= to_unsigned(3, 3);
          elsif deb(0) = '1' and deb_ant(0) = '0' and armada_r = '0' then
            armar    := true;
            origem_r <= to_unsigned(3, 3);
          end if;
        end if;

        -- pedido da ESP: responde no ciclo seguinte
        if PED_VALIDO = '1' then
          RESP_VALIDA <= '1';
          RESP_ACEITO <= '0';
          RESP_MOTIVO <= "011";
          z := to_integer(unsigned(PED_ZONA));
          case PED_ACAO is
            when "001" =>
              if armada_r = '1' or desarmar then
                RESP_MOTIVO <= "001";
              else
                RESP_ACEITO <= '1';  RESP_MOTIVO <= "000";
                armar    := true;
                origem_r <= to_unsigned(1, 3);
              end if;
            when "010" =>
              if not DESARME_REMOTO then
                RESP_MOTIVO <= "010";
              else
                RESP_ACEITO <= '1';  RESP_MOTIVO <= "000";
                desarmar := true;
                origem_r <= to_unsigned(1, 3);
              end if;
            when "011" | "100" =>
              if z < 1 or z > 4 then
                RESP_MOTIVO <= "011";
              elsif armada_r = '1' then
                RESP_MOTIVO <= "001";
              else
                RESP_ACEITO <= '1';  RESP_MOTIVO <= "000";
                if PED_ACAO = "011" then
                  iso_r(z - 1) <= '1';
                else
                  iso_r(z - 1) <= '0';
                end if;
              end if;
            when "101" =>
              if armada_r = '1' then
                RESP_MOTIVO <= "001";
              else
                RESP_ACEITO <= '1';  RESP_MOTIVO <= "000";
                rec_cont <= to_unsigned(RECONHECE_MS, 8);
              end if;
            when others =>
              null;
          end case;
        end if;

        if desarmar then
          armada_r <= '0';
          armando  <= '0';
        elsif armar then
          armada_r  <= '1';
          armando   <= '1';
          viu_stemp <= '0';
        end if;

        -- tempo de saida: termina quando o stemp da Zona_Geral sobe e desce
        if armando = '1' then
          if ent_s(4) = '1' then
            viu_stemp <= '1';
          elsif viu_stemp = '1' then
            armando <= '0';
          end if;
        end if;

        -- baixar a chave de uma zona devolve o controle dela para a chave local
        for i in 0 to 3 loop
          if en_s(i) = '0' and en_ant(i) = '1' then
            iso_r(i) <= '0';
          end if;
        end loop;

        if tick_ms = '1' and rec_cont /= 0 then
          rec_cont <= rec_cont - 1;
        end if;
      end if;
    end if;
  end process;

  ARMADA        <= armada_r;
  EN_Z          <= SW_EN and not iso_r;
  RECONHECE_DEG <= '1' when deb(2) = '1' or rec_cont /= 0 else '0';
  CENTRAL_EST   <= std_logic_vector(est);
  ORIGEM        <= std_logic_vector(origem_r);
  ISO_REMOTO    <= iso_r;

  -- atraso nominal do temporizador da Zona_Geral (15/30/45/60)
  with SEL_ATRASO select ATRASO_S <=
    std_logic_vector(to_unsigned(15, 7)) when "00",
    std_logic_vector(to_unsigned(30, 7)) when "01",
    std_logic_vector(to_unsigned(45, 7)) when "10",
    std_logic_vector(to_unsigned(60, 7)) when others;
end architecture;
