-- Ajustes apontados pelo Security Advisor do Supabase.
-- is_membro() só precisa ser chamada por usuários logados (dentro das políticas de RLS).
revoke execute on function public.is_membro() from public, anon;
-- search_path fixo na função do trigger.
alter function public.trg_evento_atualiza_incidente() set search_path = public;
