#include "comandos.h"
#include <stdio.h>
#include <string.h>

namespace nucleo {

const char* nomeResultado(uint8_t r) {
  switch (r) {
    case R_CONFIRMADO: return "CONFIRMADO";
    case R_EXPIRADO: return "EXPIRADO";
    default: return "RECUSADO";
  }
}

Acao acaoDeTexto(const char* s) {
  if (!s) return A_INVALIDA;
  if (!strcmp(s, "ARMAR")) return A_ARMAR;
  if (!strcmp(s, "DESARMAR")) return A_DESARMAR;
  if (!strcmp(s, "ISOLAR")) return A_ISOLAR;
  if (!strcmp(s, "REINTEGRAR")) return A_REINTEGRAR;
  return A_INVALIDA;
}

const char* textoAcao(uint8_t a) {
  switch (a) {
    case A_ARMAR: return "ARMAR";
    case A_DESARMAR: return "DESARMAR";
    case A_ISOLAR: return "ISOLAR";
    case A_REINTEGRAR: return "REINTEGRAR";
    default: return "?";
  }
}

const char* alvoEsperado(uint8_t a) {
  switch (a) {
    case A_ARMAR: return "ARMADA";
    case A_DESARMAR: return "DESARMADA";
    case A_ISOLAR: return "ISOLADA";
    case A_REINTEGRAR: return "MONITORA";
    default: return "";
  }
}

// Dias desde 1970-01-01 (algoritmo de Howard Hinnant, sem depender de timegm/TZ).
static int64_t diasDesdeEpoch(int y, unsigned m, unsigned d) {
  y -= m <= 2;
  const int64_t era = (y >= 0 ? y : y - 399) / 400;
  const unsigned yoe = (unsigned)(y - era * 400);
  const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
  const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
  return era * 146097 + (int64_t)doe - 719468;
}

bool lerIso8601(const char* s, int64_t& epoch_ms) {
  if (!s) return false;
  int Y, M, D, h, mi, se, ms = 0;
  int lidos = 0;
  if (sscanf(s, "%4d-%2d-%2dT%2d:%2d:%2d%n", &Y, &M, &D, &h, &mi, &se, &lidos) != 6) return false;
  const char* p = s + lidos;
  if (*p == '.') {  // fração de segundo: usa até 3 dígitos
    p++;
    int dig = 0;
    while (*p >= '0' && *p <= '9') {
      if (dig < 3) { ms = ms * 10 + (*p - '0'); dig++; }
      p++;
    }
    while (dig < 3) { ms *= 10; dig++; }
  }
  if (*p != 'Z' || p[1] != '\0') return false;  // a ponte sempre manda UTC (toISOString)
  if (M < 1 || M > 12 || D < 1 || D > 31 || h > 23 || mi > 59 || se > 60) return false;
  const int64_t dias = diasDesdeEpoch(Y, (unsigned)M, (unsigned)D);
  epoch_ms = ((dias * 86400) + h * 3600 + mi * 60 + se) * 1000 + ms;
  return true;
}

void escreverIso8601(int64_t epoch_ms, char* buf, size_t n) {
  int64_t s = epoch_ms / 1000;
  const int ms = (int)(epoch_ms % 1000);
  int64_t dias = s / 86400;
  int64_t r = s % 86400;
  // inverso de diasDesdeEpoch
  dias += 719468;
  const int64_t era = (dias >= 0 ? dias : dias - 146096) / 146097;
  const unsigned doe = (unsigned)(dias - era * 146097);
  const unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  int y = (int)(yoe + era * 400);
  const unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
  const unsigned mp = (5 * doy + 2) / 153;
  const unsigned d = doy - (153 * mp + 2) / 5 + 1;
  const unsigned m = mp < 10 ? mp + 3 : mp - 9;
  y += (m <= 2);
  snprintf(buf, n, "%04d-%02u-%02uT%02d:%02d:%02d.%03dZ", y, m, d,
           (int)(r / 3600), (int)((r % 3600) / 60), (int)(r % 60), ms);
}

Decisao avaliarComando(const Comando& c, bool relogioOk, int64_t agora_ms, bool fpgaOk,
                       const Politica& p) {
  if (c.acao == A_INVALIDA) return {false, R_RECUSADO, "acao invalida"};
  if (strcmp(c.alvo, alvoEsperado(c.acao)) != 0) return {false, R_RECUSADO, "alvo nao corresponde a acao"};
  if ((c.acao == A_ISOLAR || c.acao == A_REINTEGRAR) && (c.zona < 1 || c.zona > 4))
    return {false, R_RECUSADO, "zona invalida"};
  if (!relogioOk) return {false, R_RECUSADO, "sem_relogio"};
  if (c.expira_ms == 0) return {false, R_RECUSADO, "expira_em ausente"};
  if (agora_ms >= c.expira_ms) return {false, R_EXPIRADO, "validade vencida"};
  if (c.acao == A_DESARMAR && !p.permitirDesarmeRemoto)
    return {false, R_RECUSADO, "desarme remoto desabilitado: use o botao local"};
  if ((c.acao == A_ISOLAR || c.acao == A_REINTEGRAR) && !p.permitirIsolarRemoto)
    return {false, R_RECUSADO, "isolamento remoto desabilitado: use as chaves da placa"};
  if (!fpgaOk) return {false, R_RECUSADO, "FPGA sem comunicacao"};
  return {true, R_CONFIRMADO, ""};
}

const RespostaGuardada* CacheRespostas::buscar(const char* cmd_id) const {
  if (!cmd_id || !*cmd_id) return nullptr;
  for (const auto& r : itens_)
    if (r.cmd_id[0] && !strcmp(r.cmd_id, cmd_id)) return &r;
  return nullptr;
}

void CacheRespostas::guardar(const RespostaGuardada& r) {
  itens_[prox_] = r;
  prox_ = (prox_ + 1) % N;
}

}  // namespace nucleo
