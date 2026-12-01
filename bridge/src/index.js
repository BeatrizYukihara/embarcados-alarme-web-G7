import { config } from './config.js';
import { conectarMqtt } from './mqtt.js';
import { iniciarVigiaHeartbeat } from './eventos.js';
import { iniciarVarreduraExpirados } from './comandos.js';
import { criarApi } from './api.js';
import { canaisConfigurados } from './alertas.js';

conectarMqtt();
iniciarVigiaHeartbeat();
iniciarVarreduraExpirados();

criarApi().listen(config.port, () => {
  console.log(`[api] ouvindo em http://localhost:${config.port}`);
  console.log(`[alerta] canais ativos: ${canaisConfigurados().join(', ') || 'nenhum'}`);
});
