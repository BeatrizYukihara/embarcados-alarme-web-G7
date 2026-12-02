// Regras de aceitação de comandos vindos da nuvem (g7/central1/comando).
// A ponte já autorizou o usuário; a ESP valida de novo e o FPGA tem a palavra final.
#pragma once
#include <stdint.h>
#include <stddef.h>

namespace nucleo {

enum Acao : uint8_t { A_INVALIDA, A_ARMAR, A_DESARMAR, A_ISOLAR, A_REINTEGRAR };

enum Resultado : uint8_t { R_CONFIRMADO, R_RECUSADO, R_EXPIRADO };
const char* nomeResultado(uint8_t r);

struct Comando {
  char cmd_id[48] = "";
  uint8_t acao = A_INVALIDA;
  char alvo[16] = "";
  uint8_t zona = 0;           // só ISOLAR/REINTEGRAR
  int64_t expira_ms = 0;      // epoch em ms (UTC); 0 = ausente/inválido
  char origem[12] = "";
};

Acao acaoDeTexto(const char* s);
const char* textoAcao(uint8_t a);
const char* alvoEsperado(uint8_t a);

// "2026-12-01T22:41:15.000Z" -> epoch em ms. Retorna false se o formato não for reconhecido.
bool lerIso8601(const char* s, int64_t& epoch_ms);
// epoch em ms -> "2026-12-01T22:41:15.000Z" (buf com pelo menos 25 bytes)
void escreverIso8601(int64_t epoch_ms, char* buf, size_t n);

struct Politica {
  bool permitirDesarmeRemoto;  // professor: desarme não vem do app (padrão false)
  bool permitirIsolarRemoto;   // pode ser vetado: desligue no config.h
};

struct Decisao {
  bool executar;          // true = acionar o FPGA
  uint8_t resultado;      // quando executar == false
  const char* motivo;
};

// Etapa 2 a 4 do contrato (a etapa 1, cmd_id repetido, é o CacheRespostas).
Decisao avaliarComando(const Comando& c, bool relogioOk, int64_t agora_ms, bool fpgaOk,
                       const Politica& p);

// Guarda as últimas respostas por cmd_id para responder igual a um reenvio (QoS 1 pode duplicar).
struct RespostaGuardada {
  char cmd_id[48];
  uint8_t resultado;
  char estado_central[12];
  char motivo[64];
  int64_t ts_ms;
};

class CacheRespostas {
 public:
  static constexpr size_t N = 16;
  const RespostaGuardada* buscar(const char* cmd_id) const;
  void guardar(const RespostaGuardada& r);
 private:
  RespostaGuardada itens_[N] = {};
  size_t prox_ = 0;
};

}  // namespace nucleo
