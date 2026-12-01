import { idadeS, textoIdade, LIMITE_RECENTE_S } from '../lib/tempo.js';

export default function Idade({ iso, agora }) {
  const s = idadeS(iso, agora);
  const antigo = s > LIMITE_RECENTE_S;
  return (
    <span className={`idade ${antigo ? 'antigo' : ''}`} title={antigo ? 'Sem atualização recente' : 'Atualizado'}>
      {antigo ? '⚠ desatualizado · ' : ''}atualizado {textoIdade(s)}
    </span>
  );
}
