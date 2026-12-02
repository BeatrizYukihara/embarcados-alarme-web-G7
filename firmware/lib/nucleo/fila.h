// Fila circular de eventos esperando PUBACK do broker.
// Cada item guarda o JSON pronto: reenvio usa exatamente o mesmo event_id.
// Não é thread-safe sozinha: o firmware protege com mutex.
#pragma once
#include <stdint.h>
#include <stddef.h>
#include <string.h>

namespace nucleo {

template <size_t N, size_t TAM>
class FilaEventos {
 public:
  // Retorna false se precisou descartar o mais antigo (fila cheia).
  bool inserir(const char* json) {
    bool descartou = false;
    if (qtd_ == N) {  // cheia: perde o mais antigo e conta
      ini_ = (ini_ + 1) % N;
      qtd_--;
      perdidos_++;
      descartou = true;
      emVoo_ = false;
    }
    size_t pos = (ini_ + qtd_) % N;
    strncpy(itens_[pos], json, TAM - 1);
    itens_[pos][TAM - 1] = '\0';
    qtd_++;
    return !descartou;
  }

  const char* primeiro() const { return qtd_ ? itens_[ini_] : nullptr; }

  // O mais antigo foi publicado com msg_id; aguardando PUBACK.
  void marcarEmVoo(int msgId, uint32_t agoraMs) { emVoo_ = true; msgId_ = msgId; enviadoMs_ = agoraMs; }
  bool emVoo() const { return emVoo_; }
  bool expirou(uint32_t agoraMs, uint32_t limiteMs) const { return emVoo_ && (agoraMs - enviadoMs_) >= limiteMs; }

  // PUBACK chegou: remove se for o msg_id do item em voo.
  bool confirmar(int msgId) {
    if (!emVoo_ || msgId != msgId_ || qtd_ == 0) return false;
    ini_ = (ini_ + 1) % N;
    qtd_--;
    emVoo_ = false;
    return true;
  }

  // Conexão caiu: o item volta a ser "não enviado" e será reenviado igual.
  void cancelarEmVoo() { emVoo_ = false; }

  size_t tamanho() const { return qtd_; }
  uint32_t perdidos() const { return perdidos_; }

 private:
  char itens_[N][TAM];
  size_t ini_ = 0, qtd_ = 0;
  bool emVoo_ = false;
  int msgId_ = -1;
  uint32_t enviadoMs_ = 0;
  uint32_t perdidos_ = 0;
};

}  // namespace nucleo
