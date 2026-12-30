-- =====================================================================
-- Artas · v2.56 · KARDEX: CUSTO MÉDIO DEPOIS DE CADA LANÇAMENTO (dono, 30/12/2026)
-- Só leitura: refaz o extrato do produto na ordem em que aconteceu, com a MESMA conta do _movimentar, e devolve o custo
-- médio antes e depois de cada linha do período. Se a conta não fechar com o custo médio de hoje, a linha volta vazia
-- (nunca um número errado). Quem não vê R$ nas telas também não recebe daqui. Idempotente. Conferência no fim.
-- =====================================================================
create or replace function public.kardex_custo_medio(p_desde timestamptz, p_ate timestamptz, p_produto bigint default null)
returns table (movimento_id bigint, medio_antes numeric, medio_depois numeric)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v record; m record; a numeric; d numeric; ids bigint[]; ant numeric[]; dep numeric[]; ok boolean;
begin
  if not exists (select 1 from public.perfis pf where pf.user_id = auth.uid() and pf.ativo and not (pf.papeis <@ array['pesagem', 'padeiro', 'almoxarifado', 'recebimento']::text[])) then
    raise exception 'Seu usuário não tem permissão para ver custos.';
  end if;
  if p_desde is null or p_ate is null or p_ate < p_desde then raise exception 'Informe o período.'; end if;
  for v in select p.id, p.custo_medio from public.produtos p
            where (p_produto is null or p.id = p_produto)
              and exists (select 1 from public.movimentos x where x.produto_id = p.id and x.data_hora >= p_desde and x.data_hora < p_ate) loop
    d := 0; ids := '{}'; ant := '{}'; dep := '{}';
    for m in select x.id, x.tipo, x.quantidade, x.custo_unitario, x.saldo_apos, x.data_hora from public.movimentos x where x.produto_id = v.id order by x.id loop
      a := d;
      -- custo próprio (diferente do médio) = o lançamento mexe no custo médio; transferência nunca mexe
      if m.tipo <> 'transferencia' and abs(m.custo_unitario - d) >= 0.000001 then
        d := public._medio_apos(m.saldo_apos - m.quantidade, d, m.quantidade, m.custo_unitario);
      end if;
      if m.data_hora >= p_desde and m.data_hora < p_ate then ids := ids || m.id; ant := ant || a; dep := dep || d; end if;
    end loop;
    ok := abs(d - v.custo_medio) <= greatest(0.0001, v.custo_medio * 0.0001);   -- prova: termina no custo médio de hoje
    return query select u.i, case when ok then u.x end, case when ok then u.y end from unnest(ids, ant, dep) as u(i, x, y);
  end loop;
end $$;
revoke execute on function public.kardex_custo_medio(timestamptz, timestamptz, bigint) from public, anon;
grant execute on function public.kardex_custo_medio(timestamptz, timestamptz, bigint) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.56.0', 'Kardex: custo médio depois de cada lançamento (só leitura)'
 where not exists (select 1 from public.versao_banco where versao = '2.56.0');

-- CONFERÊNCIA
select 'Sem login não acessa' as item, case when has_function_privilege('anon','public.kardex_custo_medio(timestamptz,timestamptz,bigint)','execute') then 'ATENÇÃO' else 'OK' end as resultado
union all select 'Só leitura', case when (select provolatile from pg_proc where oid='public.kardex_custo_medio(timestamptz,timestamptz,bigint)'::regprocedure) = 's' then 'OK' else 'ATENÇÃO' end
union all select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.56.0') then 'OK (2.56.0)' else 'ATENÇÃO' end;
