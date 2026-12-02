#include "quadro.h"

namespace nucleo {

bool decodificarQuadro(const uint8_t n[NIBBLES_QUADRO], Quadro& q) {
  uint8_t x = 0;
  for (size_t i = 0; i < NIBBLES_QUADRO; i++) {
    if (n[i] > 0x0F) return false;
    x ^= n[i];
  }
  if (x != 0) return false;  // XOR de n0..n9 dá 0 quando o checksum está certo

  Quadro r;
  r.central = n[0] & 0x07;
  r.sirene = n[0] & 0x08;
  if (r.central > C_DISPARO) return false;
  for (int z = 0; z < 4; z++) {
    r.zonas[z].estado = n[1 + z] & 0x07;
    r.zonas[z].teste = n[1 + z] & 0x08;
    r.zonas[z].falha = (n[5] >> z) & 0x01;
    if (r.zonas[z].estado > Z_AL_DEG) return false;
  }
  r.origem = n[6];
  r.atraso_s = (uint8_t)((n[7] << 4) | n[8]);
  if (r.atraso_s > 120) return false;
  q = r;
  return true;
}

void codificarQuadro(const Quadro& q, uint8_t n[NIBBLES_QUADRO]) {
  n[0] = (q.central & 0x07) | (q.sirene ? 0x08 : 0);
  uint8_t f = 0;
  for (int z = 0; z < 4; z++) {
    n[1 + z] = (q.zonas[z].estado & 0x07) | (q.zonas[z].teste ? 0x08 : 0);
    if (q.zonas[z].falha) f |= (1 << z);
  }
  n[5] = f;
  n[6] = q.origem & 0x0F;
  n[7] = (q.atraso_s >> 4) & 0x0F;
  n[8] = q.atraso_s & 0x0F;
  uint8_t x = 0;
  for (size_t i = 0; i < 9; i++) x ^= n[i];
  n[9] = x;
}

bool mesmoEstado(const Quadro& a, const Quadro& b) {
  if (a.central != b.central || a.sirene != b.sirene || a.atraso_s != b.atraso_s) return false;
  for (int z = 0; z < 4; z++) {
    if (a.zonas[z].estado != b.zonas[z].estado || a.zonas[z].teste != b.zonas[z].teste ||
        a.zonas[z].falha != b.zonas[z].falha) return false;
  }
  return true;  // origem sozinha não muda o retrato
}

const char* nomeEstadoZona(uint8_t e) {
  switch (e) {
    case Z_ISOLADA: return "ISOLADA";
    case Z_MONITORA: return "MONITORA";
    case Z_VIGIA: return "VIGIA";
    case Z_CONFIRMA: return "CONFIRMA";
    case Z_AL_NORMAL: return "AL_NORMAL";
    case Z_AL_DEG: return "AL_DEG";
    default: return "DESCONHECIDO";
  }
}

const char* nomeEstadoCentral(uint8_t e) {
  switch (e) {
    case C_DESARMADA: return "DESARMADA";
    case C_ARMANDO: return "ARMANDO";
    case C_ARMADA: return "ARMADA";
    case C_ATRASO: return "ATRASO";
    case C_DISPARO: return "DISPARO";
    default: return "DESCONHECIDO";
  }
}

char displayCentral(uint8_t e) {
  switch (e) {
    case C_DESARMADA: return 'd';
    case C_ARMANDO:
    case C_ARMADA:
    case C_ATRASO: return 'A';
    case C_DISPARO: return 'U';
    default: return '-';
  }
}

}  // namespace nucleo
