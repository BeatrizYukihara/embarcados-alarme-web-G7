import { idadeS, textoIdade } from '../lib/tempo.js';

// Faixa discreta quando está tudo bem; aviso grande quando a rede caiu.
export default function Conexao({ c, agora }) {
  const idade = idadeS(c?.ultimo_sinal, agora);
  const semSinal = !c || c.status !== 'online' || idade > 90;
  if (semSinal) {
    return (
      <div className="aviso perigo">
        <strong>Sem contato com a central</strong>
        <span>Último sinal {textoIdade(idade)}. Os dados abaixo podem estar desatualizados. O alarme local continua funcionando.</span>
      </div>
    );
  }
  return (
    <div className="faixa-conexao">
      <span className="ponto ok" /> Central online · sinal {textoIdade(idade)}
      {c.rssi != null && <span className="fraco"> · Wi-Fi {c.rssi} dBm</span>}
      {c.fila ? <span className="fraco"> · {c.fila} evento(s) na fila</span> : null}
    </div>
  );
}
