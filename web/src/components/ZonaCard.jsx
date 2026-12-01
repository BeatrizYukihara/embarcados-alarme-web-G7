import Idade from './Idade.jsx';
import { idadeS, LIMITE_RECENTE_S } from '../lib/tempo.js';

const NOMES = { 1: 'Zona 1', 2: 'Zona 2', 3: 'Zona 3', 4: 'Zona 4' };

function classe(z) {
  if (z.al && !z.deg) return 'alarme';
  if (z.al && z.deg) return 'alarme-deg';
  if (z.isolada) return 'isolada';
  if (z.deg) return 'degradada';
  return 'normal';
}

export default function ZonaCard({ z, agora }) {
  const antigo = idadeS(z.atualizado_em, agora) > LIMITE_RECENTE_S;
  return (
    <div className={`cartao zona ${classe(z)} ${antigo ? 'velho' : ''}`}>
      <div className="linha">
        <strong>{NOMES[z.zona]}</strong>
        <span className="estado">{z.estado}</span>
      </div>
      <div className="etiquetas">
        {z.al && <span className="tag vermelho">AL{z.deg ? ' DEG' : ''}</span>}
        {z.deg && !z.al && <span className="tag laranja">DEGRADADA</span>}
        {z.isolada && <span className="tag cinza">ISOLADA</span>}
        {z.manutencao && <span className="tag amarelo">MANUTENÇÃO</span>}
        {z.teste && <span className="tag azul">TESTE</span>}
      </div>
      <Idade iso={z.atualizado_em} agora={agora} />
    </div>
  );
}
