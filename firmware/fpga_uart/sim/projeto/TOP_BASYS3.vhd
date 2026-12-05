
-- =====================================================================
-- TOP_BASYS3 - Bancada de teste de UMA MEF_ZONA na Basys 3
--
-- ENTRADAS:
--   CLK100MHZ       = Clock da placa
--   RESET_BOTAO     = Botao de reset
--   ZONA_HABILITADA = Habilita a zona
--   CENTRAL         = 0 desarmada / 1 armada
--   ARM_ACEITO      = Autorizacao para armar
--   DIAGNOSTICO_OK  = Diagnostico dos sensores OK
--   SENSOR_R        = Sensor R
--   SENSOR_U        = Sensor U
--   FALHA           = Falha diagnosticada
--   RECONHECE_DEG   = Reconhecimento da degradacao
--   MODO_TESTE      = Seleciona modo de teste
--   INJECAO_R       = Injecao do sensor R
--   INJECAO_U       = Injecao do sensor U
--   INJECAO_F       = Injecao de falha
--
-- SAIDAS:
--   SAIDA_ALARME       = Alarme
--   SAIDA_DEGRADACAO   = Degradacao
--   SAIDA_ESTADO       = Estado codificado da zona
--   SAIDA_MODO_TESTE   = Indicacao do modo de teste
--
-- Mapeamento fisico das chaves e indicadores continua no XDC.
-- Tcorr = 1 segundo para visualizacao na bancada.
-- =====================================================================

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity TOP_BASYS3 is
    port (
        -- ENTRADAS
        CLK100MHZ       : in  std_logic;
        RESET_BOTAO     : in  std_logic;

        ZONA_HABILITADA : in  std_logic;
        CENTRAL         : in  std_logic;
        ARM_ACEITO      : in  std_logic;
        DIAGNOSTICO_OK  : in  std_logic;

        SENSOR_R        : in  std_logic;
        SENSOR_U        : in  std_logic;
        FALHA           : in  std_logic;

        RECONHECE_DEG   : in  std_logic;

        MODO_TESTE      : in  std_logic;
        INJECAO_R       : in  std_logic;
        INJECAO_U       : in  std_logic;
        INJECAO_F       : in  std_logic;

        -- SAIDAS
        SAIDA_ALARME      : out std_logic;
        SAIDA_DEGRADACAO  : out std_logic;
        SAIDA_ESTADO      : out std_logic_vector(2 downto 0);
        SAIDA_MODO_TESTE  : out std_logic
    );
end TOP_BASYS3;

architecture Behavioral of TOP_BASYS3 is

    -- Sinais sincronizados das entradas
    signal entradas_s1, entradas_s2 : std_logic_vector(11 downto 0)
        := (others => '0');

    signal reset_s1, reset_s2 : std_logic := '1';

    -- Sinais internos da MEF
    signal alarme_interno       : std_logic;
    signal degradacao_interna   : std_logic;
    signal modo_teste_interno   : std_logic;
    signal estado_interno       : std_logic_vector(2 downto 0);

begin

    -- ================================================================
    -- SINCRONIZACAO DAS ENTRADAS
    -- ================================================================

    process(CLK100MHZ)
    begin
        if rising_edge(CLK100MHZ) then
            entradas_s1 <= (
                11 => INJECAO_F,
                10 => INJECAO_U,
                 9 => INJECAO_R,
                 8 => MODO_TESTE,
                 7 => RECONHECE_DEG,
                 6 => FALHA,
                 5 => SENSOR_U,
                 4 => SENSOR_R,
                 3 => DIAGNOSTICO_OK,
                 2 => ARM_ACEITO,
                 1 => CENTRAL,
                 0 => ZONA_HABILITADA
            );

            entradas_s2 <= entradas_s1;

            reset_s1 <= RESET_BOTAO;
            reset_s2 <= reset_s1;
        end if;
    end process;

    -- ================================================================
    -- INSTANCIA DA MAQUINA DE ESTADOS
    -- ================================================================

    U1: entity work.MEF_ZONA
        generic map (
            Tcorr_CYCLES => 100_000_000
        )
        port map (
            CLK            => CLK100MHZ,
            RESET          => reset_s2,

            ZONA_HABILITADA => entradas_s2(0),
            CENTRAL         => entradas_s2(1),
            ARM_ACEITO      => entradas_s2(2),
            DIAGNOSTICO_OK  => entradas_s2(3),

            SENSOR_R        => entradas_s2(4),
            SENSOR_U        => entradas_s2(5),
            FALHA           => entradas_s2(6),

            RECONHECE_DEG   => entradas_s2(7),

            MODO_TESTE      => entradas_s2(8),
            INJECAO_R       => entradas_s2(9),
            INJECAO_U       => entradas_s2(10),
            INJECAO_F       => entradas_s2(11),

            ALARME          => alarme_interno,
            DEGRADACAO      => degradacao_interna,
            EM_MODO_TESTE   => modo_teste_interno,
            ESTADO_ZONA     => estado_interno
        );

    -- ================================================================
    -- ATRIBUICAO DAS SAIDAS
    -- ================================================================

    SAIDA_ALARME     <= alarme_interno;
    SAIDA_DEGRADACAO <= degradacao_interna;
    SAIDA_ESTADO     <= estado_interno;
    SAIDA_MODO_TESTE <= modo_teste_interno;



end Behavioral;
