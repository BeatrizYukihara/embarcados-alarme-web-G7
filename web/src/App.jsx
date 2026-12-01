import { useEffect, useState } from 'react';
import { supabase, configurado } from './lib/supabase.js';
import { DEMO } from './lib/demo.js';
import Simulador from './components/Simulador.jsx';
import Login from './pages/Login.jsx';
import Painel from './pages/Painel.jsx';
import Historico from './pages/Historico.jsx';
import Estatisticas from './pages/Estatisticas.jsx';
import Assistente from './pages/Assistente.jsx';

const ABAS = [
  { id: 'painel', nome: 'Painel', C: Painel },
  { id: 'historico', nome: 'Histórico', C: Historico },
  { id: 'estatisticas', nome: 'Estatísticas', C: Estatisticas },
  { id: 'assistente', nome: 'Assistente', C: Assistente },
];

export default function App() {
  if (DEMO) return <Casca sair={null} demo />;
  if (!configurado) {
    return (
      <div className="login">
        <h1>Alarme G7</h1>
        <p className="erro">Faltam VITE_SUPABASE_URL e VITE_SUPABASE_ANON_KEY. Copie web/.env.example para web/.env.local e preencha.</p>
      </div>
    );
  }
  return <AppLogado />;
}

function AppLogado() {
  const [sessao, setSessao] = useState(undefined);

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSessao(data.session));
    const { data } = supabase.auth.onAuthStateChange((_e, s) => setSessao(s));
    return () => data.subscription.unsubscribe();
  }, []);

  if (sessao === undefined) return <div className="carregando">Carregando…</div>;
  if (!sessao) return <Login />;
  return <Casca sair={() => supabase.auth.signOut()} />;
}

function Casca({ sair, demo }) {
  const [aba, setAba] = useState('painel');
  const Atual = ABAS.find((a) => a.id === aba).C;
  return (
    <div className="app">
      <header className="topo">
        <strong>Alarme G7{demo && <span className="tag azul" style={{ marginLeft: 8 }}>DEMO</span>}</strong>
        {sair && <button className="link" onClick={sair}>Sair</button>}
      </header>
      <main className="conteudo"><Atual irPara={setAba} /></main>
      <nav className="abas">
        {ABAS.map((a) => (
          <button key={a.id} className={a.id === aba ? 'ativa' : ''} onClick={() => setAba(a.id)}>{a.nome}</button>
        ))}
      </nav>
      {demo && <Simulador />}
    </div>
  );
}
