import { useState } from 'react';
import { supabase } from '../lib/supabase.js';
import Arvore from '../components/Arvore.jsx';
import BotaoTema from '../components/BotaoTema.jsx';

export default function Login() {
  const [email, setEmail] = useState('');
  const [senha, setSenha] = useState('');
  const [erro, setErro] = useState(null);
  const [enviando, setEnviando] = useState(false);

  async function entrar(e) {
    e.preventDefault();
    setEnviando(true); setErro(null);
    const { error } = await supabase.auth.signInWithPassword({ email, password: senha });
    if (error) setErro('E-mail ou senha incorretos');
    setEnviando(false);
  }

  return (
    <form className="login" onSubmit={entrar}>
      <BotaoTema />
      <Arvore />
      <h1>Alarme G7</h1>
      <p className="saudacao">Boas festas · Grupo 7</p>
      <input type="email" placeholder="E-mail" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="username" required />
      <input type="password" placeholder="Senha" value={senha} onChange={(e) => setSenha(e.target.value)} autoComplete="current-password" required />
      {erro && <p className="erro">{erro}</p>}
      <button className="primario" disabled={enviando}>{enviando ? 'Entrando…' : 'Entrar'}</button>
    </form>
  );
}
