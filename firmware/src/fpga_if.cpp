// Interface GPIO com a Basys 3.
//
// Quadro FPGA -> ESP (DADOS[3:0] + REQ/ACK, handshake de 4 fases por nibble):
//   1. FPGA coloca o nibble em DADOS e sobe REQ
//   2. ESP lê DADOS e sobe ACK
//   3. FPGA baixa REQ
//   4. ESP baixa ACK  -> FPGA pode mandar o próximo nibble
// O FPGA manda um quadro (10 nibbles, ver lib/nucleo/quadro.h) a cada mudança e pelo menos
// 1 vez por segundo. Assim, depois de um reset, a ESP relê o estado sozinha em até 1 s.
// Os dois lados têm timeout: se um some no meio do quadro, o outro aborta e recomeça.
// O checksum descarta quadro corrompido ou começado pela metade.
//
// Pedido ESP -> FPGA (ARM_REQ / DISARM_REQ / ISO_REQ, também 4 fases):
//   1. ESP ajusta ISO_ZONA/ISO_SENTIDO (se for isolamento) e sobe o REQ do pedido
//   2. FPGA decide, coloca CMD_RES (1 aceito / 0 recusado) e sobe CMD_ACK
//   3. ESP lê CMD_RES e baixa o REQ
//   4. FPGA baixa CMD_ACK
// O estado efetivo vem no próximo quadro.
#include <driver/gpio.h>
#include <esp_task_wdt.h>
#include <esp_timer.h>
#include "app.h"
#include "eventos.h"
#include "config.h"

static TaskHandle_t hFpga = nullptr;
static nucleo::GeradorEventos gerador(proximoIncidente);

static inline int lvl(int pin) { return gpio_get_level((gpio_num_t)pin); }

static void IRAM_ATTR isrReq() {
  BaseType_t acordou = pdFALSE;
  if (hFpga) vTaskNotifyGiveFromISR(hFpga, &acordou);
  if (acordou) { portYIELD_FROM_ISR(); }
}

void fpgaIniciar() {
  const int entradas[] = {PIN_DADOS0, PIN_DADOS1, PIN_DADOS2, PIN_DADOS3,
                          PIN_REQ, PIN_CMD_ACK, PIN_CMD_RES, PIN_MODO_DEG};
  for (int p : entradas) pinMode(p, INPUT);
  // Saídas começam em 0 antes de qualquer outra coisa: nenhum pedido "fantasma" no boot.
  const int saidas[] = {PIN_ACK, PIN_ARM_REQ, PIN_DISARM_REQ, PIN_ISO_REQ,
                        PIN_ISO_ZONA0, PIN_ISO_ZONA1, PIN_ISO_SENTIDO, PIN_HEARTBEAT};
  for (int p : saidas) { digitalWrite(p, LOW); pinMode(p, OUTPUT); digitalWrite(p, LOW); }
}

static inline uint8_t lerNibble() {
  return (uint8_t)(lvl(PIN_DADOS0) | (lvl(PIN_DADOS1) << 1) | (lvl(PIN_DADOS2) << 2) | (lvl(PIN_DADOS3) << 3));
}

// Espera REQ = 1 até o prazo. A notificação da interrupção só acorda a tarefa;
// quem decide é o nível do pino (notificação velha não engana).
static bool esperarReqAlto(uint32_t prazoMs) {
  const int64_t limite = esp_timer_get_time() + (int64_t)prazoMs * 1000;
  while (!lvl(PIN_REQ)) {
    const int64_t resta = limite - esp_timer_get_time();
    if (resta <= 0) return false;
    TickType_t t = pdMS_TO_TICKS(resta / 1000);
    ulTaskNotifyTake(pdTRUE, t ? t : 1);
  }
  return true;
}

enum class Leitura { OK, NADA, ERRO };

static Leitura lerQuadro(uint8_t n[nucleo::NIBBLES_QUADRO], uint32_t esperaPrimeiroMs) {
  for (size_t i = 0; i < nucleo::NIBBLES_QUADRO; i++) {
    if (!esperarReqAlto(i == 0 ? esperaPrimeiroMs : ENTRE_NIBBLES_MS))
      return i == 0 ? Leitura::NADA : Leitura::ERRO;
    n[i] = lerNibble();
    digitalWrite(PIN_ACK, HIGH);
    const int64_t t0 = esp_timer_get_time();
    while (lvl(PIN_REQ)) {  // o FPGA responde em ns; espera curta e limitada
      if (esp_timer_get_time() - t0 > NIBBLE_TIMEOUT_US) {
        digitalWrite(PIN_ACK, LOW);
        return Leitura::ERRO;
      }
    }
    digitalWrite(PIN_ACK, LOW);
  }
  return Leitura::OK;
}

bool fpgaComunicando() {
  xSemaphoreTake(g_mtx, portMAX_DELAY);
  bool ok = g.quadroValido && (millis() - g.quadroMs) < FPGA_SEM_QUADRO_MS;
  xSemaphoreGive(g_mtx);
  return ok;
}

// ---------- eventos -> JSON -> fila ----------
static void enfileirarEvento(const nucleo::Evento& e) {
  const uint32_t seq = proximoSeq();
  char id[24], inc[24], ts[32], zonas[16] = "";
  snprintf(id, sizeof id, "c1-%06u", (unsigned)seq);
  if (e.incidente) snprintf(inc, sizeof inc, "\"c1-inc-%04u\"", (unsigned)e.incidente);
  else strcpy(inc, "null");
  if (relogioOk()) {
    ts[0] = '"';
    nucleo::escreverIso8601(agoraMs(), ts + 1, sizeof ts - 2);
    strcat(ts, "\"");
  } else {
    strcpy(ts, "null");  // ponte grava o horário de chegada
  }
  if (e.tipo == nucleo::EV_DISPARO) {
    size_t p = 0;
    p += snprintf(zonas + p, sizeof zonas - p, ",\"zonas\":[");
    bool primeiro = true;
    for (int z = 0; z < 4; z++) {
      if (!(e.zonas_mask & (1 << z))) continue;
      p += snprintf(zonas + p, sizeof zonas - p, primeiro ? "%d" : ",%d", z + 1);
      primeiro = false;
    }
    snprintf(zonas + p, sizeof zonas - p, "]");
  }
  // Os textos vêm de tabelas fixas do firmware (sem aspas), então dá para montar direto.
  char json[TAM_JSON_EVENTO];
  snprintf(json, sizeof json,
           "{\"event_id\":\"%s\",\"incident_id\":%s,\"seq\":%u,\"ts\":%s,\"uptime_ms\":%lu,"
           "\"zona\":%u,\"tipo\":\"%s\",\"estado\":\"%s\",\"degradado\":%s,\"motivo\":\"%s\","
           "\"teste\":%s%s}",
           id, inc, (unsigned)seq, ts, (unsigned long)millis(), (unsigned)e.zona,
           nucleo::nomeTipoEvento(e.tipo), e.estado, e.degradado ? "true" : "false", e.motivo,
           e.teste ? "true" : "false", zonas);
  filaEventoInserir(json);
  Serial.printf("[evento] %s %s z%u %s\n", id, nucleo::nomeTipoEvento(e.tipo), (unsigned)e.zona, e.motivo);
}

// ---------- tarefa ----------
void tarefaFpga(void*) {
  hFpga = xTaskGetCurrentTaskHandle();
  attachInterrupt(digitalPinToInterrupt(PIN_REQ), isrReq, RISING);
  esp_task_wdt_add(nullptr);

  uint8_t n[nucleo::NIBBLES_QUADRO];
  nucleo::Evento eventos[nucleo::MAX_EVENTOS_POR_QUADRO];
  uint32_t ultimoHb = 0;
  bool hb = false;

  for (;;) {
    if (g_travar == TRAVAR_FPGA) travarAgora("fpga");

    const Leitura r = lerQuadro(n, 100);
    nucleo::Quadro q;
    if (r == Leitura::OK && nucleo::decodificarQuadro(n, q)) {
      char cmd[48];
      bool mudou;
      xSemaphoreTake(g_mtx, portMAX_DELAY);
      mudou = !g.quadroValido || !nucleo::mesmoEstado(g.quadro, q);
      g.quadro = q;
      g.quadroValido = true;
      g.quadroMs = millis();
      g.contQuadros++;
      memcpy(cmd, g.ultimoCmdId, sizeof cmd);
      xSemaphoreGive(g_mtx);

      // 1º quadro depois do boot vira referência (gerador não inventa eventos).
      const size_t ne = gerador.processar(q, cmd, eventos);
      for (size_t i = 0; i < ne; i++) enfileirarEvento(eventos[i]);
      if (mudou) sinalizarEstadoMudou();
    } else if (r != Leitura::NADA) {
      xSemaphoreTake(g_mtx, portMAX_DELAY);
      g.quadrosRuins++;
      xSemaphoreGive(g_mtx);
    }

    const bool deg = lvl(PIN_MODO_DEG);
    xSemaphoreTake(g_mtx, portMAX_DELAY);
    g.modoDegradado = deg;
    xSemaphoreGive(g_mtx);

    // Heartbeat para o FPGA: só alterna se esta tarefa está rodando de verdade.
    if (millis() - ultimoHb >= HEARTBEAT_MS) {
      ultimoHb = millis();
      hb = !hb;
      digitalWrite(PIN_HEARTBEAT, hb);
    }

    // Progresso verificado: a volta terminou (quadro lido, ou prazo de espera cumprido).
    esp_task_wdt_reset();
  }
}

// Chamado pela tarefa de comandos (uma de cada vez).
RespostaFpga pedirAoFpga(uint8_t acao, uint8_t zona) {
  int pino;
  switch (acao) {
    case nucleo::A_ARMAR: pino = PIN_ARM_REQ; break;
    case nucleo::A_DESARMAR: pino = PIN_DISARM_REQ; break;
    case nucleo::A_ISOLAR:
    case nucleo::A_REINTEGRAR: pino = PIN_ISO_REQ; break;
    default: return {false, false};
  }
  if (lvl(PIN_CMD_ACK)) return {false, false};  // FPGA ainda preso no pedido anterior

  if (pino == PIN_ISO_REQ) {
    const uint8_t z = (uint8_t)(zona - 1);
    digitalWrite(PIN_ISO_ZONA0, z & 1);
    digitalWrite(PIN_ISO_ZONA1, (z >> 1) & 1);
    digitalWrite(PIN_ISO_SENTIDO, acao == nucleo::A_ISOLAR);
    vTaskDelay(pdMS_TO_TICKS(1));  // dados estáveis antes do REQ
  }
  digitalWrite(pino, HIGH);

  RespostaFpga r{false, false};
  const uint32_t t0 = millis();
  while (millis() - t0 < CMD_ACK_TIMEOUT_MS) {
    if (lvl(PIN_CMD_ACK)) {
      r.ack = true;
      r.aceito = lvl(PIN_CMD_RES);
      break;
    }
    vTaskDelay(pdMS_TO_TICKS(1));
  }
  digitalWrite(pino, LOW);
  if (r.ack) {  // fase 4: espera o FPGA baixar CMD_ACK
    const uint32_t t1 = millis();
    while (lvl(PIN_CMD_ACK) && millis() - t1 < 500) vTaskDelay(pdMS_TO_TICKS(1));
  }
  digitalWrite(PIN_ISO_ZONA0, LOW);
  digitalWrite(PIN_ISO_ZONA1, LOW);
  digitalWrite(PIN_ISO_SENTIDO, LOW);
  return r;
}
