// Caminho do comando: painel/agente -> (API autentica) -> aqui -> MQTT -> ESP32 -> FPGA.
import { randomUUID } from 'node:crypto';
import { db } from './db.js';
import { config, topicos } from './config.js';
import { validarResposta } from './validacao.js';

const ALVO = { ARMAR: 'ARMADA', DESARMAR: 'DESARMADA', ISOLAR: 'ISOLADA', REINTEGRAR: 'MONITORA' };
const DE_ZONA = new Set(['ISOLAR', 'REINTEGRAR']);

// Ações que reduzem a proteção e por isso exigem senha (reautenticação).
export const EXIGE_SENHA = new Set(['DESARMAR', 'ISOLAR']);
const FOLGA_MS = 5000; // espera extra depois de expira_em antes de marcar SEM_CONFIRMACAO

let publicar = null;
export function usarPublicador(fn) { publicar = fn; }

export class ErroComando extends Error {
  constructor(status, msg) { super(msg); this.status = status; }
}

/**
 * Cria e envia um comando. Idempotente por client_req_id:
 * o mesmo pedido repetido (duplo clique, reenvio do app) devolve o comando já existente.
 */
export async function criarComando({ acao, zona, origem, userId, clientReqId }) {
  if (!ALVO[acao]) throw new ErroComando(400, 'acao deve ser ARMAR, DESARMAR, ISOLAR ou REINTEGRAR');
  // Regra do professor: desarme remoto só por voz. O desarme normal é o botão/alavanca
  // físico na casa, ligado direto no FPGA (não passa pela nuvem).
  // Desarme por voz ainda é rascunho: só liga com DESARME_POR_VOZ=true no .env.
  if (acao === 'DESARMAR') {
    if (process.env.DESARME_POR_VOZ !== 'true') throw new ErroComando(403, 'desarme só pelo botão na casa');
    if (origem !== 'voz') throw new ErroComando(403, 'desarme pelo app só por voz; use o botão na casa');
  }
  const deZona = DE_ZONA.has(acao);
  if (deZona && !(Number.isInteger(zona) && zona >= 1 && zona <= 4)) throw new ErroComando(400, 'zona deve ser 1..4');
  if (!deZona) zona = null;
  if (!['painel', 'voz', 'agente'].includes(origem)) throw new ErroComando(400, 'origem inválida');
  if (!publicar) throw new ErroComando(503, 'ponte ainda não conectou ao broker');

  if (clientReqId) {
    const { data: existente } = await db.from('comandos').select('*').eq('client_req_id', clientReqId).maybeSingle();
    if (existente) return existente;
  }

  // Pré-checagens (o FPGA confere de novo e tem a palavra final).
  const { data: estados } = await db.from('estado_atual').select('zona, estado, isolada');
  const central = estados?.find((e) => e.zona === 0);
  if (!deZona && central?.estado === ALVO[acao]) {
    throw new ErroComando(409, `central já está ${ALVO[acao]}`);
  }
  if (deZona) {
    const z = estados?.find((e) => e.zona === zona);
    if (acao === 'ISOLAR' && z?.isolada) throw new ErroComando(409, `zona ${zona} já está isolada`);
    if (acao === 'REINTEGRAR' && !z?.isolada) throw new ErroComando(409, `zona ${zona} não está isolada`);
    if (acao === 'REINTEGRAR' && central?.estado !== 'DESARMADA') {
      throw new ErroComando(409, 'reintegrar zona exige a central desarmada');
    }
  }

  const agora = new Date();
  const cmd = {
    cmd_id: randomUUID(),
    client_req_id: clientReqId ?? null,
    acao,
    alvo: ALVO[acao],
    zona,
    origem,
    solicitado_por: userId,
    emitido_em: agora.toISOString(),
    expira_em: new Date(agora.getTime() + config.comandoValidadeS * 1000).toISOString(),
    status: 'PENDENTE',
  };

  const { error } = await db.from('comandos').insert(cmd);
  if (error) {
    // corrida de dois pedidos com o mesmo client_req_id
    if (error.code === '23505' && clientReqId) {
      const { data } = await db.from('comandos').select('*').eq('client_req_id', clientReqId).single();
      return data;
    }
    throw new ErroComando(500, `insert comandos: ${error.message}`);
  }

  const mensagem = {
    cmd_id: cmd.cmd_id,
    acao: cmd.acao,
    alvo: cmd.alvo,
    ...(zona ? { zona } : {}),
    emitido_em: cmd.emitido_em,
    expira_em: cmd.expira_em,
    origem: cmd.origem,
  };
  try {
    await publicar(topicos.comando, mensagem); // QoS 1, retain false
    console.log(`[comando] ${cmd.cmd_id} ${acao}${zona ? ' z' + zona : ''} enviado (expira ${cmd.expira_em})`);
  } catch (e) {
    await db.from('comandos').update({ status: 'ERRO_ENVIO', motivo: String(e.message) }).eq('cmd_id', cmd.cmd_id);
    throw new ErroComando(502, `falha ao publicar no broker: ${e.message}`);
  }
  return cmd;
}

export async function tratarResposta(msg) {
  const { erros } = validarResposta(msg);
  if (erros.length) {
    console.warn('[resposta] descartada:', erros.join('; '));
    return;
  }
  // Só atualiza se ainda estiver pendente: resposta repetida não muda o resultado.
  const { data, error } = await db.from('comandos')
    .update({
      status: msg.resultado,
      estado_central: msg.estado_central ?? null,
      motivo: msg.motivo ?? null,
      respondido_em: new Date().toISOString(),
    })
    .eq('cmd_id', msg.cmd_id)
    .eq('status', 'PENDENTE')
    .select('cmd_id');
  if (error) throw new Error(`update comandos: ${error.message}`);
  console.log(`[resposta] ${msg.cmd_id} ${msg.resultado}${data?.length ? '' : ' (já resolvido ou desconhecido)'}`);
}

// Varre comandos pendentes vencidos e marca SEM_CONFIRMACAO.
export function iniciarVarreduraExpirados() {
  setInterval(async () => {
    const limite = new Date(Date.now() - FOLGA_MS).toISOString();
    const { data, error } = await db.from('comandos')
      .update({ status: 'SEM_CONFIRMACAO', motivo: 'sem resposta do FPGA no prazo' })
      .eq('status', 'PENDENTE')
      .lt('expira_em', limite)
      .select('cmd_id');
    if (error) console.error('[comando] varredura:', error.message);
    else data?.forEach((c) => console.warn(`[comando] ${c.cmd_id} SEM_CONFIRMACAO`));
  }, 2000);
}
