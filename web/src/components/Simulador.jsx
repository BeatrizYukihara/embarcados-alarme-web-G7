import { useState } from 'react';
import { sim } from '../lib/demo.js';

// Painel flutuante do modo demo: faz o papel da maquete (sensores, falhas, rede).
export default function Simulador() {
  const [aberto, setAberto] = useState(false);
  const [zona, setZona] = useState(1);
  const [, forcar] = useState(0);
  const s = sim.estado();
  const f = (fn) => () => { fn(); forcar((x) => x + 1); };

  if (!aberto) return <button className="sim-fab" onClick={() => setAberto(true)}>🧪 Simular maquete</button>;
  return (
    <div className="sim">
      <div className="linha"><strong>Simular maquete</strong><button className="link" onClick={() => setAberto(false)}>fechar</button></div>
      <div className="sim-zonas">
        {[1, 2, 3, 4].map((z) => <button key={z} className={z === zona ? 'ativa' : ''} onClick={() => setZona(z)}>Z{z}</button>)}
      </div>
      <div className="sim-grade">
        <button onClick={f(() => sim.evidencia(zona))}>1º sensor detecta</button>
        <button onClick={f(() => sim.confirmar(zona))}>2º sensor confirma</button>
        <button onClick={f(() => sim.degradar(zona))}>Tcorr expira</button>
        <button onClick={f(() => sim.falha(zona))}>Falha no sensor</button>
        <button onClick={f(() => sim.reparar(zona))}>Reparar falha</button>
        <button onClick={f(() => sim.teste(zona))}>Liga/desliga TESTE</button>
      </div>
      <div className="sim-grade">
        <button className={s.semRede ? 'ligado' : ''} onClick={f(sim.alternarRede)}>{s.semRede ? 'Rede: caída' : 'Derrubar rede'}</button>
        <button className={s.recusar ? 'ligado' : ''} onClick={f(sim.alternarRecusa)}>FPGA recusa próximo</button>
        <button className={s.mudo ? 'ligado' : ''} onClick={f(sim.alternarMudo)}>FPGA não responde</button>
      </div>
      <small className="fraco">Senha para desarmar/isolar: <b>demo</b>. Atraso da sirene: 15 s.</small>
    </div>
  );
}
