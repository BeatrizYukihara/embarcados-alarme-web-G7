// Gera os eventos do contrato MQTT comparando dois quadros consecutivos do FPGA.
// Quem decide é o FPGA: a ESP só descreve as mudanças que viu.
#pragma once
#include <stdint.h>
#include <stddef.h>
#include "quadro.h"

namespace nucleo {

enum TipoEvento : uint8_t {
  EV_EVIDENCIA, EV_AL_NORMAL, EV_AL_DEG, EV_FALHA, EV_FALHA_FIM,
  EV_ISOLADA, EV_REINTEGRADA, EV_MANUTENCAO,
  EV_ARMADA, EV_DESARMADA, EV_DISPARO,
  EV_TESTE_INICIO, EV_TESTE_FIM,
};

const char* nomeTipoEvento(uint8_t t);

struct Evento {
  uint8_t tipo;
  uint8_t zona;           // 0 = central, 1..4
  const char* estado;     // estado da MEF que gerou o evento
  bool degradado;
  bool teste;
  uint32_t incidente;     // 0 = sem incidente
  uint8_t zonas_mask;     // só no DISPARO: bit0 = zona 1
  char motivo[64];
};

constexpr size_t MAX_EVENTOS_POR_QUADRO = 24;

class GeradorEventos {
 public:
  // proximoIncidente: chamado ao abrir um incidente (o firmware persiste o contador em NVS).
  explicit GeradorEventos(uint32_t (*proximoIncidente)()) : proximoIncidente_(proximoIncidente) {}

  // Primeiro quadro após o boot: só guarda como referência, sem gerar eventos.
  // (O retrato retido em "estado" mostra a situação; inventar eventos aqui duplicaria histórico.)
  void definirReferencia(const Quadro& q);
  bool temReferencia() const { return temRef_; }

  // ultimoCmdId: cmd_id do último comando aceito pelo FPGA (para o motivo), pode ser "".
  size_t processar(const Quadro& novo, const char* ultimoCmdId, Evento out[MAX_EVENTOS_POR_QUADRO]);

  uint32_t incidenteDaZona(int z) const { return incidente_[z]; }

 private:
  void abrirIncidente(int z);
  uint32_t (*proximoIncidente_)();
  Quadro ref_;
  bool temRef_ = false;
  uint32_t incidente_[4] = {0, 0, 0, 0};
};

}  // namespace nucleo
