import { useState } from 'react';
import Idade from './Idade.jsx';
import { ROTULO } from './Comando.jsx';
import { pedirComando } from '../lib/api.js';
import { idadeS, LIMITE_RECENTE_S } from '../lib/tempo.js';

function classe(z) {
  if (z.al && !z.deg) return 'alarme';
  if (z.al && z.deg) return 'alarme-deg';
  if (z.isolada) return 'isolada';
  if (z.deg) return 'degradada';
  return 'normal';
}

export default function ZonaCard({ z, agora, central, ultimo }) {
  const [pedindoSenha, setPedindoSenha] = useState(false);
  const [senha, setSenha] = useState('');
  const [erro, setErro] = useState(null);
  const [enviando, setEnviando] = useState(false);

  const antigo = idadeS(z.atualizado_em, agora) > LIMITE_RECENTE_S;
  const pendente = ultimo?.status === 'PENDENTE';
  // Tabela da MEF da zona: ISOLADA -> MONITORA só com a central desarmada.
  const podeReintegrar = central?.estado === 'DESARMADA';
  // Mostra o resultado do último comando da zona por 2 min.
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
    <div className={`cartao zona ${classe(z)} ${antigo ? 'velho' : ''}`}>
      <div className="linha">
        <strong>Zona {z.zona}</strong>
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

      {!pedindoSenha && !z.isolada && (
        <button className="pequeno" disabled={pendente || enviando} onClick={() => setPedindoSenha(true)}>Isolar</button>
      )}
      {!pedindoSenha && z.isolada && (
        <button className="pequeno" disabled={pendente || enviando || !podeReintegrar}
          title={podeReintegrar ? '' : 'Desarme a central para reintegrar'} onClick={() => enviar('REINTEGRAR')}>
          Reintegrar
        </button>
      )}
      {z.isolada && !podeReintegrar && <small>Desarme a central para reintegrar.</small>}

      {pedindoSenha && (
        <form className="senha" onSubmit={(e) => { e.preventDefault(); enviar('ISOLAR', senha); }}>
          <input type="password" placeholder="Senha para isolar" value={senha} onChange={(e) => setSenha(e.target.value)} autoFocus required />
          <div className="linha">
            <button type="button" className="pequeno" onClick={() => { setPedindoSenha(false); setSenha(''); }}>Cancelar</button>
            <button className="pequeno perigo" disabled={enviando}>Isolar</button>
          </div>
        </form>
      )}
      {erro && <small className="erro">{erro}</small>}
      {mostrarUltimo && (
        <small className={`status-cmd ${ultimo.status.toLowerCase()}`}>{ultimo.acao}: {ROTULO[ultimo.status]}</small>
      )}
    </div>
  );
}
