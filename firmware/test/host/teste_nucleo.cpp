// Testes do núcleo no PC (sem ESP32):
//   cd firmware && make -C test/host
#include <cstdio>
#include <cstring>
#include "quadro.h"
#include "eventos.h"
#include "comandos.h"
#include "fila.h"

using namespace nucleo;

static int falhas = 0, total = 0;
#define CHECK(c) do { total++; if (!(c)) { falhas++; printf("FALHOU %s:%d  %s\n", __FILE__, __LINE__, #c); } } while (0)

static uint32_t contInc = 0;
static uint32_t proxInc() { return ++contInc; }

static Quadro base() {
  Quadro q;
  q.central = C_DESARMADA;
  for (auto& z : q.zonas) z.estado = Z_MONITORA;
  q.atraso_s = 30;
  return q;
}

static void testeQuadro() {
  Quadro q = base();
  q.central = C_ATRASO; q.sirene = true;
  q.zonas[1].estado = Z_AL_DEG; q.zonas[1].falha = true; q.zonas[3].teste = true;
  q.origem = O_TEMPORIZACAO; q.atraso_s = 120;
  uint8_t n[NIBBLES_QUADRO];
  codificarQuadro(q, n);
  Quadro r;
  CHECK(decodificarQuadro(n, r));
  CHECK(mesmoEstado(q, r));
  CHECK(r.origem == O_TEMPORIZACAO);
  CHECK(r.zonas[1].deg() && r.zonas[1].al());

  n[3] ^= 0x1;  // um bit trocado na linha: checksum pega
  CHECK(!decodificarQuadro(n, r));
  n[3] ^= 0x1;
  n[0] = 0x07; n[9] = 0;  // central inválida com checksum recalculado
  for (int i = 0; i < 9; i++) n[9] ^= n[i];
  CHECK(!decodificarQuadro(n, r));
}

static void testeEventos() {
  contInc = 0;
  GeradorEventos g(proxInc);
  Evento ev[MAX_EVENTOS_POR_QUADRO];
  Quadro q = base();
  CHECK(g.processar(q, "", ev) == 0);  // referência: nada

  // arme pelo app
  q.central = C_ARMADA; q.origem = O_COMANDO_ESP;
  for (auto& z : q.zonas) z.estado = Z_VIGIA;
  size_t n = g.processar(q, "abc-123", ev);
  CHECK(n == 1 && ev[0].tipo == EV_ARMADA && strstr(ev[0].motivo, "abc-123"));

  // Z2: evidência, depois confirma: mesmo incidente
  q.zonas[1].estado = Z_CONFIRMA;
  n = g.processar(q, "", ev);
  CHECK(n == 1 && ev[0].tipo == EV_EVIDENCIA && ev[0].zona == 2 && ev[0].incidente == 1);
  q.zonas[1].estado = Z_AL_NORMAL;
  n = g.processar(q, "", ev);
  CHECK(n == 1 && ev[0].tipo == EV_AL_NORMAL && ev[0].incidente == 1);

  // Z4 pula direto para AL_DEG entre dois quadros: EVIDENCIA + AL_DEG, incidente novo
  q.zonas[3].estado = Z_AL_DEG;
  n = g.processar(q, "", ev);
  CHECK(n == 2 && ev[0].tipo == EV_EVIDENCIA && ev[1].tipo == EV_AL_DEG && ev[1].incidente == 2 && ev[1].degradado);

  // disparo: zonas 2 e 4, incidente da primeira (1)
  q.central = C_DISPARO; q.sirene = true; q.origem = O_TEMPORIZACAO;
  n = g.processar(q, "", ev);
  CHECK(n == 1 && ev[0].tipo == EV_DISPARO && ev[0].zonas_mask == 0x0A && ev[0].incidente == 1 && ev[0].degradado);

  // desarme pelo botão da casa
  q.central = C_DESARMADA; q.sirene = false; q.origem = O_BOTAO_LOCAL;
  for (auto& z : q.zonas) z.estado = Z_MONITORA;
  n = g.processar(q, "", ev);
  bool achou = false;
  for (size_t i = 0; i < n; i++)
    if (ev[i].tipo == EV_DESARMADA) achou = !strcmp(ev[i].motivo, "botão local");
  CHECK(achou);
  CHECK(g.incidenteDaZona(1) == 0);

  // isolar e reintegrar
  q.zonas[2].estado = Z_ISOLADA;
  n = g.processar(q, "", ev);
  CHECK(n == 1 && ev[0].tipo == EV_ISOLADA && ev[0].zona == 3);
  q.zonas[2].estado = Z_MONITORA;
  n = g.processar(q, "", ev);
  CHECK(n == 1 && ev[0].tipo == EV_REINTEGRADA);

  // falha e teste
  q.zonas[0].falha = true; q.zonas[0].teste = true;
  n = g.processar(q, "", ev);
  CHECK(n == 2 && ev[0].tipo == EV_TESTE_INICIO && ev[1].tipo == EV_FALHA);
  q.zonas[0].falha = false; q.zonas[0].teste = false;
  n = g.processar(q, "", ev);
  CHECK(n == 2 && ev[0].tipo == EV_FALHA_FIM && ev[1].tipo == EV_TESTE_FIM);

  // mesmo quadro de novo: nada
  CHECK(g.processar(q, "", ev) == 0);
}

static void testeComandos() {
  int64_t t;
  CHECK(lerIso8601("1970-01-01T00:00:00.000Z", t) && t == 0);
  CHECK(lerIso8601("2026-12-01T22:41:15.000Z", t) && t == 1796164875000LL);
  CHECK(lerIso8601("2026-12-01T22:41:15.5Z", t) && t == 1796164875500LL);
  CHECK(!lerIso8601("2026-12-01T22:41:15-03:00", t));
  char buf[32];
  escreverIso8601(1796164875123LL, buf, sizeof buf);
  CHECK(!strcmp(buf, "2026-12-01T22:41:15.123Z"));
  escreverIso8601(951782400000LL, buf, sizeof buf);  // 29/02/2000
  CHECK(!strcmp(buf, "2000-02-29T00:00:00.000Z"));

  Politica p{false, true};
  Comando c;
  strcpy(c.cmd_id, "x1"); c.acao = A_ARMAR; strcpy(c.alvo, "ARMADA");
  lerIso8601("2026-12-01T22:41:15.000Z", c.expira_ms);
  const int64_t antes = c.expira_ms - 5000, depois = c.expira_ms + 1;

  CHECK(avaliarComando(c, true, antes, true, p).executar);
  CHECK(avaliarComando(c, true, depois, true, p).resultado == R_EXPIRADO);
  Decisao d = avaliarComando(c, false, antes, true, p);
  CHECK(!d.executar && !strcmp(d.motivo, "sem_relogio"));
  CHECK(!avaliarComando(c, true, antes, false, p).executar);  // FPGA mudo

  c.acao = A_DESARMAR; strcpy(c.alvo, "DESARMADA");
  CHECK(avaliarComando(c, true, antes, true, p).resultado == R_RECUSADO);  // desarme remoto desligado
  p.permitirDesarmeRemoto = true;
  CHECK(avaliarComando(c, true, antes, true, p).executar);

  c.acao = A_ISOLAR; strcpy(c.alvo, "ISOLADA"); c.zona = 5;
  CHECK(!avaliarComando(c, true, antes, true, p).executar);
  c.zona = 3;
  CHECK(avaliarComando(c, true, antes, true, p).executar);
  p.permitirIsolarRemoto = false;
  CHECK(!avaliarComando(c, true, antes, true, p).executar);

  c.acao = A_ARMAR; strcpy(c.alvo, "DESARMADA");  // alvo incoerente
  CHECK(!avaliarComando(c, true, antes, true, p).executar);

  CacheRespostas cache;
  RespostaGuardada r{};
  strcpy(r.cmd_id, "abc"); r.resultado = R_CONFIRMADO;
  cache.guardar(r);
  CHECK(cache.buscar("abc") && cache.buscar("abc")->resultado == R_CONFIRMADO);
  CHECK(!cache.buscar("zzz"));
  for (int i = 0; i < 16; i++) { snprintf(r.cmd_id, sizeof r.cmd_id, "n%d", i); cache.guardar(r); }
  CHECK(!cache.buscar("abc"));  // saiu da janela de 16
}

static void testeFila() {
  FilaEventos<3, 32> f;
  CHECK(f.inserir("a") && f.inserir("b") && f.inserir("c"));
  f.marcarEmVoo(7, 100);
  CHECK(!f.confirmar(8));  // PUBACK de outro msg_id
  CHECK(f.confirmar(7) && f.tamanho() == 2 && !strcmp(f.primeiro(), "b"));
  f.marcarEmVoo(9, 200);
  f.cancelarEmVoo();  // caiu a conexão
  CHECK(!f.emVoo() && !strcmp(f.primeiro(), "b"));  // reenvia o mesmo
  CHECK(f.inserir("d") && !f.inserir("e"));  // cheia: descarta "b"
  CHECK(f.perdidos() == 1 && !strcmp(f.primeiro(), "c"));
  f.marcarEmVoo(10, 1000);
  CHECK(!f.expirou(5000, 10000) && f.expirou(11000, 10000));
}

int main() {
  testeQuadro();
  testeEventos();
  testeComandos();
  testeFila();
  printf("%d/%d verificacoes ok\n", total - falhas, total);
  return falhas ? 1 : 0;
}
