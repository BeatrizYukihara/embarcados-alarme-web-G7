import { useState } from 'react';
import { pedirComando } from '../lib/api.js';
import { dataHora } from '../lib/tempo.js';

export const ROTULO = {
  PENDENTE: 'Aguardando confirmação do FPGA…',
  CONFIRMADO: 'Confirmado pelo FPGA',
  RECUSADO: 'Recusado pelo FPGA',
  EXPIRADO: 'Expirado (chegou fora da validade)',
  SEM_CONFIRMACAO: 'Sem confirmação no prazo',
  ERRO_ENVIO: 'Falha ao enviar ao broker',
};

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
    <div className="cartao comando">
      {!armada && <button className="primario grande" disabled={pendente || enviando} onClick={() => enviar('ARMAR')}>Armar</button>}
      {armada && !pedindoSenha && (
        <button className="perigo grande" disabled={pendente || enviando} onClick={() => setPedindoSenha(true)}>Desarmar</button>
      )}
      {pedindoSenha && (
        <form className="senha" onSubmit={(e) => { e.preventDefault(); enviar('DESARMAR', senha); }}>
          <label>Confirme sua senha para desarmar</label>
          <input type="password" value={senha} onChange={(e) => setSenha(e.target.value)} autoFocus required />
          <div className="linha">
            <button type="button" onClick={() => { setPedindoSenha(false); setSenha(''); }}>Cancelar</button>
            <button className="perigo" disabled={enviando}>Desarmar</button>
          </div>
        </form>
      )}
      {erro && <p className="erro">{erro}</p>}
      {ultimo && (
        <p className={`status-cmd ${ultimo.status.toLowerCase()}`}>
          {ultimo.acao}: {ROTULO[ultimo.status]}
          <small>{dataHora(ultimo.emitido_em)}{ultimo.motivo ? ` · ${ultimo.motivo}` : ''}</small>
        </p>
      )}
    </div>
  );
}
