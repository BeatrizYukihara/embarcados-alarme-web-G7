// Agente LLM com "tool calling".
// Regra de projeto: a LLM NÃO executa nada. Ela consulta dados calculados pelo backend
// e, no máximo, devolve uma PROPOSTA de comando. Quem executa é o usuário, confirmando
// no painel, pelo mesmo endpoint autenticado (/api/comandos).
import { db } from './db.js';

const env = process.env;

const SISTEMA = `Você é o assistente do alarme perimétrico do grupo G7 (maquete com 4 zonas).
Responda em português, curto e objetivo.
- Para qualquer número (contagens, proporções, tempos), chame as funções. Nunca invente valores.
- Sempre informe o período considerado e os números usados.
- Ao recomendar ação, seja coerente com a causa: zona com muito modo degradado -> verificar cabo,
  alinhamento do sensor óptico, resposta do sensor; falhas longas -> verificar alimentação/conector.
- Desarme só é aceito por voz ou pelo botão físico na casa; pedido de desarme digitado deve ser recusado com essa explicação.
- Se o usuário pedir para armar ou desarmar, chame propor_comando. Você não executa comandos:
  o usuário confirma no painel, e o desarme exige senha.
- Zona 0 é a central; zonas 1 a 4 são as da maquete.
Data/hora atual: {{AGORA}} (America/Sao_Paulo).`;

const FERRAMENTAS = [
  {
    type: 'function',
    function: {
      name: 'calcular_estatisticas',
      description: 'Calcula por zona: incidentes, confirmados, degradados, proporção de degradados, disparos da sirene, falhas, tempo total em falha (s) e isolamentos.',
      parameters: {
        type: 'object',
        properties: {
          zona: { type: 'integer', description: '1 a 4; omita para todas' },
          de: { type: 'string', description: 'início ISO 8601; padrão: 7 dias atrás' },
          ate: { type: 'string', description: 'fim ISO 8601; padrão: agora' },
          incluir_teste: { type: 'boolean', description: 'incluir eventos de modo TESTE (padrão false)' },
        },
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'consultar_eventos',
      description: 'Lista eventos do histórico (mais recentes primeiro).',
      parameters: {
        type: 'object',
        properties: {
          zona: { type: 'integer', description: '0 = central, 1 a 4 = zonas; omita para todas' },
          de: { type: 'string' },
          ate: { type: 'string' },
          limite: { type: 'integer', description: 'máximo de eventos (padrão 20)' },
        },
      },
    },
  },
  {
    type: 'function',
    function: {
      name: 'propor_comando',
      description: 'Propõe armar ou desarmar a central. NÃO executa: o usuário precisa confirmar no painel.',
      parameters: {
        type: 'object',
        properties: { acao: { type: 'string', enum: ['ARMAR', 'DESARMAR'] } },
        required: ['acao'],
      },
    },
  },
];

function periodo(a) {
  return {
    p_de: a.de ?? new Date(Date.now() - 7 * 86400e3).toISOString(),
    p_ate: a.ate ?? new Date().toISOString(),
  };
}

async function executarFerramenta(nome, args, ctx) {
  if (nome === 'propor_comando' && args.acao === 'DESARMAR' && process.env.DESARME_POR_VOZ !== 'true') {
    return { erro: 'Desarme só pelo botão físico na casa. Oriente o usuário a usá-lo.' };
  }
  if (nome === 'propor_comando' && args.acao === 'DESARMAR' && ctx.origem !== 'voz') {
    return { erro: 'Desarme só por voz ou pelo botão físico na casa. Peça ao usuário para falar o pedido no microfone.' };
  }
  if (nome === 'calcular_estatisticas') {
    const { data, error } = await db.rpc('calcular_estatisticas', {
      p_zona: args.zona ?? null, ...periodo(args), p_incluir_teste: !!args.incluir_teste,
    });
    if (error) return { erro: error.message };
    return { periodo: periodo(args), por_zona: data };
  }
  if (nome === 'consultar_eventos') {
    const { data, error } = await db.rpc('consultar_eventos', {
      p_zona: args.zona ?? null, ...periodo(args), p_limite: Math.min(args.limite ?? 20, 50),
    });
    if (error) return { erro: error.message };
    return data.map(({ payload, id, ...resto }) => resto);
  }
  if (nome === 'propor_comando') {
    if (!['ARMAR', 'DESARMAR'].includes(args.acao)) return { erro: 'acao inválida' };
    ctx.proposta = { acao: args.acao, exige_senha: args.acao === 'DESARMAR' };
    return { ok: true, observacao: 'Proposta registrada; aguardando confirmação do usuário no painel.' };
  }
  return { erro: `função desconhecida: ${nome}` };
}

async function chamarLLM(mensagens) {
  if ((env.LLM_PROVIDER || 'ollama') === 'azure') {
    const url = `${env.AZURE_OPENAI_ENDPOINT.replace(/\/$/, '')}/openai/deployments/${env.AZURE_OPENAI_DEPLOYMENT}/chat/completions?api-version=${env.AZURE_OPENAI_API_VERSION || '2024-10-21'}`;
    const r = await fetch(url, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'api-key': env.AZURE_OPENAI_KEY },
      body: JSON.stringify({ messages: mensagens, tools: FERRAMENTAS, temperature: 0.2 }),
    });
    if (!r.ok) throw new Error(`Azure OpenAI HTTP ${r.status}: ${await r.text()}`);
    const msg = (await r.json()).choices[0].message;
    return {
      bruto: msg,
      texto: msg.content ?? '',
      chamadas: (msg.tool_calls ?? []).map((c) => ({ id: c.id, nome: c.function.name, args: JSON.parse(c.function.arguments || '{}') })),
    };
  }
  const r = await fetch(`${env.OLLAMA_URL || 'http://localhost:11434'}/api/chat`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ model: env.OLLAMA_MODEL || 'llama3.1:8b', messages: mensagens, tools: FERRAMENTAS, stream: false, options: { temperature: 0.2 } }),
  });
  if (!r.ok) throw new Error(`Ollama HTTP ${r.status}: ${await r.text()}`);
  const msg = (await r.json()).message;
  return {
    bruto: msg,
    texto: msg.content ?? '',
    chamadas: (msg.tool_calls ?? []).map((c, i) => ({ id: `c${i}`, nome: c.function.name, args: c.function.arguments ?? {} })),
  };
}

/**
 * @param {string} pergunta texto digitado ou transcrito da voz
 * @returns {{ resposta: string, proposta: null | {acao, exige_senha}, ferramentas: string[] }}
 */
export async function responder(pergunta, origem = 'texto') {
  const agora = new Date().toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' });
  const mensagens = [
    { role: 'system', content: SISTEMA.replace('{{AGORA}}', `${agora} (UTC ${new Date().toISOString()})`) },
    { role: 'user', content: pergunta },
  ];
  const ctx = { proposta: null, origem };
  const usadas = [];

  for (let passo = 0; passo < 5; passo++) {
    const r = await chamarLLM(mensagens);
    if (!r.chamadas.length) {
      return { resposta: r.texto, proposta: ctx.proposta, ferramentas: usadas };
    }
    mensagens.push(r.bruto);
    for (const c of r.chamadas) {
      usadas.push(c.nome);
      const resultado = await executarFerramenta(c.nome, c.args, ctx);
      mensagens.push({ role: 'tool', tool_call_id: c.id, name: c.nome, content: JSON.stringify(resultado) });
    }
  }
  return { resposta: 'Não consegui concluir a consulta. Tente reformular.', proposta: ctx.proposta, ferramentas: usadas };
}
