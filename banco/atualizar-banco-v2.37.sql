-- =====================================================================
-- Artas · atualização do banco v2.37 · FINALIZAR O DIA DA PRODUÇÃO · idempotente
-- Decisões do dono (30/11/2026):
--  · Cada dia é uma programação individual. No dia seguinte o engenheiro "finaliza o dia": dá um OK de que está
--    ciente de como ficou (ex.: programado 100, feito 90). A pendência some e o histórico fica guardado.
--  · Se precisar recuperar o que faltou, ele AUMENTA a programação do dia seguinte (não muda a data da antiga).
--  · Um OK só para o dia inteiro: todas as programações ativas e abertas daquele dia são finalizadas juntas.
--    Observação é opcional; o sistema grava sozinho "feitas X de Y receitas".
--  · Quem pode: os mesmos que programam (admin, engenharia, gestor da produção) → pode('programacao').
--  · Só dia que já passou (hoje ainda está em produção). Batelada ainda batendo naquele dia impede (finalize antes).
-- Nenhum dado é apagado. As quantidades programadas não mudam.
-- =====================================================================

-- 1. RESUMO DO DIA (o que o engenheiro vê antes de dar o OK)
create or replace function public.programacao_dia_resumo(p_data date)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public._exigir('programacao');
  if p_data is null then raise exception 'Informe o dia.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', g.id, 'ficha', f.nome, 'codigo', f.codigo, 'programado', g.quantidade,
      'feito', greatest(coalesce((select sum(multiplicador) from public.producoes where programacao_id = g.id), 0),
                        coalesce((select count(*) from public.bateladas where programacao_id = g.id and situacao = 'finalizada'), 0)),
      'batendo', (select count(*) from public.bateladas where programacao_id = g.id and situacao = 'em_producao'))
      order by f.nome, g.id)
    from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
   where g.data = p_data and g.situacao = 'ativa' and g.finalizada_em is null), '[]'::jsonb);
end $$;
revoke execute on function public.programacao_dia_resumo(date) from public, anon;
grant execute on function public.programacao_dia_resumo(date) to authenticated;

-- 2. FINALIZAR O DIA (um OK para todas as programações abertas daquele dia)
create or replace function public.finalizar_dia(p_data date, p_obs text default null)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_g record; v_feito numeric; v_n int := 0; v_abertas int; v_obs text := nullif(btrim(coalesce(p_obs, '')), '');
begin
  perform public._exigir('programacao');
  if p_data is null then raise exception 'Informe o dia.'; end if;
  if p_data >= public._hoje() then raise exception 'Só dá para finalizar um dia que já passou (hoje ainda está em produção).'; end if;
  if length(coalesce(v_obs, '')) > 500 then raise exception 'Observação muito longa (máximo 500 letras).'; end if;
  select count(*) into v_abertas from public.bateladas b join public.programacoes pr on pr.id = b.programacao_id
   where pr.data = p_data and pr.situacao = 'ativa' and pr.finalizada_em is null and b.situacao = 'em_producao';
  if v_abertas > 0 then
    raise exception 'Há % batelada(s) desse dia ainda em produção: finalize-as em "Finalizar bateladas" antes de finalizar o dia.', v_abertas;
  end if;
  for v_g in select * from public.programacoes
              where data = p_data and situacao = 'ativa' and finalizada_em is null order by id for update loop
    select greatest(coalesce((select sum(multiplicador) from public.producoes where programacao_id = v_g.id), 0),
                    coalesce((select count(*) from public.bateladas where programacao_id = v_g.id and situacao = 'finalizada'), 0))
      into v_feito;
    update public.programacoes set finalizada_em = now(), finalizada_por = auth.uid(),
      finalizada_obs = format('Dia finalizado: feitas %s de %s receitas%s', public._fmt(v_feito), public._fmt(v_g.quantidade),
                              case when v_obs is not null then ' · ' || v_obs else '' end),
      atualizado_em = now(), atualizado_por = auth.uid()
     where id = v_g.id;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Não há programação aberta nesse dia.'; end if;
  return v_n;
end $$;
revoke execute on function public.finalizar_dia(date, text) from public, anon;
grant execute on function public.finalizar_dia(date, text) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.37.0', 'Finalizar o dia da produção: um OK do engenheiro fecha as programações do dia anterior e guarda programado × feito')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Finalizar o dia (função protegida)' as verificacao,
       case when (select prosecdef from pg_proc where oid = 'public.finalizar_dia(date,text)'::regprocedure)
             and pg_get_functiondef('public.finalizar_dia(date,text)'::regprocedure) like '%_exigir(''programacao'')%'
             and pg_get_functiondef('public.finalizar_dia(date,text)'::regprocedure) like '%p_data >= public._hoje()%' then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Resumo do dia (função protegida)',
       case when (select prosecdef from pg_proc where oid = 'public.programacao_dia_resumo(date)'::regprocedure)
             and pg_get_functiondef('public.programacao_dia_resumo(date)'::regprocedure) like '%_exigir(''programacao'')%' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.37.0') then 'OK (2.37.0)' else 'ATENÇÃO' end;
