
-- =====================================================================
-- MEF_ZONA - Maquina de estados de uma zona
--
-- CENTRAL:
--   0 = Central desarmada
--   1 = Central armada
--
-- ESTADOS:
--   000 = ISOLADA
--   001 = MONITORA
--   010 = VIGIA
--   011 = CONFIRMA
--   100 = AL_NORMAL
--   101 = AL_DEG
-- =====================================================================

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity MEF_ZONA is
    generic (
        Tcorr_CYCLES : positive := 10_000_000
    );
    port (
        -- ENTRADAS PRINCIPAIS
        CLK                  : in  std_logic;
        RESET                : in  std_logic;

        ZONA_HABILITADA      : in  std_logic;
        CENTRAL              : in  std_logic;
        ARM_ACEITO           : in  std_logic;
        DIAGNOSTICO_OK       : in  std_logic;

        -- SENSORES
        SENSOR_R             : in  std_logic;
        SENSOR_U             : in  std_logic;
        FALHA                : in  std_logic;

        -- RECONHECIMENTO
        RECONHECE_DEG        : in  std_logic;

        -- MODO DE TESTE
        MODO_TESTE           : in  std_logic;
        INJECAO_R            : in  std_logic;
        INJECAO_U            : in  std_logic;
        INJECAO_F            : in  std_logic;

        -- SAIDAS
        ALARME               : out std_logic;
        DEGRADACAO           : out std_logic;
        EM_MODO_TESTE        : out std_logic;

        ESTADO_ZONA          : out std_logic_vector(2 downto 0)
    );
end MEF_ZONA;

architecture Behavioral of MEF_ZONA is

    type tipo_estado is (
        ISOLADA,
        MONITORA,
        VIGIA,
        CONFIRMA,
        AL_NORMAL,
        AL_DEG
    );

    signal estado_atual, proximo_estado : tipo_estado := ISOLADA;

    signal contador : natural range 0 to Tcorr_CYCLES := 0;
    signal tcorr_ok : std_logic;

    -- Entradas efetivas dos sensores
    signal r_ef, u_ef, f_ef : std_logic;

begin

    -- Seleciona sensores reais ou entradas de teste
    r_ef <= INJECAO_R when MODO_TESTE = '1' else SENSOR_R;
    u_ef <= INJECAO_U when MODO_TESTE = '1' else SENSOR_U;
    f_ef <= INJECAO_F when MODO_TESTE = '1' else FALHA;

    tcorr_ok <= '1' when contador < Tcorr_CYCLES else '0';

    -- ================================================================
    -- PROCESSO 1: REGISTRO DE ESTADO E CONTADOR
    -- ================================================================

    process(CLK)
    begin
        if rising_edge(CLK) then

            if RESET = '1' then
                estado_atual <= ISOLADA;
                contador <= 0;

            else
                estado_atual <= proximo_estado;

                if proximo_estado = CONFIRMA then
                    if contador < Tcorr_CYCLES then
                        contador <= contador + 1;
                    end if;
                else
                    contador <= 0;
                end if;

            end if;
        end if;
    end process;

    -- ================================================================
    -- PROCESSO 2: LOGICA DE PROXIMO ESTADO
    -- ================================================================

    process(estado_atual, ZONA_HABILITADA, CENTRAL,
            ARM_ACEITO, DIAGNOSTICO_OK,
            r_ef, u_ef, f_ef, RECONHECE_DEG, tcorr_ok)
    begin

        proximo_estado <= estado_atual;

        if ZONA_HABILITADA = '0' then

            proximo_estado <= ISOLADA;

        else

            case estado_atual is

                when ISOLADA =>

                    if CENTRAL = '0' then
                        proximo_estado <= MONITORA;
                    end if;

                when MONITORA =>

                    if ARM_ACEITO = '1' and DIAGNOSTICO_OK = '1'
                       and r_ef = '0' and u_ef = '0' then

                        proximo_estado <= VIGIA;
                    end if;

                when VIGIA =>

                    if CENTRAL = '0' then
                        proximo_estado <= MONITORA;

                    elsif f_ef = '1' and (r_ef = '1' or u_ef = '1') then
                        proximo_estado <= AL_DEG;

                    elsif r_ef = '1' and u_ef = '1' then
                        proximo_estado <= AL_NORMAL;

                    elsif r_ef = '1' or u_ef = '1' then
                        proximo_estado <= CONFIRMA;

                    end if;

                when CONFIRMA =>

                    if CENTRAL = '0' then
                        proximo_estado <= MONITORA;

                    elsif f_ef = '1' then
                        proximo_estado <= AL_DEG;

                    elsif r_ef = '1' and u_ef = '1' then
                        proximo_estado <= AL_NORMAL;

                    elsif tcorr_ok = '0' then
                        proximo_estado <= AL_DEG;

                    end if;

                when AL_NORMAL =>

                    if f_ef = '1' then
                        proximo_estado <= AL_DEG;

                    elsif CENTRAL = '0' then
                        proximo_estado <= MONITORA;

                    end if;

                when AL_DEG =>

                    if CENTRAL = '0' and RECONHECE_DEG = '1'
                       and DIAGNOSTICO_OK = '1' and f_ef = '0'
                       and r_ef = '0' and u_ef = '0' then

                        proximo_estado <= MONITORA;

                    end if;

            end case;

        end if;

    end process;

    -- ================================================================
    -- PROCESSO 3: SAIDAS REGISTRADAS
    -- ================================================================

    process(CLK)
    begin

        if rising_edge(CLK) then

            if RESET = '1' then

                ALARME <= '0';
                DEGRADACAO <= '1';
                ESTADO_ZONA <= "000";

            else

                case proximo_estado is

                    when ISOLADA =>
                        ALARME <= '0';
                        DEGRADACAO <= '1';
                        ESTADO_ZONA <= "000";

                    when MONITORA =>
                        ALARME <= '0';
                        DEGRADACAO <= f_ef;
                        ESTADO_ZONA <= "001";

                    when VIGIA =>
                        ALARME <= '0';
                        DEGRADACAO <= f_ef;
                        ESTADO_ZONA <= "010";

                    when CONFIRMA =>
                        ALARME <= '1';
                        DEGRADACAO <= '0';
                        ESTADO_ZONA <= "011";

                    when AL_NORMAL =>
                        ALARME <= '1';
                        DEGRADACAO <= '0';
                        ESTADO_ZONA <= "100";

                    when AL_DEG =>
                        ALARME <= '1';
                        DEGRADACAO <= '1';
                        ESTADO_ZONA <= "101";

                end case;

            end if;

            EM_MODO_TESTE <= MODO_TESTE;

        end if;

    end process;

end Behavioral;
