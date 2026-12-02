// Simulador da ESP32 para testar ponte + banco + painel sem a maquete.
// Usa as credenciais do DISPOSITIVO (SIM_MQTT_USERNAME/PASSWORD), como a ESP real.
//
// Comandos no terminal:
//   ev <z>      primeira evidência na zona z (abre incidente)
//   conf <z>    segundo sensor confirma (AL_NORMAL, mesmo incidente)
//   deg <z>     Tcorr expirou (AL_DEG, mesmo incidente)
//   disparo     central dispara com as zonas em alarme
//   falha <z>   F=1 na zona       | ok <z>    falha reconhecida
//   iso <z>     isola zona        | reint <z> reintegra
//   teste <z>   liga/desliga modo TESTE na zona
//   botao       desarme pelo botão físico da casa
//   recusar     próximo comando será recusado pelo "FPGA"
//   mudo        para de responder comandos (testa SEM_CONFIRMACAO)
//   dup         reenvia o último evento (testa deduplicação)
//   sair
import 'dotenv/config';
import mqtt from 'mqtt';
import readline from 'node:readline';

const P = process.env.MQTT_PREFIX || 'g7/central1';
const T = { evento: `${P}/evento`, estado: `${P}/estado`, conexao: `${P}/conexao`, comando: `${P}/comando`, resposta: `${P}/resposta` };

const s = {
  seq: 0, incidente: 0,
  central: { estado: 'DESARMADA', atraso_s: 10, display: 'd', sirene: false },
  zonas: [1, 2, 3, 4].map((zona) => ({ zona, estado: 'ISOLADA', al: false, deg: false, isolada: false, manutencao: false, teste: false, inc: null })),
  respostas: new Map(), // cmd_id -> resposta (idempotência)
  recusarProximo: false, mudo: false, ultimo: null,
};
s.zonas.forEach((z) => { z.estado = 'MONITORA'; });

const c = mqtt.connect(process.env.MQTT_URL, {
  username: process.env.SIM_MQTT_USERNAME,
  password: process.env.SIM_MQTT_PASSWORD,
  clientId: `g7-sim-esp32-${Math.random().toString(16).slice(2, 8)}`,
  will: { topic: T.conexao, payload: JSON.stringify({ status: 'offline' }), qos: 1, retain: true },
});

const pub = (t, o, retain = false) => c.publish(t, JSON.stringify(o), { qos: 1, retain });
const agora = () => new Date().toISOString();
const Z = (n) => s.zonas[Number(n) - 1];

function estado() {
  pub(T.estado, { ts: agora(), seq: s.seq, central: s.central, zonas: s.zonas.map(({ inc, ...z }) => z) }, true);
}

function evento(zona, tipo, extra = {}) {
  s.seq += 1;
  const z = zona ? Z(zona) : null;
  const ev = {
    event_id: `sim-${String(s.seq).padStart(6, '0')}`,
    incident_id: z?.inc ?? null, seq: s.seq, ts: agora(), uptime_ms: Math.round(process.uptime() * 1000),
    zona, tipo, estado: z?.estado ?? s.central.estado, degradado: !!z?.deg, motivo: '', teste: !!z?.teste, ...extra,
  };
  s.ultimo = ev;
  pub(T.evento, ev);
  estado();
  console.log('>> evento', ev.event_id, tipo, zona ? `z${zona}` : 'central');
}

c.on('connect', () => {
  console.log('[sim] conectado. Digite comandos (ev 1, conf 1, disparo, ...)');
  pub(T.conexao, { status: 'online', ts: agora(), rssi: -60, fila: 0 }, true);
  c.subscribe(T.comando, { qos: 1 });
  estado();
});
setInterval(() => { if (c.connected) { pub(T.conexao, { status: 'online', ts: agora(), rssi: -55 - Math.round(Math.random() * 10), fila: 0 }, true); estado(); } }, 30_000);

c.on('message', (_t, buf) => {
  const cmd = JSON.parse(buf.toString());
  console.log('<< comando', cmd.cmd_id, cmd.acao, cmd.zona ? `z${cmd.zona}` : '');
  if (s.mudo) return console.log('   (mudo: sem resposta)');
  if (s.respostas.has(cmd.cmd_id)) { // mesmo cmd_id: devolve o resultado conhecido
    console.log('   cmd_id repetido: reenviando resposta conhecida');
    return pub(T.resposta, s.respostas.get(cmd.cmd_id));
  }
  let r;
  if (new Date(cmd.expira_em) < new Date()) {
    r = { cmd_id: cmd.cmd_id, resultado: 'EXPIRADO', estado_central: s.central.estado, motivo: 'validade vencida', ts: agora() };
  } else if (s.recusarProximo) {
    s.recusarProximo = false;
    r = { cmd_id: cmd.cmd_id, resultado: 'RECUSADO', estado_central: s.central.estado, motivo: 'FPGA recusou (zona em alarme)', ts: agora() };
  } else if (cmd.acao === 'ISOLAR' || cmd.acao === 'REINTEGRAR') {
    const z = Z(cmd.zona);
    if (!z) {
      r = { cmd_id: cmd.cmd_id, resultado: 'RECUSADO', estado_central: s.central.estado, motivo: 'zona inválida', ts: agora() };
    } else if (cmd.acao === 'REINTEGRAR' && s.central.estado !== 'DESARMADA') {
      // ISOLADA -> MONITORA só com EN=1 e central desarmada
      r = { cmd_id: cmd.cmd_id, resultado: 'RECUSADO', estado_central: s.central.estado, motivo: 'central armada', ts: agora() };
    } else {
      const iso = cmd.acao === 'ISOLAR';
      z.isolada = iso; z.deg = iso; z.al = false; z.inc = null; z.estado = iso ? 'ISOLADA' : 'MONITORA';
      evento(z.zona, iso ? 'ISOLADA' : 'REINTEGRADA', { degradado: iso, motivo: `comando ${cmd.cmd_id} (EN=${iso ? 0 : 1})` });
      r = { cmd_id: cmd.cmd_id, resultado: 'CONFIRMADO', estado_central: s.central.estado, motivo: 'CMD_ACK recebido', ts: agora() };
    }
  } else {
    const arm = cmd.acao === 'ARMAR';
    s.central.estado = arm ? 'ARMADA' : 'DESARMADA';
    s.central.display = arm ? 'A' : 'd';
    s.central.sirene = false;
    if (!arm) s.zonas.forEach((z) => { z.al = false; z.deg = z.isolada; z.inc = null; z.estado = z.isolada ? 'ISOLADA' : 'MONITORA'; });
    else s.zonas.forEach((z) => { if (!z.isolada) z.estado = 'VIGIA'; });
    evento(0, arm ? 'ARMADA' : 'DESARMADA', { motivo: `comando ${cmd.cmd_id}` });
    r = { cmd_id: cmd.cmd_id, resultado: 'CONFIRMADO', estado_central: s.central.estado, motivo: 'CMD_ACK recebido', ts: agora() };
  }
  s.respostas.set(cmd.cmd_id, r);
  setTimeout(() => pub(T.resposta, r), 400); // simula o tempo do handshake GPIO
  console.log('>> resposta', r.resultado);
});

const rl = readline.createInterface({ input: process.stdin });
rl.on('line', (linha) => {
  const [cmd, arg] = linha.trim().split(/\s+/);
  const z = arg ? Z(arg) : null;
  if (arg && !z) return console.log('zona deve ser 1..4');
  switch (cmd) {
    case 'ev':
      s.incidente += 1; z.inc = `sim-inc-${String(s.incidente).padStart(4, '0')}`;
      z.al = true; z.estado = 'CONFIRMA';
      evento(+arg, 'EVIDENCIA', { motivo: 'RU=01' }); break;
    case 'conf': z.estado = 'AL_NORMAL'; evento(+arg, 'AL_NORMAL', { motivo: 'RU=11 dentro de Tcorr' }); break;
    case 'deg': z.estado = 'AL_DEG'; z.deg = true; evento(+arg, 'AL_DEG', { degradado: true, motivo: 'Tcorr expirou sem RU=11' }); break;
    case 'disparo': {
      const zonas = s.zonas.filter((x) => x.al).map((x) => x.zona);
      s.central.estado = 'DISPARO'; s.central.sirene = true;
      const inc = s.zonas.find((x) => x.al)?.inc ?? null;
      evento(0, 'DISPARO', { zonas, incident_id: inc, degradado: s.zonas.some((x) => x.al && x.deg), motivo: `atraso de ${s.central.atraso_s}s esgotado` });
      break;
    }
    case 'falha': z.deg = true; z.manutencao = true; z.estado = 'AL_DEG'; evento(+arg, 'FALHA', { degradado: true, motivo: 'F=1' }); break;
    case 'ok': z.deg = false; z.manutencao = false; z.estado = 'MONITORA'; evento(+arg, 'FALHA_FIM', { motivo: 'reconhecido + teste válido' }); break;
    case 'iso': z.isolada = true; z.deg = true; z.estado = 'ISOLADA'; evento(+arg, 'ISOLADA', { degradado: true, motivo: 'EN=0' }); break;
    case 'reint': z.isolada = false; z.deg = false; z.estado = 'MONITORA'; evento(+arg, 'REINTEGRADA', { motivo: 'EN=1' }); break;
    case 'teste': z.teste = !z.teste; evento(+arg, z.teste ? 'TESTE_INICIO' : 'TESTE_FIM', { motivo: 'modo TESTE' }); break;
    case 'botao': // botão/alavanca física na casa: desarme local, sem nuvem
      s.central.estado = 'DESARMADA'; s.central.display = 'd'; s.central.sirene = false;
      s.zonas.forEach((x) => { x.al = false; x.deg = x.isolada; x.inc = null; x.estado = x.isolada ? 'ISOLADA' : 'MONITORA'; });
      evento(0, 'DESARMADA', { motivo: 'botão local na casa' }); break;
    case 'recusar': s.recusarProximo = true; console.log('próximo comando será recusado'); break;
    case 'mudo': s.mudo = !s.mudo; console.log('mudo =', s.mudo); break;
    case 'dup': if (s.ultimo) { pub(T.evento, s.ultimo); console.log('>> reenvio', s.ultimo.event_id); } break;
    case 'sair': c.end(false, () => process.exit(0)); break; // sem disconnect limpo seria LWT
    default: console.log('comandos: ev|conf|deg|falha|ok|iso|reint|teste <z>, disparo, recusar, mudo, dup, sair');
  }
});
