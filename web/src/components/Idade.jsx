import { idadeS, textoIdade, LIMITE_RECENTE_S } from '../lib/tempo.js';

// Mostra "há X s" e marca visualmente quando o dado está antigo.
export default function Idade({ iso, agora }) {
  const s = idadeS(iso, agora);
  const antigo = s > LIMITE_RECENTE_S;
  return <span className={`idade ${antigo ? 'antigo' : 'recente'}`}>{antigo ? '⚠ dado antigo · ' : ''}{textoIdade(s)}</span>;
}
