-- Funções que o painel e o agente usam. O cálculo é feito aqui (no backend),
-- a LLM só explica o resultado.
-- security invoker: chamadas pelo painel respeitam a RLS (só membros leem).

create or replace function public.consultar_eventos(
  p_zona   smallint    default null,
  p_de     timestamptz default now() - interval '7 days',
  p_ate    timestamptz default now(),
  p_limite integer     default 100
)
returns setof public.eventos
language sql stable security invoker set search_path = public as $$
  select *
  from public.eventos e
  where (p_zona is null or e.zona = p_zona)
    and coalesce(e.ts_evento, e.ts_recebido) between p_de and p_ate
  order by coalesce(e.ts_evento, e.ts_recebido) desc
  limit least(greatest(p_limite, 1), 1000);
$$;

create or replace function public.calcular_estatisticas(
  p_zona          smallint    default null,
  p_de            timestamptz default now() - interval '7 days',
  p_ate           timestamptz default now(),
  p_incluir_teste boolean     default false
)
returns table (
  zona                  smallint,
  incidentes            bigint,   -- ocorrências únicas (evidência + confirmação contam 1)
  confirmados           bigint,   -- AL_NORMAL
  degradados            bigint,   -- AL_DEG
  proporcao_degradados  numeric,  -- degradados / incidentes
  disparos_sirene       bigint,
  falhas                bigint,
  tempo_falha_s         numeric,  -- soma dos intervalos FALHA -> FALHA_FIM dentro do período
  isolamentos           bigint
)
language sql stable security invoker set search_path = public as $$
  with zonas as (
    select z::smallint as zona from generate_series(1, 4) z
    where p_zona is null or z = p_zona
  ),
  inc as (
    select i.zona,
           count(*)                                        as incidentes,
           count(*) filter (where i.confirmado_em is not null) as confirmados,
           count(*) filter (where i.degradado)             as degradados,
           count(*) filter (where i.disparo_em is not null) as disparos
    from public.incidentes i
    where i.inicio between p_de and p_ate
      and (p_incluir_teste or not i.teste)
    group by i.zona
  ),
  ev as (
    select e.zona, e.tipo, coalesce(e.ts_evento, e.ts_recebido) as t
    from public.eventos e
    where (p_incluir_teste or not e.teste)
  ),
  falhas as (
    select f.zona,
           greatest(f.t, p_de) as ini,
           least(coalesce((select min(x.t) from ev x
                           where x.zona = f.zona and x.tipo = 'FALHA_FIM' and x.t > f.t),
                          now()), p_ate) as fim
    from ev f
    where f.tipo = 'FALHA' and f.t <= p_ate
  ),
  fal as (
    select zona,
           count(*) filter (where fim > ini) as falhas,
           coalesce(sum(extract(epoch from (fim - ini))) filter (where fim > ini), 0) as tempo
    from falhas group by zona
  ),
  iso as (
    select zona, count(*) as isolamentos
    from ev where tipo = 'ISOLADA' and t between p_de and p_ate
    group by zona
  )
  select z.zona,
         coalesce(inc.incidentes, 0),
         coalesce(inc.confirmados, 0),
         coalesce(inc.degradados, 0),
         case when coalesce(inc.incidentes, 0) = 0 then 0
              else round(inc.degradados::numeric / inc.incidentes, 3) end,
         coalesce(inc.disparos, 0),
         coalesce(fal.falhas, 0),
         round(coalesce(fal.tempo, 0)::numeric, 1),
         coalesce(iso.isolamentos, 0)
  from zonas z
  left join inc on inc.zona = z.zona
  left join fal on fal.zona = z.zona
  left join iso on iso.zona = z.zona
  order by z.zona;
$$;

grant execute on function public.consultar_eventos(smallint, timestamptz, timestamptz, integer) to authenticated;
grant execute on function public.calcular_estatisticas(smallint, timestamptz, timestamptz, boolean) to authenticated;
