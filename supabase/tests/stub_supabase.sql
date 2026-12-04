-- Simula o mínimo do Supabase (schema auth, roles anon, authenticated, service_role) para testar as migrations
-- num Postgres comum (CI ou local). NÃO rodar no Supabase de verdade.
create extension if not exists pgcrypto;
do $$ begin create role anon; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
do $$ begin create role service_role; exception when duplicate_object then null; end $$;
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key, email text);
create or replace function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth, public to anon, authenticated, service_role;
-- Igual ao Supabase: objetos novos do schema public já nascem com permissão para os papéis da API
-- (quem restringe de verdade é o RLS e os revoke das migrations).
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
