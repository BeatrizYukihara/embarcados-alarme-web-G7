#include "eventos.h"
#include <stdio.h>
#include <string.h>

namespace nucleo {

const char* nomeTipoEvento(uint8_t t) {
  static const char* nomes[] = {
    "EVIDENCIA", "AL_NORMAL", "AL_DEG", "FALHA", "FALHA_FIM",
    "ISOLADA", "REINTEGRADA", "MANUTENCAO",
    "ARMADA", "DESARMADA", "DISPARO",
    "TESTE_INICIO", "TESTE_FIM",
  };
  return t < sizeof(nomes) / sizeof(nomes[0]) ? nomes[t] : "?";
}

static const char* motivoOrigem(uint8_t origem, const char* cmd, char* buf, size_t n) {
  switch (origem) {
    case O_COMANDO_ESP:
      snprintf(buf, n, "comando %s", (cmd && *cmd) ? cmd : "remoto");
      break;
    case O_BOTAO_LOCAL: snprintf(buf, n, "botão local"); break;
    case O_CHAVE_PLACA: snprintf(buf, n, "chave da placa"); break;
    case O_TEMPORIZACAO: snprintf(buf, n, "temporização da central"); break;
    default: snprintf(buf, n, "origem não informada"); break;
  }
  return buf;
}

void GeradorEventos::definirReferencia(const Quadro& q) {
  ref_ = q;
  temRef_ = true;
  for (int z = 0; z < 4; z++) {
    incidente_[z] = 0;
    if (q.zonas[z].al()) abrirIncidente(z);  // zona já em alarme no boot: agrupa o que vier depois
  }
}

void GeradorEventos::abrirIncidente(int z) {
  incidente_[z] = proximoIncidente_ ? proximoIncidente_() : 0;
}

size_t GeradorEventos::processar(const Quadro& q, const char* ultimoCmdId,
                                 Evento out[MAX_EVENTOS_POR_QUADRO]) {
  if (!temRef_) {
    definirReferencia(q);
    return 0;
  }
  size_t n = 0;
  auto novo = [&](uint8_t tipo, uint8_t zona, const char* estado, bool deg, bool teste,
                  uint32_t inc, const char* motivo) -> Evento* {
    if (n >= MAX_EVENTOS_POR_QUADRO) return nullptr;
    Evento& e = out[n++];
    e.tipo = tipo; e.zona = zona; e.estado = estado; e.degradado = deg; e.teste = teste;
    e.incidente = inc; e.zonas_mask = 0;
    snprintf(e.motivo, sizeof(e.motivo), "%s", motivo ? motivo : "");
    return &e;
  };

  // ---------- zonas ----------
  for (int z = 0; z < 4; z++) {
    const Zona& a = ref_.zonas[z];
    const Zona& b = q.zonas[z];
    const uint8_t nz = (uint8_t)(z + 1);
    const char* est = nomeEstadoZona(b.estado);

    if (b.teste && !a.teste) novo(EV_TESTE_INICIO, nz, est, b.deg(), true, 0, "modo TESTE");
    if (b.falha && !a.falha) novo(EV_FALHA, nz, est, true, b.teste, incidente_[z], "F=1 (falha diagnosticada)");

    if (b.estado != a.estado) {
      if (b.isolada()) {
        novo(EV_ISOLADA, nz, est, true, b.teste, 0, "EN=0");
        incidente_[z] = 0;
      } else if (a.isolada()) {
        novo(EV_REINTEGRADA, nz, est, b.deg(), b.teste, 0, "EN=1");
      }

      if (b.al() && !a.al()) {
        abrirIncidente(z);
        // Normalmente vem por CONFIRMA. Se o quadro pulou direto para AL_*, a evidência
        // inicial aconteceu entre dois quadros: registra as duas no mesmo incidente.
        novo(EV_EVIDENCIA, nz, b.estado == Z_CONFIRMA ? est : "CONFIRMA", false, b.teste,
             incidente_[z], "primeira evidência (RU=01 ou 10)");
      }
      if (b.estado == Z_AL_NORMAL) {
        novo(EV_AL_NORMAL, nz, est, false, b.teste, incidente_[z], "RU=11 dentro de Tcorr");
      } else if (b.estado == Z_AL_DEG) {
        novo(EV_AL_DEG, nz, est, true, b.teste, incidente_[z],
             b.falha ? "F=1 com evidência" : "Tcorr expirou sem RU=11");
      }
      if (!b.al() && a.al()) incidente_[z] = 0;  // voltou ao repouso: incidente encerrado
    }

    if (!b.falha && a.falha) novo(EV_FALHA_FIM, nz, est, b.deg(), b.teste, 0, "falha reconhecida");
    if (!b.teste && a.teste) novo(EV_TESTE_FIM, nz, est, b.deg(), false, 0, "fim do modo TESTE");
  }

  // ---------- central ----------
  if (q.central != ref_.central) {
    char mot[64];
    const char* est = nomeEstadoCentral(q.central);
    bool algumaDeg = false;
    for (int z = 0; z < 4; z++) algumaDeg |= q.zonas[z].deg();

    if (q.central == C_DESARMADA) {
      novo(EV_DESARMADA, 0, est, algumaDeg, false, 0, motivoOrigem(q.origem, ultimoCmdId, mot, sizeof mot));
      for (int z = 0; z < 4; z++) incidente_[z] = 0;
    } else if (ref_.central == C_DESARMADA) {
      // DESARMADA -> ARMANDO ou ARMADA: um único evento ARMADA
      novo(EV_ARMADA, 0, est, algumaDeg, false, 0, motivoOrigem(q.origem, ultimoCmdId, mot, sizeof mot));
    }

    if (q.central == C_DISPARO) {
      uint8_t mask = 0;
      bool deg = false;
      uint32_t inc = 0;
      for (int z = 0; z < 4; z++) {
        if (!q.zonas[z].al()) continue;
        mask |= (uint8_t)(1 << z);
        deg |= q.zonas[z].deg();
        // incidente da primeira zona que abriu (menor número de incidente)
        if (incidente_[z] && (inc == 0 || incidente_[z] < inc)) inc = incidente_[z];
      }
      snprintf(mot, sizeof mot, "atraso de %us esgotado", (unsigned)q.atraso_s);
      Evento* e = novo(EV_DISPARO, 0, est, deg, false, inc, mot);
      if (e) e->zonas_mask = mask;
    }
  }

  ref_ = q;
  return n;
}

}  // namespace nucleo
