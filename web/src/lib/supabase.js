import { createClient } from '@supabase/supabase-js';

const url = import.meta.env.VITE_SUPABASE_URL;
const chave = import.meta.env.VITE_SUPABASE_ANON_KEY;

export const configurado = Boolean(url && chave);

// Sem .env.local o app mostra uma mensagem em vez de quebrar.
export const supabase = configurado ? createClient(url, chave) : null;
