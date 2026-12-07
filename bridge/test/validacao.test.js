import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validarEvento, validarResposta, linhasDeEstado, montarTextoAlerta, montarTextoZonaExtra, montarTextoFalha } from '../src/validacao.js';

const base = { event_id: 'c1-000001', incident_id: 'c1-inc-1', seq: 1, ts: '2026-12-01T22:00:00Z', zona: 2, tipo: 'EVIDENCIA', estado: 'CONFIRMA' };

test('evento válido vira linha do banco', () => {
  const { erros, linha } = validarEvento(base);
  assert.deepEqual(erros, []);
  assert.equal(linha.event_id, 'c1-000001');
  assert.equal(linha.degradado, false);
  assert.equal(linha.teste, false);
  assert.equal(linha.ts_evento, '2026-12-01T22:00:00.000Z');
});

test('evento sem NTP (ts null) é aceito', () => {
  assert.deepEqual(validarEvento({ ...base, ts: null }).erros, []);
});

test('rejeita zona, tipo e ts inválidos', () => {
  assert.ok(validarEvento({ ...base, zona: 5 }).erros.length);
  assert.ok(validarEvento({ ...base, tipo: 'XYZ' }).erros.length);
  assert.ok(validarEvento({ ...base, ts: 'ontem' }).erros.length);
  assert.ok(validarEvento({ ...base, event_id: '' }).erros.length);
});

test('DISPARO valida lista de zonas', () => {
  assert.deepEqual(validarEvento({ ...base, zona: 0, tipo: 'DISPARO', zonas: [1, 3] }).erros, []);
  assert.ok(validarEvento({ ...base, zona: 0, tipo: 'DISPARO', zonas: [7] }).erros.length);
});

test('resposta de comando', () => {
  assert.deepEqual(validarResposta({ cmd_id: 'x', resultado: 'CONFIRMADO' }).erros, []);
  assert.ok(validarResposta({ cmd_id: 'x', resultado: 'TALVEZ' }).erros.length);
});

test('estado gera 5 linhas (central + 4 zonas)', () => {
  const linhas = linhasDeEstado({
    ts: '2026-12-01T22:00:00Z',
    central: { estado: 'ARMADA', atraso_s: 30, display: 'A', sirene: false },
    zonas: [1, 2, 3, 4].map((zona) => ({ zona, estado: 'VIGIA', isolada: zona === 3 })),
  });
  assert.equal(linhas.length, 5);
  assert.equal(linhas[0].estado, 'ARMADA');
  assert.equal(linhas[3].isolada, true);
});

test('texto do alerta informa as zonas violadas', () => {
  const m = montarTextoAlerta({ ...base, zona: 0, tipo: 'DISPARO', zonas: [1, 4], teste: true });
  assert.match(m.assunto, /zona\(s\) 1, 4/);
  assert.match(m.assunto, /TESTE/);
  assert.match(m.texto, /Zonas violadas: 1, 4/);
});

test('texto de zona extra e de falha', () => {
  const z = montarTextoZonaExtra({ ...base, zona: 3, tipo: 'AL_DEG', degradado: true });
  assert.match(z.assunto, /zona 3 também violada/);
  assert.deepEqual(z.zonas, [3]);
  const f = montarTextoFalha({ ...base, zona: 2, tipo: 'FALHA', motivo: 'F=1', teste: true });
  assert.match(f.assunto, /TESTE.*falha na zona 2/);
  assert.match(f.texto, /F=1/);
});
