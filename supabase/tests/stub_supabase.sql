-- Simula o mínimo do Supabase (schema auth, role authenticated) para testar as migrations
-- num Postgres comum (CI ou local). NÃO rodar no Supabase de verdade.
create extension if not exists pgcrypto;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key, email text);
create or replace function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth, public to authenticated;
