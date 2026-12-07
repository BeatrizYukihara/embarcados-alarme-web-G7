// Validação das mensagens MQTT conforme docs/mqtt.md.
// Funções puras para poderem ser testadas sem broker nem banco.

export const TIPOS_EVENTO = new Set([
  'EVIDENCIA', 'AL_NORMAL', 'AL_DEG', 'FALHA', 'FALHA_FIM',
  'ISOLADA', 'REINTEGRADA', 'MANUTENCAO',
  'ARMADA', 'DESARMADA', 'DISPARO',
  'TESTE_INICIO', 'TESTE_FIM',
]);

export const RESULTADOS = new Set(['CONFIRMADO', 'RECUSADO', 'EXPIRADO']);

function dataOuNull(v) {
  if (v == null) return null;
  const d = new Date(v);
  return Number.isNaN(d.getTime()) ? undefined : d.toISOString();
}

export function validarEvento(m) {
  const erros = [];
  if (!m || typeof m !== 'object') return { erros: ['payload não é objeto JSON'] };
  if (typeof m.event_id !== 'string' || !m.event_id) erros.push('event_id ausente');
  if (!Number.isInteger(m.zona) || m.zona < 0 || m.zona > 4) erros.push('zona deve ser 0..4');
  if (!TIPOS_EVENTO.has(m.tipo)) erros.push(`tipo inválido: ${m.tipo}`);
  const ts = dataOuNull(m.ts);
  if (ts === undefined) erros.push('ts inválido');
  if (m.tipo === 'DISPARO' && m.zonas != null &&
      !(Array.isArray(m.zonas) && m.zonas.every((z) => Number.isInteger(z) && z >= 1 && z <= 4))) {
    erros.push('zonas deve ser lista de 1..4');
  }
  if (erros.length) return { erros };

  return {
    erros: [],
    linha: {
      event_id: m.event_id,
      incident_id: m.incident_id ?? null,
      seq: Number.isInteger(m.seq) ? m.seq : null,
      zona: m.zona,
      tipo: m.tipo,
      estado: m.estado ?? null,
      degradado: !!m.degradado,
      motivo: m.motivo ?? null,
      teste: !!m.teste,
      ts_evento: ts,
      payload: m,
    },
  };
}

export function validarResposta(m) {
  if (!m || typeof m !== 'object') return { erros: ['payload não é objeto JSON'] };
  const erros = [];
  if (typeof m.cmd_id !== 'string') erros.push('cmd_id ausente');
  if (!RESULTADOS.has(m.resultado)) erros.push(`resultado inválido: ${m.resultado}`);
  return { erros };
}

export function linhasDeEstado(m, agoraIso = new Date().toISOString()) {
  if (!m || typeof m !== 'object' || !m.central || !Array.isArray(m.zonas)) {
    throw new Error('estado sem central/zonas');
  }
  const ts = dataOuNull(m.ts) ?? null;
  const linhas = [{
    zona: 0,
    estado: String(m.central.estado ?? 'DESCONHECIDO'),
    al: false, deg: !!m.central.modo_degradado, isolada: false, manutencao: false, teste: false,
    atraso_s: Number.isInteger(m.central.atraso_s) ? m.central.atraso_s : null,
    display: m.central.display ?? null,
    sirene: !!m.central.sirene,
    ts_dispositivo: ts,
    atualizado_em: agoraIso,
  }];
  for (const z of m.zonas) {
    if (!Number.isInteger(z.zona) || z.zona < 1 || z.zona > 4) continue;
    linhas.push({
      zona: z.zona,
      estado: String(z.estado ?? 'DESCONHECIDO'),
      al: !!z.al, deg: !!z.deg, isolada: !!z.isolada,
      manutencao: !!z.manutencao, teste: !!z.teste,
      atraso_s: null, display: null, sirene: null,
      ts_dispositivo: ts,
      atualizado_em: agoraIso,
    });
  }
  return linhas;
}

export function montarTextoAlerta(evento) {
  const zonas = evento.zonas?.length ? evento.zonas : (evento.zona ? [evento.zona] : []);
  const quando = new Date(evento.ts ?? Date.now()).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' });
  const teste = evento.teste ? ' [TESTE]' : '';
  const deg = evento.degradado ? ' (cobertura degradada)' : '';
  return {
    assunto: `ALARME G7${teste}: zona(s) ${zonas.join(', ') || '?'} violada(s)`,
    texto:
      `ALARME DISPARADO${teste}\n` +
      `Zonas violadas: ${zonas.join(', ') || 'não informado'}${deg}\n` +
      `Horário: ${quando}\n` +
      `Motivo: ${evento.motivo ?? '-'}\n` +
      `Evento: ${evento.event_id} / incidente ${evento.incident_id ?? '-'}\n` +
      `Verifique o painel e, se necessário, acione as providências.`,
    zonas,
  };
}

export function montarTextoZonaExtra(evento) {
  const quando = new Date(evento.ts ?? Date.now()).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' });
  const teste = evento.teste ? ' [TESTE]' : '';
  const deg = evento.degradado ? ' (sem confirmação do segundo sensor)' : '';
  return {
    assunto: `ALARME G7${teste}: zona ${evento.zona} também violada`,
    texto:
      `Com o alarme já disparado, mais uma zona foi violada${teste}\n` +
      `Zona: ${evento.zona}${deg}\n` +
      `Horário: ${quando}\n` +
      `Motivo: ${evento.motivo ?? '-'}\n` +
      `Evento: ${evento.event_id} / incidente ${evento.incident_id ?? '-'}`,
    zonas: [evento.zona],
  };
}

export function montarTextoFalha(evento) {
  const quando = new Date(evento.ts ?? Date.now()).toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' });
  const teste = evento.teste ? ' [TESTE]' : '';
  return {
    assunto: `ALARME G7${teste}: falha na zona ${evento.zona}`,
    texto:
      `Falha diagnosticada${teste}\n` +
      `Zona: ${evento.zona} (modo degradado)\n` +
      `Horário: ${quando}\n` +
      `Motivo: ${evento.motivo ?? '-'}\n` +
      `Evento: ${evento.event_id}\n` +
      `Verifique sensor, cabo e conector da zona.`,
    zonas: [evento.zona],
  };
}
