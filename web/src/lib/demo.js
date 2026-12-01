// MODO DEMO: simula banco, ponte e central dentro do navegador.
// Serve para testar usabilidade sem Supabase, HiveMQ nem maquete. `npm run demo`
// A senha de desarme/isolamento no demo é: demo

export const DEMO = import.meta.env.VITE_DEMO === 'true';

const agora = () => new Date().toISOString();
const ouvintes = new Set();
let seq = 0, inc = 0;
let semRede = false, recusar = false, mudo = false;

const zona = (z) => ({ zona: z, estado: 'MONITORA', al: false, deg: false, isolada: false, manutencao: false, teste: false, atualizado_em: agora() });
const db = {
  estado_atual: [{ zona: 0, estado: 'DESARMADA', atraso_s: 15, display: 'd', sirene: false, ts_dispositivo: agora(), atualizado_em: agora() }, zona(1), zona(2), zona(3), zona(4)],
  conexao: [{ dispositivo: 'central1', status: 'online', rssi: -58, fila: 0, ultimo_sinal: agora() }],
  comandos: [],
  eventos: [],
};
const incidentes = new Map();
let timerAtraso = null;

function avisar(tabela) { ouvintes.forEach((f) => f(tabela)); }
export function ouvir(f) { ouvintes.add(f); return () => ouvintes.delete(f); }
export function ler(tabela) { return db[tabela] ?? []; }

const C = () => db.estado_atual[0];
const Z = (n) => db.estado_atual[n];

function tocar(n, mud) {
  if (semRede) return;
  Object.assign(db.estado_atual[n], mud, { atualizado_em: agora() });
  db.estado_atual = [...db.estado_atual];
  avisar('estado_atual');
}

function evento(z, tipo, extra = {}) {
  seq += 1;
  const zz = z ? Z(z) : null;
  const e = {
    event_id: `demo-${String(seq).padStart(6, '0')}`, incident_id: extra.incident_id ?? zz?.inc ?? null, seq,
    zona: z, tipo, estado: zz?.estado ?? C().estado, degradado: !!extra.degradado, motivo: extra.motivo ?? '',
    teste: !!zz?.teste, ts_evento: agora(), ts_recebido: agora(),
  };
  if (e.incident_id) {
    const i = incidentes.get(e.incident_id) ?? { zona: z, degradado: false, confirmado: false, disparo: false, teste: e.teste, t: Date.now() };
    if (tipo === 'AL_NORMAL') i.confirmado = true;
    if (tipo === 'AL_DEG') i.degradado = true;
    if (tipo === 'DISPARO') i.disparo = true;
    incidentes.set(e.incident_id, i);
  }
  if (semRede) return;
  db.eventos = [e, ...db.eventos].slice(0, 200);
  avisar('eventos');
}

function armadaOuAtraso() { return ['ARMADA', 'ATRASO'].includes(C().estado); }

function iniciarAtraso() {
  if (C().estado !== 'ARMADA') return;
  tocar(0, { estado: 'ATRASO' });
  clearTimeout(timerAtraso);
  timerAtraso = setTimeout(() => {
    if (C().estado !== 'ATRASO') return;
    const zonas = db.estado_atual.filter((z) => z.zona && z.al).map((z) => z.zona);
    tocar(0, { estado: 'DISPARO', sirene: true });
    evento(0, 'DISPARO', { incident_id: db.estado_atual.find((z) => z.zona && z.al)?.inc, motivo: `atraso de ${C().atraso_s}s esgotado · zonas ${zonas.join(', ')}` });
  }, C().atraso_s * 1000);
}

// ---------- ações do painel de simulação ----------
export const sim = {
  evidencia(n) {
    const z = Z(n); if (z.isolada) return;
    inc += 1; z.inc = `demo-inc-${inc}`;
    tocar(n, { al: true, estado: 'CONFIRMA' });
    evento(n, 'EVIDENCIA', { motivo: 'primeiro sensor (RU=01)' });
    if (armadaOuAtraso()) iniciarAtraso();
  },
  confirmar(n) {
    if (!Z(n).al) return;
    tocar(n, { estado: 'AL_NORMAL' });
    evento(n, 'AL_NORMAL', { motivo: 'RU=11 dentro de Tcorr' });
  },
  degradar(n) {
    if (!Z(n).al) return;
    tocar(n, { estado: 'AL_DEG', deg: true });
    evento(n, 'AL_DEG', { degradado: true, motivo: 'Tcorr expirou sem 2º sensor' });
  },
  falha(n) { tocar(n, { deg: true, manutencao: true }); evento(n, 'FALHA', { degradado: true, motivo: 'F=1' }); },
  reparar(n) { tocar(n, { deg: Z(n).isolada, manutencao: false }); evento(n, 'FALHA_FIM', { motivo: 'reconhecido + teste válido' }); },
  teste(n) { const t = !Z(n).teste; tocar(n, { teste: t }); evento(n, t ? 'TESTE_INICIO' : 'TESTE_FIM', { motivo: 'modo TESTE' }); },
  alternarRede() {
    semRede = !semRede;
    db.conexao = [{ ...db.conexao[0], status: semRede ? 'offline' : 'online', ultimo_sinal: semRede ? db.conexao[0].ultimo_sinal : agora() }];
    avisar('conexao');
    return semRede;
  },
  alternarRecusa() { recusar = !recusar; return recusar; },
  alternarMudo() { mudo = !mudo; return mudo; },
  estado: () => ({ semRede, recusar, mudo }),
};

// heartbeat: mantém "atualizado há X s" vivo
setInterval(() => {
  if (semRede) return;
  db.conexao = [{ ...db.conexao[0], ultimo_sinal: agora(), rssi: -55 - Math.round(Math.random() * 8) }];
  db.estado_atual = db.estado_atual.map((l) => ({ ...l, atualizado_em: agora() }));
  avisar('conexao'); avisar('estado_atual');
}, 10_000);

// ---------- "ponte" ----------
const ALVO = { ARMAR: 'ARMADA', DESARMAR: 'DESARMADA', ISOLAR: 'ISOLADA', REINTEGRAR: 'MONITORA' };
const SENHA = new Set(['DESARMAR', 'ISOLAR']);

export async function pedirComandoDemo({ acao, zona: n, origem = 'painel', senha }) {
  await new Promise((r) => setTimeout(r, 250));
  if (SENHA.has(acao) && senha !== 'demo') throw new Error('senha incorreta (no demo a senha é "demo")');
  if (acao === 'REINTEGRAR' && C().estado !== 'DESARMADA') throw new Error('reintegrar zona exige a central desarmada');
  const cmd = {
    cmd_id: crypto.randomUUID(), acao, alvo: ALVO[acao], zona: n ?? null, origem,
    emitido_em: agora(), expira_em: new Date(Date.now() + 15000).toISOString(), status: 'PENDENTE',
  };
  db.comandos = [cmd, ...db.comandos];
  avisar('comandos');

  const resolver = (status, motivo) => {
    db.comandos = db.comandos.map((c) => (c.cmd_id === cmd.cmd_id ? { ...c, status, motivo, respondido_em: agora() } : c));
    avisar('comandos');
  };
  if (semRede || mudo) { setTimeout(() => resolver('SEM_CONFIRMACAO', 'sem resposta do FPGA no prazo'), 20000); return cmd; }

  setTimeout(() => {
    if (recusar) { recusar = false; return resolver('RECUSADO', 'FPGA recusou'); }
    if (acao === 'ARMAR') {
      tocar(0, { estado: 'ARMADA', display: 'A' });
      db.estado_atual.forEach((z) => z.zona && !z.isolada && tocar(z.zona, { estado: 'VIGIA' }));
      evento(0, 'ARMADA', { motivo: 'comando do painel' });
      if (db.estado_atual.some((z) => z.zona && z.al)) iniciarAtraso();
    } else if (acao === 'DESARMAR') {
      clearTimeout(timerAtraso);
      tocar(0, { estado: 'DESARMADA', display: 'd', sirene: false });
      db.estado_atual.forEach((z) => { if (z.zona) { z.inc = null; tocar(z.zona, { al: false, deg: z.isolada || z.manutencao, estado: z.isolada ? 'ISOLADA' : 'MONITORA' }); } });
      evento(0, 'DESARMADA', { motivo: 'comando do painel' });
    } else {
      const iso = acao === 'ISOLAR';
      Z(n).inc = null;
      tocar(n, { isolada: iso, al: false, deg: iso || Z(n).manutencao, estado: iso ? 'ISOLADA' : 'MONITORA' });
      evento(n, iso ? 'ISOLADA' : 'REINTEGRADA', { degradado: iso, motivo: `EN=${iso ? 0 : 1}` });
    }
    resolver('CONFIRMADO', 'CMD_ACK recebido');
  }, 900);
  return cmd;
}

export function estatisticasDemo({ incluirTeste }) {
  return [1, 2, 3, 4].map((z) => {
    const lista = [...incidentes.values()].filter((i) => i.zona === z && (incluirTeste || !i.teste));
    const deg = lista.filter((i) => i.degradado).length;
    return {
      zona: z, incidentes: lista.length, confirmados: lista.filter((i) => i.confirmado).length, degradados: deg,
      proporcao_degradados: lista.length ? deg / lista.length : 0, disparos_sirene: lista.filter((i) => i.disparo).length,
      falhas: db.eventos.filter((e) => e.zona === z && e.tipo === 'FALHA').length, tempo_falha_s: 0,
      isolamentos: db.eventos.filter((e) => e.zona === z && e.tipo === 'ISOLADA').length,
    };
  });
}

// Agente de mentira (sem LLM): só para testar o fluxo de proposta/confirmação.
export function agenteDemo(msg) {
  const t = msg.toLowerCase();
  if (/desarm/.test(t)) return { resposta: 'Posso desarmar a central. Confirme abaixo com sua senha.', proposta: { acao: 'DESARMAR', exige_senha: true }, ferramentas: ['propor_comando'] };
  if (/arm/.test(t)) return { resposta: 'Posso armar a central. Confirme abaixo.', proposta: { acao: 'ARMAR', exige_senha: false }, ferramentas: ['propor_comando'] };
  const est = estatisticasDemo({ incluirTeste: false });
  const pior = [...est].sort((a, b) => b.degradados - a.degradados)[0];
  if (!pior.degradados) return { resposta: 'Nesta sessão nenhuma zona entrou em modo degradado.', proposta: null, ferramentas: ['calcular_estatisticas'] };
  return {
    resposta: `Nesta sessão, a zona ${pior.zona} foi a que mais entrou em modo degradado: ${pior.degradados} de ${pior.incidentes} incidentes. Verifique o cabo e o alinhamento do segundo sensor da zona.`,
    proposta: null, ferramentas: ['calcular_estatisticas'],
  };
}
