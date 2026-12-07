// Alertas do disparo. Cada canal é opcional: só envia se estiver configurado no .env.
import nodemailer from 'nodemailer';
import { db } from './db.js';
import { montarTextoAlerta, montarTextoZonaExtra, montarTextoFalha } from './validacao.js';

const env = process.env;

const canais = [];

if (env.SMTP_HOST && env.SMTP_USER && env.SMTP_PASS && env.ALERTA_EMAIL_PARA) {
  const transporte = nodemailer.createTransport({
    host: env.SMTP_HOST,
    port: Number(env.SMTP_PORT || 465),
    secure: Number(env.SMTP_PORT || 465) === 465,
    auth: { user: env.SMTP_USER, pass: env.SMTP_PASS },
  });
  canais.push({
    nome: 'email',
    enviar: ({ assunto, texto }) =>
      transporte.sendMail({ from: env.SMTP_USER, to: env.ALERTA_EMAIL_PARA, subject: assunto, text: texto }),
  });
}

// WhatsApp Cloud API (Meta). Mensagem iniciada pelo sistema precisa de template aprovado;
// sem template manda texto, que só chega se o número falou com o bot nas últimas 24 h.
if (env.WHATSAPP_TOKEN && env.WHATSAPP_PHONE_ID && env.WHATSAPP_PARA) {
  const destinos = env.WHATSAPP_PARA.split(',').map((n) => n.trim()).filter(Boolean);
  const url = `https://graph.facebook.com/v21.0/${env.WHATSAPP_PHONE_ID}/messages`;
  const corpo = (para, { texto, zonas }) => (env.WHATSAPP_TEMPLATE
    ? {
        messaging_product: 'whatsapp', to: para, type: 'template',
        template: {
          name: env.WHATSAPP_TEMPLATE,
          language: { code: env.WHATSAPP_IDIOMA || 'pt_BR' },
          components: env.WHATSAPP_TEMPLATE === 'hello_world' ? undefined : [{
            type: 'body',
            parameters: [
              { type: 'text', text: zonas.join(', ') || '?' },
              { type: 'text', text: new Date().toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo' }) },
            ],
          }],
        },
      }
    : { messaging_product: 'whatsapp', to: para, type: 'text', text: { body: texto } });
  canais.push({
    nome: 'whatsapp',
    enviar: async (msg) => {
      for (const para of destinos) {
        const r = await fetch(url, {
          method: 'POST',
          headers: { authorization: `Bearer ${env.WHATSAPP_TOKEN}`, 'content-type': 'application/json' },
          body: JSON.stringify(corpo(para, msg)),
        });
        if (!r.ok) throw new Error(`WhatsApp HTTP ${r.status}: ${(await r.text()).slice(0, 200)}`);
      }
    },
  });
}

export function canaisConfigurados() {
  return canais.map((c) => c.nome);
}

export const enviarAlertaDisparo = (evento) => enviarAlerta(evento, montarTextoAlerta(evento));
export const enviarAlertaZonaExtra = (evento) => enviarAlerta(evento, montarTextoZonaExtra(evento));
export const enviarAlertaFalha = (evento) => enviarAlerta(evento, montarTextoFalha(evento));

async function enviarAlerta(evento, msg) {
  if (!canais.length) {
    console.warn('[alerta] nenhum canal configurado; alerta só no log:', msg.assunto);
    return;
  }
  // Envia em paralelo: um canal fora do ar não atrasa os outros.
  const resultados = await Promise.allSettled(canais.map((c) => c.enviar(msg)));
  const linhas = resultados.map((r, i) => ({
    event_id: evento.event_id,
    canal: canais[i].nome,
    zonas: msg.zonas,
    ok: r.status === 'fulfilled',
    erro: r.status === 'rejected' ? String(r.reason?.message ?? r.reason) : null,
  }));
  linhas.forEach((l) => console.log(`[alerta] ${l.canal}: ${l.ok ? 'ok' : 'falhou - ' + l.erro}`));
  const { error } = await db.from('alertas').insert(linhas);
  if (error) console.error('[alerta] erro ao registrar:', error.message);
}
