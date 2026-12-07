import { db } from './db.js';
import { config } from './config.js';
import { validarEvento, linhasDeEstado } from './validacao.js';
import { enviarAlertaDisparo, enviarAlertaZonaExtra, enviarAlertaFalha } from './alertas.js';

export async function tratarEvento(msg) {
  const { erros, linha } = validarEvento(msg);
  if (erros.length) {
    console.warn('[evento] descartado:', erros.join('; '), JSON.stringify(msg));
    return;
  }
  // Deduplicação: reenvio (QoS 1 ou fila local da ESP) com mesmo event_id é ignorado.
  const { data, error } = await db
    .from('eventos')
    .upsert(linha, { onConflict: 'event_id', ignoreDuplicates: true })
    .select('event_id');
  if (error) throw new Error(`insert eventos: ${error.message}`);

  const novo = data && data.length > 0;
  console.log(`[evento] ${linha.event_id} z${linha.zona} ${linha.tipo}${novo ? '' : ' (duplicado, ignorado)'}`);

  if (novo) await alertar(linha, msg);
}

// zonas ja avisadas no disparo atual (null = central fora de disparo)
let avisadas = null;

async function centralEmDisparo() {
  if (avisadas) return true;
  const { data } = await db.from('estado_atual').select('estado').eq('zona', 0).maybeSingle();
  return data?.estado === 'DISPARO';
}

async function alertar(linha, msg) {
  const erro = (e) => console.error('[alerta]', e);
  if (linha.tipo === 'DISPARO') {
    avisadas = new Set(msg.zonas ?? []);
    enviarAlertaDisparo(msg).catch(erro);
  } else if (linha.tipo === 'DESARMADA' || linha.tipo === 'ARMADA') {
    avisadas = null;
  } else if (linha.tipo === 'FALHA') {
    enviarAlertaFalha(msg).catch(erro);
  } else if (['EVIDENCIA', 'AL_NORMAL', 'AL_DEG'].includes(linha.tipo) && linha.zona >= 1) {
    if (!(await centralEmDisparo())) return;
    avisadas ??= new Set();
    if (avisadas.has(linha.zona)) return;
    avisadas.add(linha.zona);
    enviarAlertaZonaExtra(msg).catch(erro);
  }
}

export async function tratarEstado(msg) {
  const linhas = linhasDeEstado(msg);
  const { error } = await db.from('estado_atual').upsert(linhas, { onConflict: 'zona' });
  if (error) throw new Error(`upsert estado_atual: ${error.message}`);
}

let ultimoSinal = 0;

export async function tratarConexao(msg) {
  const status = msg?.status === 'online' ? 'online' : 'offline';
  if (status === 'online') ultimoSinal = Date.now();
  const linha = {
    dispositivo: config.dispositivo,
    status,
    rssi: Number.isInteger(msg?.rssi) ? msg.rssi : null,
    fila: Number.isInteger(msg?.fila) ? msg.fila : null,
    atualizado_em: new Date().toISOString(),
    ...(status === 'online' ? { ultimo_sinal: new Date().toISOString() } : {}),
  };
  const { error } = await db.from('conexao').upsert(linha, { onConflict: 'dispositivo' });
  if (error) throw new Error(`upsert conexao: ${error.message}`);
}

// Se a ESP some sem LWT (ex.: broker não percebeu ainda), marca sem_sinal.
export function iniciarVigiaHeartbeat() {
  setInterval(async () => {
    if (!ultimoSinal) return;
    if (Date.now() - ultimoSinal < config.heartbeatTimeoutS * 1000) return;
    ultimoSinal = 0;
    console.warn('[conexao] sem heartbeat; marcando sem_sinal');
    await db.from('conexao')
      .update({ status: 'sem_sinal', atualizado_em: new Date().toISOString() })
      .eq('dispositivo', config.dispositivo)
      .eq('status', 'online');
  }, 10_000);
}
