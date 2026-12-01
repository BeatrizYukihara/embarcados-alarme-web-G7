import { useState } from 'react';
import { pedirComando } from '../lib/api.js';
import { dataHora } from '../lib/tempo.js';

export const ROTULO = {
  PENDENTE: 'aguardando a central confirmar…',
  CONFIRMADO: 'confirmado pela central',
  RECUSADO: 'recusado pela central',
  EXPIRADO: 'chegou atrasado e foi descartado',
  SEM_CONFIRMACAO: 'a central não respondeu a tempo',
  ERRO_ENVIO: 'não foi possível enviar',
};

const VERBO = { ARMAR: 'Armar', DESARMAR: 'Desarmar', ISOLAR: 'Isolar', REINTEGRAR: 'Reintegrar' };
export const textoComando = (c) => `${VERBO[c.acao] ?? c.acao}${c.zona ? ` zona ${c.zona}` : ''}: ${ROTULO[c.status]}`;

export default function Comando({ central, ultimo }) {
  const [pedindoSenha, setPedindoSenha] = useState(false);
  const [senha, setSenha] = useState('');
  const [erro, setErro] = useState(null);
  const [enviando, setEnviando] = useState(false);

  const pendente = ultimo?.status === 'PENDENTE';
  const armada = ['ARMADA', 'ATRASO', 'DISPARO', 'ARMANDO'].includes(central?.estado);

  async function enviar(acao, s) {
    setEnviando(true); setErro(null);
    try {
      await pedirComando({ acao, senha: s });
      setPedindoSenha(false); setSenha('');
    } catch (e) {
      setErro(e.message);
    } finally {
      setEnviando(false);
    }
  }

  return (
    <div className="comando">
      {!armada && <button className="botao armar" disabled={pendente || enviando} onClick={() => enviar('ARMAR')}>Armar a casa</button>}
      {armada && !pedindoSenha && (
        <button className="botao desarmar" disabled={pendente || enviando} onClick={() => setPedindoSenha(true)}>Desarmar</button>
      )}
      {pedindoSenha && (
        <form className="senha" onSubmit={(e) => { e.preventDefault(); enviar('DESARMAR', senha); }}>
          <label>Digite sua senha para desarmar</label>
          <input type="password" value={senha} onChange={(e) => setSenha(e.target.value)} autoFocus required />
          <div className="linha">
            <button type="button" className="botao secundario" onClick={() => { setPedindoSenha(false); setSenha(''); }}>Cancelar</button>
            <button className="botao desarmar" disabled={enviando}>Confirmar</button>
          </div>
        </form>
      )}
      {erro && <p className="msg erro">{erro}</p>}
      {ultimo && (
        <p className={`msg cmd-${ultimo.status.toLowerCase()}`}>
          {pendente && <span className="girando" />}{textoComando(ultimo)}
          <small>{dataHora(ultimo.emitido_em)}{ultimo.motivo && ultimo.status !== 'CONFIRMADO' ? ` · ${ultimo.motivo}` : ''}</small>
        </p>
      )}
    </div>
  );
}
