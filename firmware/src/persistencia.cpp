// Contadores que não podem repetir depois de um reset (seq do event_id, incidente)
// e o registro do motivo do reset para a demonstração do watchdog.
#include <Preferences.h>
#include <esp_system.h>
#include <sys/time.h>
#include "app.h"

static Preferences prefs;
static SemaphoreHandle_t mtxPersist;

// seq: em vez de gravar na flash a cada evento (desgaste), reserva blocos de 50.
// No boot começa do fim do último bloco reservado: pode pular números, mas nunca repete.
static constexpr uint32_t BLOCO_SEQ = 50;
static uint32_t seq = 0, seqReservado = 0;
static uint32_t incidente = 0;
static uint32_t boots = 0;
static esp_reset_reason_t motivo = ESP_RST_UNKNOWN;

// Memória RTC que sobrevive a reset por software/watchdog (não a falta de energia).
struct RegistroRtc {
  uint32_t magico;
  int64_t travouEmMs;    // epoch ms do travamento forçado
  char tarefa[12];
};
static constexpr uint32_t MAGICO = 0x47375244;  // "G7RD"
static RTC_NOINIT_ATTR RegistroRtc rtc;
static char travamento[12] = "";
static int64_t travouEmMs = -1;
static int64_t recuperacao = -1;

void persistenciaIniciar() {
  mtxPersist = xSemaphoreCreateMutex();
  motivo = esp_reset_reason();
  prefs.begin("g7", false);
  seqReservado = prefs.getUInt("seq_res", 0);
  seq = seqReservado;
  seqReservado += BLOCO_SEQ;
  prefs.putUInt("seq_res", seqReservado);
  incidente = prefs.getUInt("inc", 0);
  boots = prefs.getUInt("boots", 0) + 1;
  prefs.putUInt("boots", boots);

  const bool resetSoft = motivo != ESP_RST_POWERON && motivo != ESP_RST_BROWNOUT;
  if (resetSoft && rtc.magico == MAGICO && rtc.tarefa[0]) {
    memcpy(travamento, rtc.tarefa, sizeof travamento);
    travamento[sizeof travamento - 1] = '\0';
    travouEmMs = rtc.travouEmMs;
  }
  memset(&rtc, 0, sizeof rtc);
  rtc.magico = MAGICO;
}

uint32_t proximoSeq() {
  xSemaphoreTake(mtxPersist, portMAX_DELAY);
  seq++;
  if (seq >= seqReservado) {
    seqReservado += BLOCO_SEQ;
    prefs.putUInt("seq_res", seqReservado);
  }
  uint32_t s = seq;
  xSemaphoreGive(mtxPersist);
  return s;
}

uint32_t seqAtual() { return seq; }

uint32_t proximoIncidente() {
  xSemaphoreTake(mtxPersist, portMAX_DELAY);
  incidente++;
  prefs.putUInt("inc", incidente);  // incidentes são raros: grava sempre
  uint32_t i = incidente;
  xSemaphoreGive(mtxPersist);
  return i;
}

uint32_t contagemBoots() { return boots; }

const char* motivoReset() {
  switch (motivo) {
    case ESP_RST_POWERON: return "POWERON";
    case ESP_RST_EXT: return "EXT_EN";       // pino EN (inclusive o reset pedido pelo FPGA)
    case ESP_RST_SW: return "SOFTWARE";
    case ESP_RST_PANIC: return "PANIC";
    case ESP_RST_INT_WDT: return "INT_WDT";
    case ESP_RST_TASK_WDT: return "TASK_WDT";
    case ESP_RST_WDT: return "OUTRO_WDT";
    case ESP_RST_BROWNOUT: return "BROWNOUT";
    case ESP_RST_DEEPSLEEP: return "DEEPSLEEP";
    default: return "DESCONHECIDO";
  }
}

const char* travamentoAnterior() { return travamento; }
int64_t recuperacaoMs() { return recuperacao; }

void marcarMqttConectado(int64_t agora) {
  // O relógio do sistema continua contando depois de um reset por software (RTC),
  // então dá para medir travamento -> MQTT de volta sem esperar o NTP de novo.
  if (travouEmMs > 0 && recuperacao < 0 && agora > travouEmMs) recuperacao = agora - travouEmMs;
}

void travarAgora(const char* tarefa) {
  rtc.magico = MAGICO;
  rtc.travouEmMs = agoraMs();
  strncpy(rtc.tarefa, tarefa, sizeof rtc.tarefa - 1);
  rtc.tarefa[sizeof rtc.tarefa - 1] = '\0';
  Serial.printf("[wdt] travando a tarefa %s de propósito: sem alimentar o watchdog\n", tarefa);
  for (;;) vTaskDelay(pdMS_TO_TICKS(100));  // bloqueada e sem esp_task_wdt_reset()
}

bool relogioOk() { return time(nullptr) > 1700000000; }  // depois de nov/2023 = NTP já acertou

int64_t agoraMs() {
  struct timeval tv;
  gettimeofday(&tv, nullptr);
  return (int64_t)tv.tv_sec * 1000 + tv.tv_usec / 1000;
}
