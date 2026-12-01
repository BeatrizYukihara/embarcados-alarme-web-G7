import mqtt from 'mqtt';
import { config, topicos } from './config.js';
import { tratarEvento, tratarEstado, tratarConexao } from './eventos.js';
import { tratarResposta, usarPublicador } from './comandos.js';

const tratadores = {
  [topicos.evento]: tratarEvento,
  [topicos.estado]: tratarEstado,
  [topicos.conexao]: tratarConexao,
  [topicos.resposta]: tratarResposta,
};

export function conectarMqtt() {
  const cliente = mqtt.connect(config.mqtt.url, {
    username: config.mqtt.username,
    password: config.mqtt.password,
    clientId: `g7-bridge-${config.dispositivo}`, // fixo: com clean=false o broker guarda a sessão
    clean: false,
    reconnectPeriod: 3000,
    // mqtts:// valida o certificado do servidor por padrão (rejectUnauthorized = true)
  });

  cliente.on('connect', () => {
    console.log('[mqtt] conectado a', config.mqtt.url);
    cliente.subscribe(Object.keys(tratadores), { qos: 1 }, (err) => {
      if (err) console.error('[mqtt] erro ao assinar:', err.message);
    });
  });
  cliente.on('reconnect', () => console.log('[mqtt] reconectando...'));
  cliente.on('error', (e) => console.error('[mqtt] erro:', e.message));

  cliente.on('message', async (topico, buf) => {
    const tratar = tratadores[topico];
    if (!tratar) return;
    let msg;
    try {
      msg = JSON.parse(buf.toString('utf8'));
    } catch {
      console.warn(`[mqtt] JSON inválido em ${topico}:`, buf.toString('utf8').slice(0, 200));
      return;
    }
    try {
      await tratar(msg);
    } catch (e) {
      console.error(`[mqtt] erro tratando ${topico}:`, e.message);
    }
  });

  usarPublicador((topico, obj) => new Promise((resolve, reject) => {
    if (!cliente.connected) return reject(new Error('broker desconectado'));
    cliente.publish(topico, JSON.stringify(obj), { qos: 1, retain: false }, (err) => (err ? reject(err) : resolve()));
  }));

  return cliente;
}
