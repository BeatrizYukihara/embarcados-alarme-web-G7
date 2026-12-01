import 'dotenv/config';

function obrigatorio(nome) {
  const v = process.env[nome];
  if (!v) throw new Error(`Variável de ambiente ${nome} não definida (veja .env.example)`);
  return v;
}

export const config = {
  mqtt: {
    url: obrigatorio('MQTT_URL'),
    username: obrigatorio('MQTT_USERNAME'),
    password: obrigatorio('MQTT_PASSWORD'),
    prefix: process.env.MQTT_PREFIX || 'g7/central1',
  },
  dispositivo: process.env.DISPOSITIVO || 'central1',
  supabase: {
    url: obrigatorio('SUPABASE_URL'),
    serviceKey: obrigatorio('SUPABASE_SERVICE_ROLE_KEY'),
    anonKey: obrigatorio('SUPABASE_ANON_KEY'),
  },
  port: Number(process.env.PORT || 8080),
  corsOrigins: (process.env.CORS_ORIGINS || 'http://localhost:5173').split(',').map((s) => s.trim()),
  comandoValidadeS: Number(process.env.COMANDO_VALIDADE_S || 15),
  heartbeatTimeoutS: Number(process.env.HEARTBEAT_TIMEOUT_S || 90),
};

export const topicos = {
  evento: `${config.mqtt.prefix}/evento`,
  estado: `${config.mqtt.prefix}/estado`,
  conexao: `${config.mqtt.prefix}/conexao`,
  comando: `${config.mqtt.prefix}/comando`,
  resposta: `${config.mqtt.prefix}/resposta`,
};
