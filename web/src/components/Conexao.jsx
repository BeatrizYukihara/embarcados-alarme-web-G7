import Idade from './Idade.jsx';
import { idadeS } from '../lib/tempo.js';

export default function Conexao({ c, agora }) {
  if (!c) return <div className="cartao conexao offline">Conexão: sem dados</div>;
  // Mesmo "online" no banco, se o último sinal é velho tratamos como indisponível.
  const semSinal = c.status !== 'online' || idadeS(c.ultimo_sinal, agora) > 90;
  return (
    <div className={`cartao conexao ${semSinal ? 'offline' : 'online'}`}>
      <div className="linha">
        <strong>{semSinal ? '● Rede indisponível' : '● Central conectada'}</strong>
        {c.rssi != null && !semSinal && <span>{c.rssi} dBm</span>}
      </div>
      <small>Último sinal: <Idade iso={c.ultimo_sinal} agora={agora} />{c.fila ? ` · fila local: ${c.fila}` : ''}</small>
      {semSinal && <small>O alarme local continua funcionando no FPGA.</small>}
    </div>
  );
}
