import { useState } from 'react';
import { pedirComando } from '../lib/api.js';
import { dataHora } from '../lib/tempo.js';
import IconeMicrofone from './IconeMicrofone.jsx';

// Desarme por voz é rascunho: só aparece com VITE_DESARME_VOZ=true.
const VOZ = import.meta.env.VITE_DESARME_VOZ === 'true';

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

export default function Comando({ central, ultimo, irPara }) {
  const [erro, setErro] = useState(null);
  const [enviando, setEnviando] = useState(false);

  const pendente = ultimo?.status === 'PENDENTE';
  const armada = ['ARMADA', 'ATRASO', 'DISPARO', 'ARMANDO'].includes(central?.estado);

  async function enviar(acao) {
    setEnviando(true); setErro(null);
    try {
      await pedirComando({ acao });
    } catch (e) {
      setErro(e.message);
    } finally {
      setEnviando(false);
    }
  }

  return (
    <div className="comando">
      {!armada && <button className="botao armar" disabled={pendente || enviando} onClick={() => enviar('ARMAR')}>Armar a casa</button>}
      {armada && (
        <div className="como-desarmar">
          <strong>Para desarmar</strong>
          <span>Use o botão na casa.{VOZ ? ' Também dá para pedir por voz no Assistente (com senha).' : ''}</span>
          {VOZ && irPara && <button className="botao secundario" onClick={() => irPara('assistente')}><IconeMicrofone tamanho={18} /> Desarmar por voz</button>}
        </div>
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
