-- G7 - Alarme perimétrico: esquema inicial
-- Rodar no SQL Editor do Supabase (ou `supabase db push`).
-- Escrita: somente a ponte (service_role, que ignora RLS).
-- Leitura: somente usuários autenticados e cadastrados em membros.

-- ---------------------------------------------------------------
-- Membros (quem pode ver o painel e quem pode comandar)
-- ---------------------------------------------------------------
create table if not exists public.membros (
  user_id       uuid primary key references auth.users(id) on delete cascade,
  nome          text not null,
  pode_comandar boolean not null default true,
  criado_em     timestamptz not null default now()
);

create or replace function public.is_membro()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.membros where user_id = auth.uid());
$$;

-- ---------------------------------------------------------------
-- Eventos (histórico bruto, deduplicado por event_id)
-- ---------------------------------------------------------------
create table if not exists public.eventos (
  id           bigint generated always as identity primary key,
  event_id     text not null unique,
  incident_id  text,
  seq          integer,
  zona         smallint not null check (zona between 0 and 4),
  tipo         text not null check (tipo in (
                 'EVIDENCIA','AL_NORMAL','AL_DEG','FALHA','FALHA_FIM',
                 'ISOLADA','REINTEGRADA','MANUTENCAO',
                 'ARMADA','DESARMADA','DISPARO',
                 'TESTE_INICIO','TESTE_FIM')),
  estado       text,
  degradado    boolean not null default false,
  motivo       text,
  teste        boolean not null default false,
  ts_evento    timestamptz,               -- horário informado pela ESP (pode ser null sem NTP)
  ts_recebido  timestamptz not null default now(),
  payload      jsonb not null
);
create index if not exists eventos_ts_idx     on public.eventos (coalesce(ts_evento, ts_recebido) desc);
create index if not exists eventos_zona_idx   on public.eventos (zona, ts_recebido desc);
create index if not exists eventos_inc_idx    on public.eventos (incident_id);

-- ---------------------------------------------------------------
-- Incidentes (1 linha por ocorrência; confirmação atualiza a mesma)
-- ---------------------------------------------------------------
create table if not exists public.incidentes (
  incident_id    text primary key,
  zona           smallint not null,
  inicio         timestamptz not null,
  confirmado_em  timestamptz,               -- AL_NORMAL (RU=11 dentro de Tcorr)
  degradado_em   timestamptz,               -- AL_DEG
  disparo_em     timestamptz,               -- central disparou a sirene
  degradado      boolean not null default false,
  teste          boolean not null default false,
  ultimo_tipo    text not null,
  atualizado_em  timestamptz not null default now()
);
create index if not exists incidentes_inicio_idx on public.incidentes (inicio desc);

create or replace function public.trg_evento_atualiza_incidente()
returns trigger language plpgsql as $$
declare
  t timestamptz := coalesce(new.ts_evento, new.ts_recebido);
begin
  if new.incident_id is null then
    return new;
  end if;

  insert into public.incidentes as i (incident_id, zona, inicio, degradado, teste, ultimo_tipo,
                                      confirmado_em, degradado_em, disparo_em)
  values (new.incident_id, new.zona, t, new.degradado or new.tipo = 'AL_DEG', new.teste, new.tipo,
          case when new.tipo = 'AL_NORMAL' then t end,
          case when new.tipo = 'AL_DEG'    then t end,
          case when new.tipo = 'DISPARO'   then t end)
  on conflict (incident_id) do update set
    inicio        = least(i.inicio, excluded.inicio),
    confirmado_em = coalesce(i.confirmado_em, excluded.confirmado_em),
    degradado_em  = coalesce(i.degradado_em,  excluded.degradado_em),
    disparo_em    = coalesce(i.disparo_em,    excluded.disparo_em),
    degradado     = i.degradado or excluded.degradado,
    teste         = i.teste or excluded.teste,
    -- zona 0 (central) não sobrescreve a zona de origem do incidente
    zona          = case when i.zona = 0 then excluded.zona else i.zona end,
    ultimo_tipo   = excluded.ultimo_tipo,
    atualizado_em = now();
  return new;
end $$;

drop trigger if exists evento_atualiza_incidente on public.eventos;
create trigger evento_atualiza_incidente
  after insert on public.eventos
  for each row execute function public.trg_evento_atualiza_incidente();

-- ---------------------------------------------------------------
-- Estado atual (zona 0 = central, 1..4 = zonas). Alimentado pelo tópico estado.
-- ---------------------------------------------------------------
create table if not exists public.estado_atual (
  zona            smallint primary key check (zona between 0 and 4),
  estado          text not null default 'DESCONHECIDO',
  al              boolean not null default false,
  deg             boolean not null default false,
  isolada         boolean not null default false,
  manutencao      boolean not null default false,
  teste           boolean not null default false,
  atraso_s        smallint,                 -- só zona 0
  display         text,                     -- só zona 0 (A / d / U)
  sirene          boolean,                  -- só zona 0
  ts_dispositivo  timestamptz,
  atualizado_em   timestamptz not null default now()
);
insert into public.estado_atual (zona) values (0),(1),(2),(3),(4) on conflict do nothing;

-- ---------------------------------------------------------------
-- Conexão da ESP32 (LWT + heartbeat)
-- ---------------------------------------------------------------
create table if not exists public.conexao (
  dispositivo    text primary key,
  status         text not null check (status in ('online','offline','sem_sinal')),
  rssi           smallint,
  fila           integer,
  ultimo_sinal   timestamptz,
  atualizado_em  timestamptz not null default now()
);
insert into public.conexao (dispositivo, status) values ('central1','offline') on conflict do nothing;

-- ---------------------------------------------------------------
-- Comandos (arme/desarme) com validade e resultado do FPGA
-- ---------------------------------------------------------------
create table if not exists public.comandos (
  cmd_id          uuid primary key default gen_random_uuid(),
  client_req_id   text unique,              -- idempotência do lado do painel
  acao            text not null check (acao in ('ARMAR','DESARMAR')),
  alvo            text not null check (alvo in ('ARMADA','DESARMADA')),
  origem          text not null check (origem in ('painel','voz','agente')),
  solicitado_por  uuid references auth.users(id),
  emitido_em      timestamptz not null default now(),
  expira_em       timestamptz not null,
  status          text not null default 'PENDENTE'
                    check (status in ('PENDENTE','CONFIRMADO','RECUSADO','EXPIRADO','SEM_CONFIRMACAO','ERRO_ENVIO')),
  estado_central  text,
  motivo          text,
  respondido_em   timestamptz
);
create index if not exists comandos_emitido_idx on public.comandos (emitido_em desc);

-- ---------------------------------------------------------------
-- Alertas enviados (rastreabilidade dos canais)
-- ---------------------------------------------------------------
create table if not exists public.alertas (
  id           bigint generated always as identity primary key,
  event_id     text references public.eventos(event_id),
  canal        text not null,               -- email / telegram / whatsapp
  zonas        smallint[] not null,
  ok           boolean not null,
  erro         text,
  enviado_em   timestamptz not null default now()
);

-- ---------------------------------------------------------------
-- RLS: leitura só para membros; nenhuma escrita pelo cliente.
-- ---------------------------------------------------------------
alter table public.membros      enable row level security;
alter table public.eventos      enable row level security;
alter table public.incidentes   enable row level security;
alter table public.estado_atual enable row level security;
alter table public.conexao      enable row level security;
alter table public.comandos     enable row level security;
alter table public.alertas      enable row level security;

drop policy if exists membros_le_proprio on public.membros;
create policy membros_le_proprio on public.membros for select to authenticated using (user_id = auth.uid());

do $$
declare t text;
begin
  foreach t in array array['eventos','incidentes','estado_atual','conexao','comandos','alertas'] loop
    execute format('drop policy if exists %I on public.%I', t || '_leitura_membros', t);
    execute format('create policy %I on public.%I for select to authenticated using (public.is_membro())',
                   t || '_leitura_membros', t);
  end loop;
end $$;

-- ---------------------------------------------------------------
-- Realtime para o painel
-- ---------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin alter publication supabase_realtime add table public.estado_atual; exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.conexao;      exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.comandos;     exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.eventos;      exception when duplicate_object then null; end;
  end if;
end $$;
