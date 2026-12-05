// Tarefa que trata os comandos vindos da nuvem, um de cada vez.
// Ordem (contrato MQTT): cmd_id repetido -> resposta guardada; sem relógio -> RECUSADO;
// vencido -> EXPIRADO; política (desarme/isolamento remoto); FPGA mudo -> RECUSADO;
// senão aciona o FPGA e responde com o que ele disse (resposta da UART) e o estado efetivo.
#include <ArduinoJson.h>
#include <esp_task_wdt.h>
#include "app.h"
#include "config.h"

static nucleo::CacheRespostas cache;

// cmd_id vai parar dentro de JSON e de texto: só aceita caracteres de UUID.
static bool cmdIdValido(const char* s) {
  if (!s || !*s || strlen(s) >= sizeof(nucleo::Comando::cmd_id)) return false;
  for (const char* p = s; *p; p++)
    if (!isalnum((unsigned char)*p) && *p != '-' && *p != '_') return false;
  return true;
}

static void enviarResposta(const nucleo::RespostaGuardada& r) {
  char ts[32] = "null";
  if (r.ts_ms > 0) {
    ts[0] = '"';
    nucleo::escreverIso8601(r.ts_ms, ts + 1, sizeof ts - 2);
    strcat(ts, "\"");
  }
  char json[320];
  snprintf(json, sizeof json,
           "{\"cmd_id\":\"%s\",\"resultado\":\"%s\",\"estado_central\":\"%s\",\"motivo\":\"%s\",\"ts\":%s}",
           r.cmd_id, nucleo::nomeResultado(r.resultado), r.estado_central, r.motivo, ts);
  if (!publicarResposta(json)) Serial.println("[cmd] sem MQTT: resposta não enviada (ponte marca SEM_CONFIRMACAO)");
  Serial.printf("[cmd] %s -> %s (%s)\n", r.cmd_id, nucleo::nomeResultado(r.resultado), r.motivo);
}

static void responder(const char* cmdId, uint8_t resultado, const char* motivo) {
  nucleo::RespostaGuardada r{};
  strncpy(r.cmd_id, cmdId, sizeof r.cmd_id - 1);
  r.resultado = resultado;
  xSemaphoreTake(g_mtx, portMAX_DELAY);
  strncpy(r.estado_central, g.quadroValido ? nucleo::nomeEstadoCentral(g.quadro.central) : "DESCONHECIDO",
          sizeof r.estado_central - 1);
  xSemaphoreGive(g_mtx);
  strncpy(r.motivo, motivo, sizeof r.motivo - 1);
  r.ts_ms = relogioOk() ? agoraMs() : 0;
  cache.guardar(r);
  enviarResposta(r);
}

static bool lerComando(const char* txt, nucleo::Comando& c) {
  JsonDocument doc;
  if (deserializeJson(doc, txt)) return false;
  const char* id = doc["cmd_id"] | "";
  if (!cmdIdValido(id)) return false;
  strncpy(c.cmd_id, id, sizeof c.cmd_id - 1);
  c.acao = nucleo::acaoDeTexto(doc["acao"] | "");
  strncpy(c.alvo, doc["alvo"] | "", sizeof c.alvo - 1);
  c.zona = doc["zona"] | 0;
  strncpy(c.origem, doc["origem"] | "", sizeof c.origem - 1);
  if (!nucleo::lerIso8601(doc["expira_em"] | "", c.expira_ms)) c.expira_ms = 0;
  return true;
}

void tarefaComandos(void*) {
  esp_task_wdt_add(nullptr);
  const nucleo::Politica politica{PERMITIR_DESARME_REMOTO != 0, PERMITIR_ISOLAR_REMOTO != 0};
  char txt[TAM_CMD];

  for (;;) {
    if (g_travar == TRAVAR_CMD) travarAgora("cmd");
    esp_task_wdt_reset();
    if (xQueueReceive(g_filaCmd, txt, pdMS_TO_TICKS(500)) != pdTRUE) continue;

    nucleo::Comando c;
    if (!lerComando(txt, c)) {
      Serial.println("[cmd] payload inválido ou sem cmd_id: ignorado");
      continue;
    }
    Serial.printf("[cmd] recebido %s %s z%u (origem %s)\n", c.cmd_id, nucleo::textoAcao(c.acao), c.zona, c.origem);

    // 1. Reenvio (QoS 1 pode entregar 2 vezes): devolve a mesma resposta, não aciona o FPGA.
    if (const nucleo::RespostaGuardada* r = cache.buscar(c.cmd_id)) {
      Serial.println("[cmd] cmd_id repetido: reenviando resposta conhecida");
      enviarResposta(*r);
      continue;
    }

    // 2 a 4. Relógio, validade, política e FPGA.
    const nucleo::Decisao d = nucleo::avaliarComando(c, relogioOk(), agoraMs(), fpgaComunicando(), politica);
    if (!d.executar) {
      responder(c.cmd_id, d.resultado, d.motivo);
      continue;
    }

    // Aciona o FPGA. O cmd_id fica registrado antes para o evento ARMADA sair com o motivo certo.
    uint32_t quadrosAntes;
    xSemaphoreTake(g_mtx, portMAX_DELAY);
    strncpy(g.ultimoCmdId, c.cmd_id, sizeof g.ultimoCmdId - 1);
    xSemaphoreGive(g_mtx);

    const RespostaFpga rf = pedirAoFpga(c.acao, c.zona);
    esp_task_wdt_reset();
    if (!rf.ack) {
      responder(c.cmd_id, nucleo::R_RECUSADO, "FPGA nao respondeu pela UART");
      continue;
    }

    // Espera um quadro novo para informar o estado efetivo (o FPGA manda logo após mudar).
    xSemaphoreTake(g_mtx, portMAX_DELAY);
    quadrosAntes = g.contQuadros;
    xSemaphoreGive(g_mtx);
    const uint32_t t0 = millis();
    for (;;) {
      xSemaphoreTake(g_mtx, portMAX_DELAY);
      const bool novo = g.contQuadros != quadrosAntes;
      xSemaphoreGive(g_mtx);
      if (novo || millis() - t0 >= CMD_ESTADO_TIMEOUT_MS) break;
      vTaskDelay(pdMS_TO_TICKS(10));
    }
    char mot[64];
    if (rf.aceito) snprintf(mot, sizeof mot, "confirmado pelo FPGA");
    else snprintf(mot, sizeof mot, "FPGA recusou: %s", motivoFpga(rf.motivo));
    responder(c.cmd_id, rf.aceito ? nucleo::R_CONFIRMADO : nucleo::R_RECUSADO, mot);
  }
}
