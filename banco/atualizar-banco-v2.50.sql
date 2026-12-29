-- =====================================================================
-- Artas · atualização do banco v2.50 (decisão 008 do chat, 29/12/2026)
-- CONSUMO MÉDIO, DESVIO E DIAS DE HISTÓRICO CONTADOS A PARTIR DA ENTRADA DE CADA PRODUTO.
--
-- Rodar inteiro (pode rodar de novo: é idempotente). No fim, a CONFERÊNCIA deve dizer OK.
-- Nenhum dado é alterado: só a função de cálculo (somente leitura) estatisticas_estoque.
--
-- Antes: a média dividia o consumo pelos dias desde o 1º lançamento do SISTEMA, igual para todos os produtos.
-- Agora: cada produto conta do dia (Brasília) do 1º movimento DELE, de qualquer tipo, até ontem, no máximo a janela
-- (parâmetro janela_consumo_dias). Dia sem saída dentro da janela conta como zero. Sem movimento = 0 dias.
-- O resto não muda (tipos de consumo, correções, prazo de entrega, a receber; transferência não é consumo).
-- =====================================================================

CREATE OR REPLACE FUNCTION public.estatisticas_estoque(p_janela integer DEFAULT 90)
 RETURNS TABLE(produto_id bigint, dias_historico integer, consumo_total numeric, media_dia numeric, desvio_dia numeric, a_receber numeric, lt_medio numeric, lt_desvio numeric, lt_qtd integer, ultima_saida timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_ini date := public._hoje() - p_janela; v_fim date := public._hoje() - 1;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if not public.acesso_amplo() then return; end if;
  return query
  -- v2.50 (decisão 008): a janela é de CADA PRODUTO: do dia do 1º movimento dele (qualquer tipo) até ontem.
  with prim as (
    select m.produto_id, min((m.data_hora at time zone 'America/Sao_Paulo')::date) as dia
      from public.movimentos m group by m.produto_id
  ),
  jan as (
    select f.produto_id, greatest(f.dia, v_ini) as ini,
           greatest(v_fim - greatest(f.dia, v_ini) + 1, 0) as n
      from prim f
  ),
  consumo as (
    select m.produto_id,
           (coalesce(o.data_hora, m.data_hora) at time zone 'America/Sao_Paulo')::date as dia,
           -m.quantidade as q
      from public.movimentos m
      left join public.movimentos o on o.id = m.corrige_id
     where (m.tipo in ('saida_receita','saida_avulsa','saida_almox','consumo')
            or (m.tipo = 'correcao' and o.tipo in ('saida_receita','saida_avulsa','saida_almox','consumo')))
       -- v2.26 (desempenho): só a janela do cálculo. Uma correção é sempre posterior ao lançamento que corrige,
       -- então o que ficar de fora daqui já estaria fora da janela (o resultado não muda).
       and m.data_hora >= (v_ini::timestamp at time zone 'America/Sao_Paulo')
  ),
  serie as (
    select j.produto_id, g.dia::date as dia, coalesce(sum(c.q), 0) as q
      from jan j cross join lateral generate_series(j.ini, v_fim, interval '1 day') g(dia)
      left join consumo c on c.produto_id = j.produto_id and c.dia = g.dia::date
     group by j.produto_id, g.dia
  ),
  est as (
    select s.produto_id, sum(s.q) as total, avg(s.q) as media,
           coalesce(stddev_samp(s.q), 0) as desvio
      from serie s group by s.produto_id
  ),
  receber as (
    select pi.produto_id, sum(greatest(pi.quantidade_base - pi.qtd_recebida_base, 0)) as q
      from public.pedido_itens pi join public.pedidos pe on pe.id = pi.pedido_id
     where pe.status in ('aberto','parcial') group by pi.produto_id
  ),
  lt as (
    select pi.produto_id,
           (min(m.data_hora at time zone 'America/Sao_Paulo')::date - pe.data_pedido) as dias
      from public.pedido_itens pi
      join public.pedidos pe on pe.id = pi.pedido_id
      join public.movimentos m on m.pedido_item_id = pi.id and m.tipo = 'entrada'
     where pe.data_pedido >= public._hoje() - 365
     group by pi.id, pi.produto_id, pe.data_pedido
  ),
  ltp as (
    select l.produto_id, avg(l.dias) as media, coalesce(stddev_samp(l.dias), 0) as desvio, count(*) as n
      from lt l group by l.produto_id
  ),
  ult as (
    select m.produto_id, max(m.data_hora) as d from public.movimentos m
     where m.tipo in ('saida_receita','saida_avulsa','saida_almox','consumo') group by m.produto_id
  )
  select p.id, coalesce(j.n, 0)::int, coalesce(e.total, 0), coalesce(e.media, 0), coalesce(e.desvio, 0),
         coalesce(r.q, 0), l.media, l.desvio, coalesce(l.n, 0)::int, u.d
    from public.produtos p
    left join jan j on j.produto_id = p.id
    left join est e on e.produto_id = p.id
    left join receber r on r.produto_id = p.id
    left join ltp l on l.produto_id = p.id
    left join ult u on u.produto_id = p.id;
end $function$;
revoke execute on function public.estatisticas_estoque(integer) from public, anon;
grant execute on function public.estatisticas_estoque(integer) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.50.0', 'Consumo médio, desvio e dias de histórico contados a partir da entrada de cada produto (decisão 008)'
 where not exists (select 1 from public.versao_banco where versao = '2.50.0');

-- CONFERÊNCIA
select 'Consumo médio por produto' as item,
       case when pg_get_functiondef('public.estatisticas_estoque(integer)'::regprocedure) like '%prim as (%'
             and pg_get_functiondef('public.estatisticas_estoque(integer)'::regprocedure) not like '%v_dias%' then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Só com login (anon não executa)',
       case when has_function_privilege('anon', 'public.estatisticas_estoque(integer)', 'execute')
              or not has_function_privilege('authenticated', 'public.estatisticas_estoque(integer)', 'execute') then 'ATENÇÃO' else 'OK' end
union all
select 'Confere o usuário e o acesso por dentro',
       case when pg_get_functiondef('public.estatisticas_estoque(integer)'::regprocedure) like '%usuario_ativo()%'
             and pg_get_functiondef('public.estatisticas_estoque(integer)'::regprocedure) like '%acesso_amplo()%' then 'OK' else 'ATENÇÃO' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.50.0') then 'OK (2.50.0)' else 'ATENÇÃO' end;
