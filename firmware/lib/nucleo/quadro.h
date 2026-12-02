// Quadro de estado enviado pelo FPGA para a ESP32 pelo barramento DADOS[3:0] + REQ/ACK.
// Código puro (sem Arduino) para poder ser testado no PC (ver test/host).
//
// O FPGA manda 10 nibbles por quadro, um por handshake REQ/ACK:
//   n0  bit3 = sirene, bits2..0 = estado da central (EstadoCentral)
//   n1..n4  zona 1..4: bit3 = EM_TESTE, bits2..0 = ESTADO(2:0) da MEF_ZONA
//   n5  F_Z[3:0]  (bit0 = zona 1): falha diagnosticada / manutenção
//   n6  origem da última mudança da central (OrigemCentral)
//   n7  atraso configurado, nibble alto (segundos, 0..120)
//   n8  atraso configurado, nibble baixo
//   n9  checksum = XOR de n0..n8
#pragma once
#include <stdint.h>
#include <stddef.h>

namespace nucleo {

constexpr size_t NIBBLES_QUADRO = 10;

// Mesma codificação de ESTADO(2:0) da MEF_ZONA.vhd
enum EstadoZona : uint8_t {
  Z_ISOLADA = 0, Z_MONITORA = 1, Z_VIGIA = 2, Z_CONFIRMA = 3, Z_AL_NORMAL = 4, Z_AL_DEG = 5,
};

// Codificação da MEF central (precisa bater com a VHDL da central)
enum EstadoCentral : uint8_t {
  C_DESARMADA = 0, C_ARMANDO = 1, C_ARMADA = 2, C_ATRASO = 3, C_DISPARO = 4,
};

// Por que a central mudou de estado pela última vez
enum OrigemCentral : uint8_t {
  O_DESCONHECIDA = 0, O_COMANDO_ESP = 1, O_BOTAO_LOCAL = 2, O_CHAVE_PLACA = 3, O_TEMPORIZACAO = 4,
};

struct Zona {
  uint8_t estado = Z_ISOLADA;
  bool teste = false;
  bool falha = false;

  bool al() const { return estado == Z_CONFIRMA || estado == Z_AL_NORMAL || estado == Z_AL_DEG; }
  bool isolada() const { return estado == Z_ISOLADA; }
  // DEG da MEF: 1 em ISOLADA e AL_DEG; em MONITORA/VIGIA acompanha a falha
  bool deg() const { return estado == Z_ISOLADA || estado == Z_AL_DEG || (falha && !al()); }
};

struct Quadro {
  uint8_t central = C_DESARMADA;
  bool sirene = false;
  Zona zonas[4];
  uint8_t origem = O_DESCONHECIDA;
  uint8_t atraso_s = 0;
};

// Decodifica 10 nibbles. Retorna false se o checksum não bate ou algum campo é inválido.
bool decodificarQuadro(const uint8_t n[NIBBLES_QUADRO], Quadro& q);

// Monta os 10 nibbles (usado nos testes e para documentar o lado do FPGA).
void codificarQuadro(const Quadro& q, uint8_t n[NIBBLES_QUADRO]);

bool mesmoEstado(const Quadro& a, const Quadro& b);

const char* nomeEstadoZona(uint8_t e);
const char* nomeEstadoCentral(uint8_t e);
char displayCentral(uint8_t e);  // A / d / U, como no display de 7 segmentos

}  // namespace nucleo
