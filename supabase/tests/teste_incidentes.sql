-- Testes do banco: deduplicação, incidente único, estatísticas e RLS.
-- Falha (exceção) se alguma verificação não bater.
begin;

insert into public.eventos (event_id, incident_id, zona, tipo, ts_evento, payload) values
  ('t1', 'inc-a', 2, 'EVIDENCIA', now() - interval '10 min', '{}'),
  ('t2', 'inc-a', 2, 'AL_NORMAL', now() - interval '9 min',  '{}'),
  ('t3', 'inc-b', 3, 'EVIDENCIA', now() - interval '8 min',  '{}'),
  ('t4', 'inc-b', 3, 'AL_DEG',    now() - interval '7 min',  '{}'),
  ('t5', 'inc-a', 0, 'DISPARO',   now() - interval '6 min',  '{}'),
  ('t6', null,    4, 'FALHA',     now() - interval '5 min',  '{}'),
  ('t7', null,    4, 'FALHA_FIM', now() - interval '3 min',  '{}');

-- Reenvio do mesmo event_id não duplica
insert into public.eventos (event_id, incident_id, zona, tipo, payload)
values ('t2', 'inc-a', 2, 'AL_NORMAL', '{}') on conflict (event_id) do nothing;

do $$
declare r record;
begin
  if (select count(*) from public.eventos) <> 7 then raise exception 'dedupe falhou'; end if;
  if (select count(*) from public.incidentes) <> 2 then raise exception 'esperava 2 incidentes'; end if;

  select * into r from public.incidentes where incident_id = 'inc-a';
  if r.zona <> 2 or r.confirmado_em is null or r.disparo_em is null then
    raise exception 'incidente inc-a incorreto: %', row_to_json(r);
  end if;
  if not (select degradado from public.incidentes where incident_id = 'inc-b') then
    raise exception 'inc-b deveria ser degradado';
  end if;

  select * into r from public.calcular_estatisticas() where zona = 3;
  if r.incidentes <> 1 or r.degradados <> 1 or r.proporcao_degradados <> 1 then
    raise exception 'estatística zona 3 incorreta: %', row_to_json(r);
  end if;
  select * into r from public.calcular_estatisticas() where zona = 4;
  if r.tempo_falha_s not between 119 and 121 then
    raise exception 'tempo de falha zona 4 incorreto: %', r.tempo_falha_s;
  end if;
end $$;

-- Comandos de zona: zona obrigatória em ISOLAR/REINTEGRAR e proibida em ARMAR
insert into public.comandos (acao, alvo, zona, origem, expira_em) values ('ISOLAR', 'ISOLADA', 3, 'painel', now());
do $$ begin
  begin
    insert into public.comandos (acao, alvo, origem, expira_em) values ('ISOLAR', 'ISOLADA', 'painel', now());
    raise exception 'aceitou ISOLAR sem zona';
  exception when check_violation then null; end;
  begin
    insert into public.comandos (acao, alvo, zona, origem, expira_em) values ('ARMAR', 'ARMADA', 1, 'painel', now());
    raise exception 'aceitou ARMAR com zona';
  exception when check_violation then null; end;
end $$;

-- RLS: não membro não lê; membro lê
insert into auth.users values ('00000000-0000-0000-0000-00000000000a', 'membro@x'), ('00000000-0000-0000-0000-00000000000b', 'outro@x');
insert into public.membros values ('00000000-0000-0000-0000-00000000000a', 'Membro', true);
grant select on all tables in schema public to authenticated;

set local role authenticated;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
do $$ begin
  if (select count(*) from public.eventos) <> 0 then raise exception 'RLS: não membro leu eventos'; end if;
end $$;
set local request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  if (select count(*) from public.eventos) <> 7 then raise exception 'RLS: membro não leu eventos'; end if;
end $$;

reset role;
select 'todos os testes de banco passaram' as resultado;
rollback;
