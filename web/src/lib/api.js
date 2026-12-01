import { supabase } from './supabase.js';
import { DEMO, pedirComandoDemo, agenteDemo } from './demo.js';

const BASE = import.meta.env.VITE_API_URL || 'http://localhost:8080';

// Chama a ponte com o token do usuário logado. A ponte valida o token e a permissão.
export async function api(caminho, { method = 'GET', body } = {}) {
  if (DEMO && caminho === '/api/agente') return agenteDemo(body.mensagem);
  const { data } = await supabase.auth.getSession();
  const token = data.session?.access_token;
  const r = await fetch(`${BASE}${caminho}`, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const json = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(json.erro || `HTTP ${r.status}`);
  return json;
}

export function pedirComando({ acao, zona, origem = 'painel', senha }) {
  if (DEMO) return pedirComandoDemo({ acao, zona, origem, senha });
  return api('/api/comandos', {
    method: 'POST',
    body: { acao, zona, origem, senha, client_req_id: crypto.randomUUID() },
  });
}
