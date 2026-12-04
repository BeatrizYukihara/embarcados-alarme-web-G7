// Configuração do firmware da ESP32 (G7). Credenciais NÃO ficam aqui: veja secrets.example.h.
#pragma once

// ===================== Pinos ESP32 <-> Basys 3 =====================
// Tudo em 3,3 V dos dois lados: ligação direta (resistor de 220 R em série é opcional) e GND comum.
// Sensores ocupam JC1, JC7, JXADC1, JXADC7 e JB1, então a ESP usa o resto de JC e JXADC + Pmod JA.
// JA8 = reset da ESP (via NPN).
// Detalhes e XDC em fpga/esp32_interface.xdc e no README.

// FPGA -> ESP (entradas da ESP)
#define PIN_DADOS0        36   // JA1  (J1)   só entrada, sem pull interno: o FPGA sempre dirige
#define PIN_DADOS1        39   // JC2  (M18)
#define PIN_DADOS2        32   // JC3  (N17)
#define PIN_DADOS3        33   // JC4  (P18)
#define PIN_REQ           34   // JA2  (L2)   interrupção na subida (GPIO36/39 evitados por errata)
#define PIN_CMD_ACK       35   // JC8  (M19)
#define PIN_CMD_RES       25   // JC9  (P17)  1 = aceito, 0 = recusado (válido com CMD_ACK = 1)
#define PIN_MODO_DEG      26   // JC10 (R18)  1 = alguma zona degradada ou isolada

// ESP -> FPGA (saídas da ESP). O FPGA põe PULLDOWN nestes pinos: durante o reset da ESP
// eles ficam flutuando e precisam ser lidos como 0 (nenhum pedido).
#define PIN_ACK           23   // JA3     (J2)
#define PIN_ARM_REQ       22   // JXADC2  (L3)
#define PIN_DISARM_REQ    21   // JXADC3  (M2)  ligado, mas o firmware não usa (desarme é local)
#define PIN_ISO_REQ       19   // JXADC4  (N2)
#define PIN_ISO_ZONA0     18   // JA7     (H1)  zona - 1, bit 0
#define PIN_ISO_ZONA1     17   // JXADC8  (M3)  zona - 1, bit 1
#define PIN_ISO_SENTIDO   16   // JXADC9  (M1)  1 = isolar, 0 = reintegrar
#define PIN_HEARTBEAT      4   // JXADC10 (N1)  alterna a cada HEARTBEAT_MS

#define PIN_LED            2   // LED da placa: aceso = MQTT conectado, piscando = sem rede

// ===================== Políticas (fáceis de desligar) =====================
// Professor (02/12): desarme NÃO pelo app. O desarme oficial é o botão físico ligado no FPGA.
// Deixar 0. Com 1, volta a aceitar DESARMAR da nuvem (rascunho do desarme por voz).
#define PERMITIR_DESARME_REMOTO   0
// Isolar/reintegrar pelo app é extra e pode ser vetado: troque para 0 se o professor pedir.
// As chaves da Basys continuam isolando sem rede de qualquer forma.
#define PERMITIR_ISOLAR_REMOTO    1

// ===================== MQTT =====================
#define MQTT_PREFIX            "g7/central1"
#define MQTT_KEEPALIVE_S       30
#define ESTADO_PERIODO_MS      30000   // estado retido: a cada mudança e a cada 30 s
#define HEARTBEAT_MQTT_MS      30000   // "online" em conexao a cada 30 s
#define PUBACK_TIMEOUT_MS      10000   // sem PUBACK nesse prazo: reenvia o mesmo evento
#define FILA_EVENTOS           64      // eventos guardados durante queda de rede
#define TAM_JSON_EVENTO        448

// Reconexão com espera progressiva (Wi-Fi e MQTT): 1, 2, 4, ... até 60 s
#define BACKOFF_INICIAL_MS     1000
#define BACKOFF_MAX_MS         60000
#define WIFI_TENTATIVA_MS      15000   // tempo dado a cada WiFi.begin()

// ===================== Interface com o FPGA =====================
#define HEARTBEAT_MS           250     // o FPGA considera a ESP morta sem borda por ~2 s
#define NIBBLE_TIMEOUT_US      2000    // FPGA não baixou REQ depois do ACK: aborta o quadro
#define ENTRE_NIBBLES_MS       5       // próximo REQ do mesmo quadro tem que vir nesse prazo
#define FPGA_SEM_QUADRO_MS     3000    // sem quadro válido nesse prazo: "FPGA sem comunicação"
#define CMD_ACK_TIMEOUT_MS     2000    // prazo para o FPGA responder a um pedido
#define CMD_ESTADO_TIMEOUT_MS  1500    // após CMD_ACK, espera o quadro com o estado efetivo

// ===================== Watchdog =====================
// Tarefas críticas inscritas no Task Watchdog (fpga, rede, comandos). Sem alimentar por esse
// tempo, a ESP reinicia (panic = true). O Interrupt Watchdog já vem ligado no core (300 ms).
#define TWDT_TIMEOUT_S         5
