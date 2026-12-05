// Firmware da ESP32 do G7: ponte entre a central no FPGA (UART) e a nuvem (MQTT/TLS).
// A ESP não decide nada do alarme: só informa o que o FPGA diz e repassa pedidos
// autorizados. Se a ESP travar ou ficar sem rede, a central continua funcionando.
//
// Tarefas:
//   fpga     (prio 5, core 1) lê quadros do FPGA, gera eventos, heartbeat
//   comandos (prio 4, core 1) valida e executa comandos da nuvem
//   rede     (prio 3, core 1) Wi-Fi, NTP, MQTT, fila de eventos
//   loop()   (prio 1)         console serial de diagnóstico (não é crítica)
// As três primeiras estão inscritas no Task Watchdog.
#include <Arduino.h>
#include <esp_task_wdt.h>
#include "app.h"
#include "config.h"

Compartilhado g;
SemaphoreHandle_t g_mtx;
volatile uint8_t g_travar = TRAVAR_NADA;

void setup() {
  fpgaIniciar();  // primeiro: heartbeat em 0 e Serial2
  pinMode(PIN_LED, OUTPUT);
  Serial.begin(115200);
  delay(50);

  g_mtx = xSemaphoreCreateMutex();
  persistenciaIniciar();
  Serial.printf("\n[boot] G7 ESP32 | boot %u | reset: %s%s%s\n", (unsigned)contagemBoots(), motivoReset(),
                *travamentoAnterior() ? " | travamento forçado em: " : "", travamentoAnterior());

  // Task Watchdog: timeout e ação de reinício (panic = reinicia).
  esp_task_wdt_init(TWDT_TIMEOUT_S, true);

  redeIniciar();
  xTaskCreatePinnedToCore(tarefaFpga, "fpga", 4096, nullptr, 5, nullptr, 1);
  xTaskCreatePinnedToCore(tarefaComandos, "comandos", 6144, nullptr, 4, nullptr, 1);
  xTaskCreatePinnedToCore(tarefaRede, "rede", 6144, nullptr, 3, nullptr, 1);
  Serial.println("[boot] tarefas iniciadas. Digite 'ajuda' no monitor serial.");
}

static void status() {
  xSemaphoreTake(g_mtx, portMAX_DELAY);
  const nucleo::Quadro q = g.quadro;
  const bool valido = g.quadroValido;
  const uint32_t idade = millis() - g.quadroMs, ruins = g.quadrosRuins, cont = g.contQuadros;
  const bool deg = g.modoDegradado;
  xSemaphoreGive(g_mtx);
  Serial.printf("MQTT %s | fila %u | relógio %s | quadros %u (ruins %u)\n", mqttConectado() ? "ok" : "off",
                (unsigned)filaEventoTamanho(), relogioOk() ? "ok" : "sem NTP", (unsigned)cont, (unsigned)ruins);
  if (!valido) {
    Serial.println("FPGA: nenhum quadro recebido ainda");
    return;
  }
  Serial.printf("FPGA (há %u ms): central %s, sirene %d, atraso %us, MODO_DEGRADADO %d\n", (unsigned)idade,
                nucleo::nomeEstadoCentral(q.central), q.sirene, q.atraso_s, deg);
  for (int z = 0; z < 4; z++)
    Serial.printf("  Z%d %-9s teste %d falha %d\n", z + 1, nucleo::nomeEstadoZona(q.zonas[z].estado),
                  q.zonas[z].teste, q.zonas[z].falha);
}

void loop() {
  static String linha;
  while (Serial.available()) {
    const char ch = (char)Serial.read();
    if (ch != '\n' && ch != '\r') { if (linha.length() < 40) linha += ch; continue; }
    linha.trim();
    if (linha == "status") status();
    else if (linha == "travar fpga") g_travar = TRAVAR_FPGA;
    else if (linha == "travar rede") g_travar = TRAVAR_REDE;
    else if (linha == "travar cmd") g_travar = TRAVAR_CMD;
    else if (linha == "reiniciar") ESP.restart();
    else if (linha.length()) Serial.println("comandos: status | travar fpga | travar rede | travar cmd | reiniciar");
    linha = "";
  }
  delay(20);
}
