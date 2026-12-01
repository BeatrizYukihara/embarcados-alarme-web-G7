import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase.js';
import { DEMO, estatisticasDemo } from '../lib/demo.js';

const PERIODOS = { '24h': 1, '7d': 7, '30d': 30 };

function fmtTempo(s) {
  const n = Number(s);
  if (n < 60) return `${n.toFixed(0)} s`;
  if (n < 3600) return `${(n / 60).toFixed(1)} min`;
  return `${(n / 3600).toFixed(1)} h`;
}

export default function Estatisticas() {
  const [periodo, setPeriodo] = useState('7d');
  const [teste, setTeste] = useState(false);
  const [dados, setDados] = useState([]);
  const [erro, setErro] = useState(null);

  useEffect(() => {
    const de = new Date(Date.now() - PERIODOS[periodo] * 86400e3).toISOString();
    if (DEMO) { setDados(estatisticasDemo({ incluirTeste: teste })); return; }
    // Mesma função que o agente usa: o cálculo é do backend (Postgres).
    supabase.rpc('calcular_estatisticas', { p_de: de, p_ate: new Date().toISOString(), p_incluir_teste: teste })
      .then(({ data, error }) => { if (error) setErro(error.message); else { setErro(null); setDados(data); } });
  }, [periodo, teste]);

  const maxDeg = Math.max(1, ...dados.map((d) => Number(d.degradados)));

  return (
    <>
      <div className="filtros">
        {Object.keys(PERIODOS).map((p) => (
          <button key={p} className={p === periodo ? 'ativa' : ''} onClick={() => setPeriodo(p)}>{p}</button>
        ))}
        <label><input type="checkbox" checked={teste} onChange={(e) => setTeste(e.target.checked)} /> incluir TESTE</label>
      </div>
      {erro && <p className="erro">{erro}</p>}
      <div className="grade-zonas">
        {dados.map((d) => (
          <div key={d.zona} className="cartao">
            <strong>Zona {d.zona}</strong>
            <dl className="numeros">
              <dt>Incidentes</dt><dd>{d.incidentes}</dd>
              <dt>Confirmados</dt><dd>{d.confirmados}</dd>
              <dt>Degradados</dt><dd>{d.degradados} ({(Number(d.proporcao_degradados) * 100).toFixed(0)}%)</dd>
              <dt>Disparos</dt><dd>{d.disparos_sirene}</dd>
              <dt>Tempo em falha</dt><dd>{fmtTempo(d.tempo_falha_s)}</dd>
              <dt>Isolamentos</dt><dd>{d.isolamentos}</dd>
            </dl>
            <div className="barra"><div style={{ width: `${(Number(d.degradados) / maxDeg) * 100}%` }} /></div>
          </div>
        ))}
      </div>
    </>
  );
}
