-- =====================================================================
-- Artas · atualização do banco v2.52 (29/12/2026) · requisição atendida em parte NÃO fica pendente
-- Pedido do dono: quando o almoxarifado envia menos (ou mais) do que foi pedido (ex.: bobinas com peso fechado,
-- pediu 10 kg e foram 8), a requisição vai para ATENDIDA, junto com as outras, e sai da lista "Pedidas em aberto".
-- Para consultar, o Histórico mostra pedido · enviado · recebido de cada item e a etiqueta "Atendida (parcial)".
-- Regra nova: qualquer quantidade separada/enviada = atendida; nada enviado (ou separação cancelada) = pendente.
-- Requisições que estavam 'parcial' passam a 'atendida'. Idempotente. Conferência no fim.
-- =====================================================================
create or replace function public._situacao_requisicao(p_id bigint)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_alg int; v_sit text;
begin
  select situacao into v_sit from public.requisicoes where id = p_id;
  if v_sit in ('encerrada','cancelada') then return; end if;
  select count(*) filter (where atendido > 0) into v_alg from public.requisicao_itens where requisicao_id = p_id;
  update public.requisicoes set situacao = case when v_alg > 0 then 'atendida' else 'pendente' end
   where id = p_id and situacao is distinct from case when v_alg > 0 then 'atendida' else 'pendente' end;
end $$;
revoke execute on function public._situacao_requisicao(bigint) from public, anon, authenticated;

-- as que ficaram "atendida em parte" pela regra antiga
update public.requisicoes set situacao = 'atendida' where situacao = 'parcial';

insert into public.versao_banco (versao, descricao)
select '2.52.0', 'Requisição atendida em parte vai para atendida (não fica pendente)'
 where not exists (select 1 from public.versao_banco where versao = '2.52.0');

-- CONFERÊNCIA
select 'Nenhuma requisição parcial' as item, case when not exists (select 1 from public.requisicoes where situacao = 'parcial') then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Regra nova (atendida com qualquer envio)', case when position('''parcial''' in pg_get_functiondef('public._situacao_requisicao(bigint)'::regprocedure)) = 0 then 'OK' else 'ATENÇÃO' end
union all
select 'Função interna (ninguém chama de fora)', case when has_function_privilege('authenticated', 'public._situacao_requisicao(bigint)', 'execute')
         or has_function_privilege('anon', 'public._situacao_requisicao(bigint)', 'execute') then 'ATENÇÃO' else 'OK' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.52.0') then 'OK (2.52.0)' else 'ATENÇÃO' end;
