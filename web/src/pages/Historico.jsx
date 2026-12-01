import { useState } from 'react';
import { useTabela } from '../lib/useTabela.js';
import { dataHora } from '../lib/tempo.js';

export default function Historico() {
  const [zona, setZona] = useState('');
  const [mostrarTeste, setMostrarTeste] = useState(true);
  const { linhas, erro } = useTabela('eventos', 'event_id', { ordem: 'ts_recebido', limite: 200 });

  const filtradas = linhas.filter((e) =>
    (zona === '' || e.zona === Number(zona)) && (mostrarTeste || !e.teste));

  return (
    <>
      <div className="filtros">
        <select value={zona} onChange={(e) => setZona(e.target.value)}>
          <option value="">Todas as zonas</option>
          <option value="0">Central</option>
          {[1, 2, 3, 4].map((z) => <option key={z} value={z}>Zona {z}</option>)}
        </select>
        <label><input type="checkbox" checked={mostrarTeste} onChange={(e) => setMostrarTeste(e.target.checked)} /> mostrar TESTE</label>
      </div>
      {erro && <p className="erro">{erro}</p>}
      <ul className="lista-eventos">
        {filtradas.map((e) => (
          <li key={e.event_id} className={`ev ${e.tipo.toLowerCase()}`}>
            <div className="linha">
              <strong>{e.zona === 0 ? 'Central' : `Zona ${e.zona}`} · {e.tipo}</strong>
              {e.teste && <span className="tag azul">TESTE</span>}
              {e.degradado && <span className="tag laranja">DEG</span>}
            </div>
            <small>{e.estado} · {e.motivo || '-'}</small>
            <small>
              Evento: {dataHora(e.ts_evento)} · recebido: {dataHora(e.ts_recebido)}
            </small>
            <small className="ids">{e.event_id}{e.incident_id ? ` · ${e.incident_id}` : ''}{e.seq != null ? ` · seq ${e.seq}` : ''}</small>
          </li>
        ))}
        {!filtradas.length && <li>Nenhum evento.</li>}
      </ul>
    </>
  );
}
