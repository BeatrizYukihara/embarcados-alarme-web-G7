// Alertas em mais de um canal. Cada canal é opcional: só envia se estiver configurado no .env.
import nodemailer from 'nodemailer';
import { db } from './db.js';
import { montarTextoAlerta } from './validacao.js';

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

if (env.TELEGRAM_BOT_TOKEN && env.TELEGRAM_CHAT_ID) {
  canais.push({
    nome: 'telegram',
    enviar: async ({ texto }) => {
      const r = await fetch(`https://api.telegram.org/bot${env.TELEGRAM_BOT_TOKEN}/sendMessage`, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ chat_id: env.TELEGRAM_CHAT_ID, text: texto }),
      });
      if (!r.ok) throw new Error(`Telegram HTTP ${r.status}`);
    },
  });
}

if (env.CALLMEBOT_PHONE && env.CALLMEBOT_APIKEY) {
  canais.push({
    nome: 'whatsapp',
    enviar: async ({ texto }) => {
      const url = new URL('https://api.callmebot.com/whatsapp.php');
      url.searchParams.set('phone', env.CALLMEBOT_PHONE);
      url.searchParams.set('apikey', env.CALLMEBOT_APIKEY);
      url.searchParams.set('text', texto);
      const r = await fetch(url);
      if (!r.ok) throw new Error(`CallMeBot HTTP ${r.status}`);
    },
  });
}

export function canaisConfigurados() {
  return canais.map((c) => c.nome);
}

export async function enviarAlertaDisparo(evento) {
  const msg = montarTextoAlerta(evento);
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
