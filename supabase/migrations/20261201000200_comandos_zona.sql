-- Comandos de isolar/reintegrar zona pelo app.
-- No FPGA: EN_Z = chave_local_Z AND NOT isolada_remota_Z.
-- Reintegrar só é aceito com a central desarmada (tabela da MEF da zona).

alter table public.comandos add column if not exists zona smallint check (zona between 1 and 4);

alter table public.comandos drop constraint if exists comandos_acao_check;
alter table public.comandos add constraint comandos_acao_check
  check (acao in ('ARMAR','DESARMAR','ISOLAR','REINTEGRAR'));

alter table public.comandos drop constraint if exists comandos_alvo_check;
alter table public.comandos add constraint comandos_alvo_check
  check (alvo in ('ARMADA','DESARMADA','ISOLADA','MONITORA'));

-- Comando de zona precisa dizer a zona; comando da central não tem zona.
alter table public.comandos drop constraint if exists comandos_zona_coerente;
alter table public.comandos add constraint comandos_zona_coerente
  check ((acao in ('ISOLAR','REINTEGRAR')) = (zona is not null));
