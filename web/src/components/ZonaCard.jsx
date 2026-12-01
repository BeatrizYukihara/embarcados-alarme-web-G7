import { useState } from 'react';
import Idade from './Idade.jsx';
import { textoComando } from './Comando.jsx';
import { pedirComando } from '../lib/api.js';
import { idadeS, LIMITE_RECENTE_S } from '../lib/tempo.js';
import { interpretarZona, SENSORES } from '../lib/interpretar.js';

export default function ZonaCard({ z, agora, central, ultimo }) {
  const [aberta, setAberta] = useState(false);
  const [pedindoSenha, setPedindoSenha] = useState(false);
  const [senha, setSenha] = useState('');
  const [erro, setErro] = useState(null);
  const [enviando, setEnviando] = useState(false);

  const info = interpretarZona(z, central);
  const antigo = idadeS(z.atualizado_em, agora) > LIMITE_RECENTE_S;
  const pendente = ultimo?.status === 'PENDENTE';
  const podeReintegrar = central?.estado === 'DESARMADA';
  const mostrarUltimo = ultimo && idadeS(ultimo.emitido_em, agora) < 120;

  async function enviar(acao, s) {
    setEnviando(true); setErro(null);
    try {
      await pedirComando({ acao, zona: z.zona, senha: s });
      setPedindoSenha(false); setSenha('');
    } catch (e) {
      setErro(e.message);
    } finally {
      setEnviando(false);
    }
  }

  return (
    <li className={`zona tom-${info.tom} ${antigo ? 'velho' : ''}`}>
      <button className="zona-cab" onClick={() => setAberta(!aberta)} aria-expanded={aberta}>
        <span className="zona-icone" aria-hidden>{info.icone}</span>
        <span className="zona-texto">
          <span className="zona-nome">Zona {z.zona} <span className="fraco">· {SENSORES[z.zona]}</span></span>
          <strong className="zona-titulo">{info.titulo}</strong>
          <span className="zona-detalhe">{info.detalhe}</span>
        </span>
        <span className="seta" aria-hidden>{aberta ? '▴' : '▾'}</span>
      </button>

      {mostrarUltimo && <p className={`msg cmd-${ultimo.status.toLowerCase()}`}>{textoComando(ultimo)}</p>}

      {aberta && (
        <div className="zona-corpo">
          <dl className="tecnico">
            <dt>Estado da MEF</dt><dd>{z.estado}</dd>
            <dt>AL / DEG</dt><dd>{z.al ? 1 : 0} / {z.deg ? 1 : 0}</dd>
            <dt>Teste</dt><dd>{z.teste ? 'sim' : 'não'}</dd>
          </dl>
          <Idade iso={z.atualizado_em} agora={agora} />

          {!pedindoSenha && !z.isolada && (
            <button className="botao secundario" disabled={pendente || enviando} onClick={() => setPedindoSenha(true)}>Isolar esta zona</button>
          )}
          {!pedindoSenha && z.isolada && (
            <>
              <button className="botao secundario" disabled={pendente || enviando || !podeReintegrar} onClick={() => enviar('REINTEGRAR')}>
                Reintegrar esta zona
              </button>
              {!podeReintegrar && <small className="fraco">Para reintegrar, desarme a central primeiro.</small>}
            </>
          )}
          {pedindoSenha && (
            <form className="senha" onSubmit={(e) => { e.preventDefault(); enviar('ISOLAR', senha); }}>
              <label>Isolar tira a zona da proteção. Digite sua senha:</label>
              <input type="password" value={senha} onChange={(e) => setSenha(e.target.value)} autoFocus required />
              <div className="linha">
                <button type="button" className="botao secundario" onClick={() => { setPedindoSenha(false); setSenha(''); }}>Cancelar</button>
                <button className="botao desarmar" disabled={enviando}>Isolar</button>
              </div>
            </form>
          )}
          {erro && <p className="msg erro">{erro}</p>}
        </div>
      )}
    </li>
  );
}
