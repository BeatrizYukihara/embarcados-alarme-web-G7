import { createClient } from '@supabase/supabase-js';
import { config } from './config.js';

const opcoes = { auth: { persistSession: false, autoRefreshToken: false } };

// service_role ignora RLS: só a ponte usa.
export const db = createClient(config.supabase.url, config.supabase.serviceKey, opcoes);

// anon: usado para validar senha no desarme (reautenticação).
export const dbAnon = createClient(config.supabase.url, config.supabase.anonKey, opcoes);
