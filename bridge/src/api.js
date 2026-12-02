import express from 'express';
import cors from 'cors';
import { config } from './config.js';
import { db, dbAnon } from './db.js';
import { criarComando, ErroComando, EXIGE_SENHA } from './comandos.js';
import { responder } from './agente.js';
import { canaisConfigurados } from './alertas.js';

// Autenticação: o painel manda o access_token do Supabase Auth no header Authorization.
async function autenticar(req, res, next) {
  const token = (req.headers.authorization || '').replace(/^Bearer\s+/i, '');
  if (!token) return res.status(401).json({ erro: 'sem token' });
  const { data, error } = await db.auth.getUser(token);
  if (error || !data?.user) return res.status(401).json({ erro: 'token inválido' });
  const { data: membro } = await db.from('membros').select('nome, pode_comandar').eq('user_id', data.user.id).maybeSingle();
  if (!membro) return res.status(403).json({ erro: 'usuário não é membro do G7' });
  req.usuario = { id: data.user.id, email: data.user.email, ...membro };
  next();
}

const num = (v) => (v === undefined || v === '' ? null : Number(v));

export function criarApi() {
  const app = express();
  app.use(cors({ origin: config.corsOrigins }));
  app.use(express.json({ limit: '32kb' }));

  app.get('/api/saude', (_req, res) => res.json({ ok: true, alertas: canaisConfigurados() }));

  app.post('/api/comandos', autenticar, async (req, res) => {
    try {
      const { acao, zona, origem = 'painel', client_req_id: clientReqId, senha } = req.body ?? {};
      if (!req.usuario.pode_comandar) throw new ErroComando(403, 'usuário sem permissão de comando');

      // "O desarme exige confirmação autenticada": reautentica com a senha da conta.
      // Isolar zona também reduz a cobertura, então segue a mesma regra.
      if (EXIGE_SENHA.has(acao)) {
        if (!senha) throw new ErroComando(401, `${acao.toLowerCase()} exige senha`);
        const { error } = await dbAnon.auth.signInWithPassword({ email: req.usuario.email, password: senha });
        if (error) throw new ErroComando(401, 'senha incorreta');
      }

      const cmd = await criarComando({ acao, zona: zona == null ? undefined : Number(zona), origem, userId: req.usuario.id, clientReqId });
      res.status(202).json(cmd);
    } catch (e) {
      res.status(e instanceof ErroComando ? e.status : 500).json({ erro: e.message });
    }
  });

  app.get('/api/estatisticas', autenticar, async (req, res) => {
    const { data, error } = await db.rpc('calcular_estatisticas', {
      p_zona: num(req.query.zona),
      p_de: req.query.de ?? new Date(Date.now() - 7 * 86400e3).toISOString(),
      p_ate: req.query.ate ?? new Date().toISOString(),
      p_incluir_teste: req.query.teste === 'true',
    });
    if (error) return res.status(500).json({ erro: error.message });
    res.json(data);
  });

  app.get('/api/eventos', autenticar, async (req, res) => {
    const { data, error } = await db.rpc('consultar_eventos', {
      p_zona: num(req.query.zona),
      p_de: req.query.de ?? new Date(Date.now() - 7 * 86400e3).toISOString(),
      p_ate: req.query.ate ?? new Date().toISOString(),
      p_limite: num(req.query.limite) ?? 100,
    });
    if (error) return res.status(500).json({ erro: error.message });
    res.json(data);
  });

  app.post('/api/agente', autenticar, async (req, res) => {
    const pergunta = String(req.body?.mensagem ?? '').slice(0, 1000);
    if (!pergunta) return res.status(400).json({ erro: 'mensagem vazia' });
    try {
      res.json(await responder(pergunta, req.body?.origem === 'voz' ? 'voz' : 'texto'));
    } catch (e) {
      console.error('[agente]', e.message);
      res.status(502).json({ erro: `agente indisponível: ${e.message}` });
    }
  });

  return app;
}
