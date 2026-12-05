// Declarações compartilhadas entre as tarefas do firmware.
#pragma once
#include <Arduino.h>
#include "quadro.h"
#include "comandos.h"

// ---------- estado compartilhado (protegido por g_mtx) ----------
struct Compartilhado {
  nucleo::Quadro quadro;
  bool quadroValido = false;     // já recebeu pelo menos um quadro desde o boot
  uint32_t quadroMs = 0;         // millis() do último quadro válido
  uint32_t contQuadros = 0;      // incrementa a cada quadro válido
  uint32_t quadrosRuins = 0;     // checksum errado / quadro cortado
  bool modoDegradado = false;    // pino MODO_DEGRADADO (diagnóstico separado da UART)
  char ultimoCmdId[48] = "";     // último comando entregue ao FPGA (vai no motivo do evento)
};
extern Compartilhado g;
extern SemaphoreHandle_t g_mtx;

// Pedido de "travar" pelo console serial, para demonstrar o watchdog.
enum Travar : uint8_t { TRAVAR_NADA = 0, TRAVAR_FPGA, TRAVAR_REDE, TRAVAR_CMD };
extern volatile uint8_t g_travar;
void travarAgora(const char* tarefa);  // grava o motivo na RTC e para de alimentar o watchdog

// ---------- persistencia.cpp ----------
void persistenciaIniciar();
uint32_t proximoSeq();
uint32_t proximoIncidente();
uint32_t seqAtual();
uint32_t contagemBoots();
const char* motivoReset();            // ex.: "TASK_WDT", "POWERON"
const char* travamentoAnterior();     // tarefa travada de propósito antes deste boot, ou ""
int64_t recuperacaoMs();              // tempo entre o travamento forçado e o MQTT voltar, -1 se n/a
void marcarMqttConectado(int64_t agoraMs);

// ---------- tempo ----------
bool relogioOk();
int64_t agoraMs();                    // epoch UTC em ms (só faz sentido com relogioOk())

// ---------- fpga_if.cpp ----------
void fpgaIniciar();
void tarefaFpga(void*);
bool fpgaComunicando();
struct RespostaFpga { bool ack; bool aceito; uint8_t motivo; };
RespostaFpga pedirAoFpga(uint8_t acao, uint8_t zona);
const char* motivoFpga(uint8_t m);

// ---------- rede.cpp ----------
void redeIniciar();
void tarefaRede(void*);
bool mqttConectado();
void filaEventoInserir(const char* json);
size_t filaEventoTamanho();
void sinalizarEstadoMudou();
bool publicarResposta(const char* json);  // QoS 1, sem retain
extern QueueHandle_t g_filaCmd;            // payloads de comando recebidos
constexpr size_t TAM_CMD = 512;

// ---------- comandos_tarefa.cpp ----------
void tarefaComandos(void*);
