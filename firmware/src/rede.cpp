// Wi-Fi + NTP + MQTT/TLS (esp-mqtt do ESP-IDF, que tem QoS 1 com PUBACK).
// Esta tarefa nunca bloqueia por muito tempo: publica com esp_mqtt_client_enqueue()
// (quem fala com o socket é a tarefa interna do esp-mqtt) e controla a reconexão
// com espera progressiva.
#include <WiFi.h>
#include <esp_task_wdt.h>
#include <mqtt_client.h>
#include "app.h"
#include "config.h"
#include "ca_cert.h"
#include "fila.h"
#if __has_include("secrets.h")
#include "secrets.h"
#else
#error "Crie include/secrets.h a partir de include/secrets.example.h"
#endif

static const char* T_EVENTO = MQTT_PREFIX "/evento";
static const char* T_ESTADO = MQTT_PREFIX "/estado";
static const char* T_CONEXAO = MQTT_PREFIX "/conexao";
static const char* T_COMANDO = MQTT_PREFIX "/comando";
static const char* T_RESPOSTA = MQTT_PREFIX "/resposta";

QueueHandle_t g_filaCmd = nullptr;

static esp_mqtt_client_handle_t cli = nullptr;
static volatile bool conectado = false;
static volatile bool estadoMudou = true;
static volatile bool publicarOnline = false;

static nucleo::FilaEventos<FILA_EVENTOS, TAM_JSON_EVENTO> fila;
static SemaphoreHandle_t mtxFila;

bool mqttConectado() { return conectado; }

void filaEventoInserir(const char* json) {
  xSemaphoreTake(mtxFila, portMAX_DELAY);
  if (!fila.inserir(json)) Serial.println("[fila] cheia: evento mais antigo descartado");
  xSemaphoreGive(mtxFila);
}

size_t filaEventoTamanho() {
  xSemaphoreTake(mtxFila, portMAX_DELAY);
  size_t n = fila.tamanho();
  xSemaphoreGive(mtxFila);
  return n;
}

void sinalizarEstadoMudou() { estadoMudou = true; }

static int publicar(const char* topico, const char* json, bool retain) {
  if (!cli || !conectado) return -1;
  return esp_mqtt_client_enqueue(cli, topico, json, 0, 1, retain ? 1 : 0, true);
}

bool publicarResposta(const char* json) { return publicar(T_RESPOSTA, json, false) >= 0; }

// ---------- eventos do esp-mqtt (rodam na tarefa interna dele) ----------
static void aoEventoMqtt(void*, esp_event_base_t, int32_t id, void* dados) {
  auto ev = (esp_mqtt_event_handle_t)dados;
  switch ((esp_mqtt_event_id_t)id) {
    case MQTT_EVENT_CONNECTED:
      conectado = true;
      // Sessão limpa (clean session): o broker não guarda comando antigo para a ESP.
      esp_mqtt_client_subscribe(cli, T_COMANDO, 1);
      publicarOnline = true;
      estadoMudou = true;
      marcarMqttConectado(agoraMs());
      Serial.println("[mqtt] conectado");
      break;
    case MQTT_EVENT_DISCONNECTED:
      conectado = false;
      xSemaphoreTake(mtxFila, portMAX_DELAY);
      fila.cancelarEmVoo();  // será reenviado igual (mesmo event_id) ao reconectar
      xSemaphoreGive(mtxFila);
      Serial.println("[mqtt] desconectado");
      break;
    case MQTT_EVENT_PUBLISHED:  // PUBACK do QoS 1
      xSemaphoreTake(mtxFila, portMAX_DELAY);
      fila.confirmar(ev->msg_id);
      xSemaphoreGive(mtxFila);
      break;
    case MQTT_EVENT_DATA: {
      // Comando inteiro numa mensagem só (são pequenos); fragmentado é descartado.
      if (ev->current_data_offset != 0 || ev->data_len != ev->total_data_len) break;
      if (ev->topic_len != (int)strlen(T_COMANDO) || strncmp(ev->topic, T_COMANDO, ev->topic_len)) break;
      if (ev->data_len <= 0 || ev->data_len >= (int)TAM_CMD) break;
      char buf[TAM_CMD];
      memcpy(buf, ev->data, ev->data_len);
      buf[ev->data_len] = '\0';
      if (xQueueSend(g_filaCmd, buf, 0) != pdTRUE) Serial.println("[mqtt] fila de comandos cheia: descartado");
      break;
    }
    case MQTT_EVENT_ERROR:
      Serial.println("[mqtt] erro de conexão/TLS");
      break;
    default:
      break;
  }
}

// ---------- mensagens periódicas ----------
static void enviarOnline() {
  char ts[32] = "null";
  if (relogioOk()) {
    ts[0] = '"';
    nucleo::escreverIso8601(agoraMs(), ts + 1, sizeof ts - 2);
    strcat(ts, "\"");
  }
  uint32_t perdidos;
  size_t tam;
  xSemaphoreTake(mtxFila, portMAX_DELAY);
  perdidos = fila.perdidos();
  tam = fila.tamanho();
  xSemaphoreGive(mtxFila);
  char rec[24] = "null";
  if (recuperacaoMs() >= 0) snprintf(rec, sizeof rec, "%lld", (long long)recuperacaoMs());
  char json[400];
  snprintf(json, sizeof json,
           "{\"status\":\"online\",\"ts\":%s,\"rssi\":%d,\"fila\":%u,\"perdidos\":%u,"
           "\"fpga\":\"%s\",\"uptime_ms\":%lu,\"boots\":%u,\"reset\":\"%s\","
           "\"travamento_forcado\":\"%s\",\"recuperacao_ms\":%s}",
           ts, (int)WiFi.RSSI(), (unsigned)tam, (unsigned)perdidos,
           fpgaComunicando() ? "ok" : "sem_quadro", (unsigned long)millis(), (unsigned)contagemBoots(),
           motivoReset(), travamentoAnterior(), rec);
  publicar(T_CONEXAO, json, true);
}

static void enviarEstado() {
  nucleo::Quadro q;
  bool valido, deg;
  xSemaphoreTake(g_mtx, portMAX_DELAY);
  q = g.quadro;
  valido = g.quadroValido;
  deg = g.modoDegradado;
  xSemaphoreGive(g_mtx);
  if (!valido) return;  // ainda não leu o FPGA: não publica retrato inventado

  char ts[32] = "null";
  if (relogioOk()) {
    ts[0] = '"';
    nucleo::escreverIso8601(agoraMs(), ts + 1, sizeof ts - 2);
    strcat(ts, "\"");
  }
  char json[900];
  size_t p = snprintf(json, sizeof json,
                      "{\"ts\":%s,\"seq\":%u,\"central\":{\"estado\":\"%s\",\"atraso_s\":%u,"
                      "\"display\":\"%c\",\"sirene\":%s,\"modo_degradado\":%s},\"zonas\":[",
                      ts, (unsigned)seqAtual(), nucleo::nomeEstadoCentral(q.central), (unsigned)q.atraso_s,
                      nucleo::displayCentral(q.central), q.sirene ? "true" : "false", deg ? "true" : "false");
  for (int z = 0; z < 4 && p < sizeof json; z++) {
    const nucleo::Zona& zn = q.zonas[z];
    p += snprintf(json + p, sizeof json - p,
                  "%s{\"zona\":%d,\"estado\":\"%s\",\"al\":%s,\"deg\":%s,\"isolada\":%s,"
                  "\"manutencao\":%s,\"teste\":%s}",
                  z ? "," : "", z + 1, nucleo::nomeEstadoZona(zn.estado), zn.al() ? "true" : "false",
                  zn.deg() ? "true" : "false", zn.isolada() ? "true" : "false",
                  zn.falha ? "true" : "false", zn.teste ? "true" : "false");
  }
  if (p < sizeof json) snprintf(json + p, sizeof json - p, "]}");
  publicar(T_ESTADO, json, true);
}

static void enviarFila() {
  xSemaphoreTake(mtxFila, portMAX_DELAY);
  if (fila.expirou(millis(), PUBACK_TIMEOUT_MS)) fila.cancelarEmVoo();  // sem PUBACK: tenta de novo
  if (!fila.emVoo() && fila.primeiro()) {
    const int id = publicar(T_EVENTO, fila.primeiro(), false);
    if (id >= 0) fila.marcarEmVoo(id, millis());
  }
  xSemaphoreGive(mtxFila);
}

// ---------- inicialização ----------
void redeIniciar() {
  mtxFila = xSemaphoreCreateMutex();
  g_filaCmd = xQueueCreate(4, TAM_CMD);

  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(false);  // a reconexão é nossa, com espera progressiva
  WiFi.setSleep(false);

  esp_mqtt_client_config_t cfg = {};
  cfg.host = MQTT_HOST;
  cfg.port = MQTT_PORTA;
  cfg.transport = MQTT_TRANSPORT_OVER_SSL;
  cfg.cert_pem = CA_BROKER_PEM;          // valida o certificado do servidor (nada de "insecure")
  cfg.username = MQTT_USUARIO;
  cfg.password = MQTT_SENHA;
  cfg.client_id = MQTT_CLIENT_ID;
  cfg.keepalive = MQTT_KEEPALIVE_S;
  cfg.disable_clean_session = false;     // clean session = true
  cfg.lwt_topic = T_CONEXAO;
  cfg.lwt_msg = "{\"status\":\"offline\"}";
  cfg.lwt_qos = 1;
  cfg.lwt_retain = 1;
  cfg.disable_auto_reconnect = true;
  cfg.network_timeout_ms = 5000;
  cfg.buffer_size = 1024;
  cli = esp_mqtt_client_init(&cfg);
  esp_mqtt_client_register_event(cli, (esp_mqtt_event_id_t)ESP_EVENT_ANY_ID, aoEventoMqtt, nullptr);
}

// ---------- tarefa ----------
void tarefaRede(void*) {
  esp_task_wdt_add(nullptr);

  enum { WIFI_PARADO, WIFI_CONECTANDO, WIFI_OK } wifi = WIFI_PARADO;
  uint32_t wifiProx = 0, wifiInicio = 0, wifiBackoff = BACKOFF_INICIAL_MS;
  bool mqttIniciado = false, ntpIniciado = false;
  uint32_t mqttProx = 0, mqttBackoff = 2 * BACKOFF_INICIAL_MS;
  uint32_t ultEstado = 0, ultOnline = 0, ultLed = 0;
  bool led = false;

  for (;;) {
    if (g_travar == TRAVAR_REDE) travarAgora("rede");
    const uint32_t agora = millis();

    // --- Wi-Fi com espera progressiva ---
    switch (wifi) {
      case WIFI_PARADO:
        if ((int32_t)(agora - wifiProx) >= 0) {
          Serial.printf("[wifi] conectando em %s\n", WIFI_SSID);
          WiFi.begin(WIFI_SSID, WIFI_SENHA);
          wifiInicio = agora;
          wifi = WIFI_CONECTANDO;
        }
        break;
      case WIFI_CONECTANDO:
        if (WiFi.status() == WL_CONNECTED) {
          Serial.printf("[wifi] ok, IP %s, RSSI %d\n", WiFi.localIP().toString().c_str(), WiFi.RSSI());
          wifi = WIFI_OK;
          wifiBackoff = BACKOFF_INICIAL_MS;
          if (!ntpIniciado) {
            configTime(0, 0, "pool.ntp.org", "a.ntp.br");  // UTC
            ntpIniciado = true;
          }
          mqttProx = agora;
        } else if (agora - wifiInicio > WIFI_TENTATIVA_MS) {
          WiFi.disconnect();
          wifiProx = agora + wifiBackoff;
          Serial.printf("[wifi] falhou, nova tentativa em %u ms\n", (unsigned)wifiBackoff);
          wifiBackoff = min<uint32_t>(wifiBackoff * 2, BACKOFF_MAX_MS);
          wifi = WIFI_PARADO;
        }
        break;
      case WIFI_OK:
        if (WiFi.status() != WL_CONNECTED) {
          Serial.println("[wifi] caiu");
          wifi = WIFI_PARADO;
          wifiProx = agora + wifiBackoff;
        }
        break;
    }

    // --- MQTT com espera progressiva ---
    if (wifi == WIFI_OK && !conectado && (int32_t)(agora - mqttProx) >= 0) {
      if (!mqttIniciado) {
        esp_mqtt_client_start(cli);
        mqttIniciado = true;
      } else {
        esp_mqtt_client_reconnect(cli);
      }
      mqttProx = agora + mqttBackoff;
      mqttBackoff = min<uint32_t>(mqttBackoff * 2, BACKOFF_MAX_MS);
    }
    if (conectado) mqttBackoff = 2 * BACKOFF_INICIAL_MS;

    // --- publicações ---
    if (conectado) {
      if (publicarOnline || agora - ultOnline >= HEARTBEAT_MQTT_MS) {
        publicarOnline = false;
        ultOnline = agora;
        enviarOnline();
      }
      if (estadoMudou || agora - ultEstado >= ESTADO_PERIODO_MS) {
        estadoMudou = false;
        ultEstado = agora;
        enviarEstado();
      }
      enviarFila();
    }

    // LED: aceso = MQTT ok; piscando = sem rede
    if (conectado) digitalWrite(PIN_LED, HIGH);
    else if (agora - ultLed >= 300) { ultLed = agora; led = !led; digitalWrite(PIN_LED, led); }

    esp_task_wdt_reset();
    vTaskDelay(pdMS_TO_TICKS(50));
  }
}
