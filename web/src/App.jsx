import { useEffect, useState } from 'react';
import { supabase, configurado } from './lib/supabase.js';
import Login from './pages/Login.jsx';
import Painel from './pages/Painel.jsx';
import Historico from './pages/Historico.jsx';
import Estatisticas from './pages/Estatisticas.jsx';
import Assistente from './pages/Assistente.jsx';
import Estrela from './components/Estrela.jsx';
import BotaoTema from './components/BotaoTema.jsx';

const ABAS = [
  { id: 'painel', nome: 'Painel', C: Painel },
  { id: 'historico', nome: 'Histórico', C: Historico },
  { id: 'estatisticas', nome: 'Estatísticas', C: Estatisticas },
  { id: 'assistente', nome: 'Assistente', C: Assistente },
];

export default function App() {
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
  const [aba, setAba] = useState('painel');

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSessao(data.session));
    const { data } = supabase.auth.onAuthStateChange((_e, s) => setSessao(s));
    return () => data.subscription.unsubscribe();
  }, []);

  if (sessao === undefined) return <div className="carregando">Carregando…</div>;
  if (!sessao) return <Login />;

  const Atual = ABAS.find((a) => a.id === aba).C;
  return (
    <div className="app">
      <header className="topo">
        <strong className="marca"><Estrela /> Alarme G7</strong>
        <div className="topo-acoes">
          <BotaoTema />
          <button className="link" onClick={() => supabase.auth.signOut()}>Sair</button>
        </div>
      </header>
      <main className="conteudo"><Atual irPara={setAba} /></main>
      <nav className="abas">
        {ABAS.map((a) => (
          <button key={a.id} className={a.id === aba ? 'ativa' : ''} onClick={() => setAba(a.id)}>{a.nome}</button>
        ))}
      </nav>
    </div>
  );
}
