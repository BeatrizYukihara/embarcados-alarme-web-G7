import { useEffect, useRef, useState } from 'react';
import { api, pedirComando } from '../lib/api.js';
import IconeMicrofone from '../components/IconeMicrofone.jsx';

// Texto e voz chegam à MESMA função (perguntar) e ao mesmo endpoint autenticado.
const Reconhecimento = window.SpeechRecognition || window.webkitSpeechRecognition;

export default function Assistente() {
  const [msgs, setMsgs] = useState(() => JSON.parse(sessionStorage.getItem('chat') || '[]'));
  const [texto, setTexto] = useState('');
  const [ocupado, setOcupado] = useState(false);
  const [ouvindo, setOuvindo] = useState(false);
  const [proposta, setProposta] = useState(null);
  const [senha, setSenha] = useState('');
  const origemRef = useRef('painel');

  useEffect(() => { sessionStorage.setItem('chat', JSON.stringify(msgs.slice(-50))); }, [msgs]);

  async function perguntar(pergunta, origem) {
    if (!pergunta.trim()) return;
    origemRef.current = origem;
    setMsgs((m) => [...m, { de: 'eu', texto: pergunta }]);
    setTexto(''); setOcupado(true); setProposta(null);
    try {
      const r = await api('/api/agente', { method: 'POST', body: { mensagem: pergunta, origem } });
      setMsgs((m) => [...m, { de: 'agente', texto: r.resposta, extra: r.ferramentas?.length ? `consultou: ${r.ferramentas.join(', ')}` : '' }]);
      if (r.proposta) setProposta(r.proposta);
    } catch (e) {
      setMsgs((m) => [...m, { de: 'agente', texto: `Erro: ${e.message}` }]);
    } finally {
      setOcupado(false);
    }
  }

  function ouvir() {
    if (!Reconhecimento) return alertaSemVoz();
    const rec = new Reconhecimento();
    rec.lang = 'pt-BR';
    rec.onresult = (e) => perguntar(e.results[0][0].transcript, 'voz');
    rec.onend = () => setOuvindo(false);
    setOuvindo(true);
    rec.start();
  }

  function alertaSemVoz() {
    setMsgs((m) => [...m, { de: 'agente', texto: 'Este navegador não tem reconhecimento de voz. Use o Chrome.' }]);
  }

  async function confirmar() {
    try {
      await pedirComando({
        acao: proposta.acao,
        origem: origemRef.current === 'voz' ? 'voz' : 'agente',
        senha: proposta.exige_senha ? senha : undefined,
      });
      setMsgs((m) => [...m, { de: 'agente', texto: `Pedido de ${proposta.acao} enviado. Acompanhe a confirmação no Painel.` }]);
      setProposta(null); setSenha('');
    } catch (e) {
      setMsgs((m) => [...m, { de: 'agente', texto: `Não enviado: ${e.message}` }]);
    }
  }

  return (
    <div className="assistente">
      <ul className="chat">
        {!msgs.length && <li className="dica">Ex.: "Qual zona mais entrou em modo degradado esta semana?" ou "arme a central". Para desarmar, use o botão na casa.</li>}
        {msgs.map((m, i) => (
          <li key={i} className={m.de}>{m.texto}{m.extra && <small>{m.extra}</small>}</li>
        ))}
        {ocupado && <li className="agente">…</li>}
      </ul>

      {proposta && (
        <div className="cartao proposta">
          <p>O assistente propõe: <strong>{proposta.acao}</strong>. Nada foi executado ainda.</p>
          {proposta.exige_senha && (
            <input type="password" placeholder="Senha para desarmar" value={senha} onChange={(e) => setSenha(e.target.value)} />
          )}
          <div className="linha">
            <button onClick={() => setProposta(null)}>Cancelar</button>
            <button className={proposta.acao === 'DESARMAR' ? 'perigo' : 'primario'} onClick={confirmar}>Confirmar</button>
          </div>
        </div>
      )}

      <form className="entrada" onSubmit={(e) => { e.preventDefault(); perguntar(texto, 'painel'); }}>
        <input value={texto} onChange={(e) => setTexto(e.target.value)} placeholder="Pergunte ou peça…" disabled={ocupado} />
        <button type="button" className={`microfone ${ouvindo ? 'ouvindo' : ''}`} onClick={ouvir} disabled={ocupado} aria-label={ouvindo ? 'Ouvindo' : 'Falar'} title={ouvindo ? 'Ouvindo…' : 'Falar'}><IconeMicrofone /></button>
        <button className="primario" disabled={ocupado}>Enviar</button>
      </form>
    </div>
  );
}
