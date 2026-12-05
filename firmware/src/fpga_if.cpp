// Interface com a Basys 3 por UART (Serial2, 115200 8N1).
//
// Quadro nos dois sentidos: A5 | tipo | tam | dados(tam) | chk, chk = XOR de tipo, tam e dados.
//   FPGA -> ESP  0x01 ESTADO   8 bytes, a cada mudança e a cada 250 ms
//                0x02 RESPOSTA id, aceito, motivo
//                0x03 NACK     motivo (1 checksum/cortado, 2 formato)
//   ESP -> FPGA  0x10 PEDIDO   id, acao, zona
// O pedido é repetido até 3 vezes com o mesmo id se a resposta não vier em 100 ms ou vier NACK.
// O FPGA não executa duas vezes o mesmo id: só devolve a resposta guardada.
// Heartbeat e MODO_DEGRADADO continuam em pinos próprios (diagnóstico separado da UART).
#include <esp_random.h>
#include <esp_task_wdt.h>
#include "app.h"
#include "eventos.h"
#include "config.h"

static nucleo::GeradorEventos gerador(proximoIncidente);
static QueueHandle_t filaResp = nullptr;   // respostas e NACKs vindos do FPGA

struct MsgFpga { uint8_t tipo; uint8_t id; uint8_t aceito; uint8_t motivo; };

void fpgaIniciar() {
  // heartbeat em 0 antes de qualquer coisa; o pino de TX da UART fica em repouso (1) sozinho
  digitalWrite(PIN_HEARTBEAT, LOW);
  pinMode(PIN_HEARTBEAT, OUTPUT);
  pinMode(PIN_MODO_DEG, INPUT);
  Serial2.begin(FPGA_BAUD, SERIAL_8N1, PIN_UART_RX, PIN_UART_TX);
  filaResp = xQueueCreate(4, sizeof(MsgFpga));
}

bool fpgaComunicando() {
  xSemaphoreTake(g_mtx, portMAX_DELAY);
  bool ok = g.quadroValido && (millis() - g.quadroMs) < FPGA_SEM_QUADRO_MS;
  xSemaphoreGive(g_mtx);
  return ok;
}

// 8 bytes do quadro ESTADO -> Quadro (mesma struct da versão GPIO)
static bool decodificarEstado(const uint8_t* b, nucleo::Quadro& q) {
  nucleo::Quadro r;
  r.central = b[0] & 0x07;
  r.sirene = b[0] & 0x80;
  if (r.central > nucleo::C_DISPARO) return false;
  for (int z = 0; z < 4; z++) {
    r.zonas[z].estado = b[1 + z] & 0x07;
    r.zonas[z].teste = b[1 + z] & 0x08;
    r.zonas[z].falha = (b[5] >> z) & 0x01;
    if (r.zonas[z].estado > nucleo::Z_AL_DEG) return false;
  }
  r.origem = b[6] & 0x07;
  r.atraso_s = b[7];
  if (r.atraso_s > 120) return false;
  q = r;
  return true;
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

static void tratarEstado(const uint8_t* b) {
  nucleo::Quadro q;
  if (!decodificarEstado(b, q)) {
    xSemaphoreTake(g_mtx, portMAX_DELAY);
    g.quadrosRuins++;
    xSemaphoreGive(g_mtx);
    return;
  }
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

  // 1º quadro depois do boot vira referência (gerador não inventa eventos)
  nucleo::Evento eventos[nucleo::MAX_EVENTOS_POR_QUADRO];
  const size_t ne = gerador.processar(q, cmd, eventos);
  for (size_t i = 0; i < ne; i++) enfileirarEvento(eventos[i]);
  if (mudou) sinalizarEstadoMudou();
}

// ---------- recepção: máquina de estados por byte ----------
enum class Rx { INICIO, TIPO, TAM, DADOS, CHK };

void tarefaFpga(void*) {
  esp_task_wdt_add(nullptr);

  Rx est = Rx::INICIO;
  uint8_t tipo = 0, tam = 0, n = 0, chk = 0, buf[8];
  uint32_t ultimoByte = 0, ultimoHb = 0;
  bool hb = false;

  for (;;) {
    if (g_travar == TRAVAR_FPGA) travarAgora("fpga");

    // quadro parado no meio: descarta
    if (est != Rx::INICIO && millis() - ultimoByte > UART_TIMEOUT_MS) {
      est = Rx::INICIO;
      xSemaphoreTake(g_mtx, portMAX_DELAY);
      g.quadrosRuins++;
      xSemaphoreGive(g_mtx);
    }

    while (Serial2.available()) {
      const uint8_t c = (uint8_t)Serial2.read();
      ultimoByte = millis();
      switch (est) {
        case Rx::INICIO:
          if (c == 0xA5) est = Rx::TIPO;
          break;
        case Rx::TIPO:
          tipo = c; chk = c; est = Rx::TAM;
          break;
        case Rx::TAM:
          tam = c; chk ^= c; n = 0;
          est = (tam == 0) ? Rx::CHK : (tam <= sizeof buf ? Rx::DADOS : Rx::INICIO);
          break;
        case Rx::DADOS:
          buf[n++] = c; chk ^= c;
          if (n == tam) est = Rx::CHK;
          break;
        case Rx::CHK:
          est = Rx::INICIO;
          if (c != chk) {
            xSemaphoreTake(g_mtx, portMAX_DELAY);
            g.quadrosRuins++;
            xSemaphoreGive(g_mtx);
            break;
          }
          if (tipo == 0x01 && tam == 8) {
            tratarEstado(buf);
          } else if (tipo == 0x02 && tam == 3) {
            MsgFpga m{0x02, buf[0], buf[1], buf[2]};
            xQueueSend(filaResp, &m, 0);
          } else if (tipo == 0x03 && tam == 1) {
            MsgFpga m{0x03, 0, 0, buf[0]};
            xQueueSend(filaResp, &m, 0);
          }
          break;
      }
    }

    const bool deg = digitalRead(PIN_MODO_DEG);
    xSemaphoreTake(g_mtx, portMAX_DELAY);
    g.modoDegradado = deg;
    xSemaphoreGive(g_mtx);

    // heartbeat para o FPGA: só alterna se esta tarefa está rodando de verdade
    if (millis() - ultimoHb >= HEARTBEAT_MS) {
      ultimoHb = millis();
      hb = !hb;
      digitalWrite(PIN_HEARTBEAT, hb);
    }

    esp_task_wdt_reset();
    vTaskDelay(pdMS_TO_TICKS(2));
  }
}

// ---------- pedido (chamado pela tarefa de comandos, um de cada vez) ----------
static void enviarPedido(uint8_t id, uint8_t acao, uint8_t zona) {
  const uint8_t q[7] = {0xA5, 0x10, 0x03, id, acao, zona,
                        (uint8_t)(0x10 ^ 0x03 ^ id ^ acao ^ zona)};
  Serial2.write(q, sizeof q);
}

RespostaFpga pedirAoFpga(uint8_t acao, uint8_t zona) {
  // id começa aleatório: depois de um reset da ESP não repete o último id que o FPGA guardou
  static uint8_t id = 0;
  if (id == 0) id = (uint8_t)(esp_random() % 255) + 1;
  id = (id == 255) ? 1 : id + 1;

  MsgFpga m;
  while (xQueueReceive(filaResp, &m, 0) == pdTRUE) {}  // descarta resposta velha

  for (int tent = 0; tent < UART_TENTATIVAS; tent++) {
    enviarPedido(id, acao, zona);
    const uint32_t t0 = millis();
    while (millis() - t0 < UART_RESP_MS) {
      if (xQueueReceive(filaResp, &m, pdMS_TO_TICKS(10)) != pdTRUE) continue;
      if (m.tipo == 0x03) break;            // NACK: reenvia já
      if (m.id != id) continue;             // resposta de outro pedido
      return {true, m.aceito == 1, m.motivo};
    }
    esp_task_wdt_reset();
  }
  return {false, false, 0};
}

const char* motivoFpga(uint8_t m) {
  switch (m) {
    case 0: return "aceito";
    case 1: return "central nao esta desarmada";
    case 2: return "desarme remoto bloqueado";
    case 3: return "pedido invalido";
    case 4: return "FPGA sem heartbeat da ESP";
    default: return "motivo desconhecido";
  }
}
