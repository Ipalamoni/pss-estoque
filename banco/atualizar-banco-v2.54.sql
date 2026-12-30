-- =====================================================================
-- Artas · v2.54 · PREÇO MUITO DIFERENTE DO ÚLTIMO CUSTO NO RECEBIMENTO (dono, 30/12/2026)
-- Se o preço por unidade variar mais que o limite (parâmetro alerta_custo_pct, 10%) em relação ao último custo de entrada,
-- a tela pergunta e o banco só grava com a confirmação de quem recebe (fica em recebimentos.custo_conferido).
-- Produto sem custo anterior: pede para conferir a primeira entrada. Idempotente. Conferência no fim.
-- =====================================================================
alter table public.recebimentos add column if not exists custo_conferido text;
comment on column public.recebimentos.custo_conferido is 'v2.54: preços fora do normal que quem recebeu conferiu com a nota e confirmou';

insert into public.parametros (chave, valor, descricao)
select 'alerta_custo_pct', '10', 'Recebimento: avisar quando o preço variar mais que este % do último custo'
 where not exists (select 1 from public.parametros where chave = 'alerta_custo_pct');

-- Recebe o MESMO pacote do registrar_recebimento e devolve só os itens com preço fora do normal (não grava nada)
create or replace function public.conferir_custos_recebimento(p jsonb)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  it jsonb; v_prod public.produtos; v_pi public.pedido_itens; v_fator numeric; v_fpi numeric; v_qbase numeric; v_custo numeric; v_nota numeric;
  v_ult numeric; v_data timestamptz; v_ref numeric; v_pct numeric; v_lim numeric; v_i int := -1; v_res jsonb := '[]'::jsonb; v_dif text;
begin
  perform public._exigir('recebimento');
  v_lim := case when public._param('alerta_custo_pct') ~ '^[0-9]{1,4}([.,][0-9]{1,2})?$' then replace(public._param('alerta_custo_pct'), ',', '.')::numeric else 10 end;
  for it in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    v_i := v_i + 1; v_custo := null; v_ult := null; v_data := null;
    select * into v_prod from public.produtos where id = (it->>'produto_id')::bigint;
    if not found or not v_prod.controla_estoque then continue; end if;
    v_fator := public._fator(v_prod.id, it->>'unidade');
    v_qbase := coalesce((it->>'quantidade')::numeric, 0) * v_fator;
    if not (v_qbase > 0) then continue; end if;
    v_nota := coalesce(it->>'preco_nota', it->>'custo_unitario')::numeric / v_fator;
    if it->>'pedido_item_id' is not null then   -- mesma conta do registrar_recebimento
      select * into v_pi from public.pedido_itens where id = (it->>'pedido_item_id')::bigint and pedido_id = (p->>'pedido_id')::bigint;
      if not found then continue; end if;
      v_custo := case when v_pi.quantidade_base > 0 then v_pi.valor_total / v_pi.quantidade_base end;
      v_fpi := public._fator(v_pi.produto_id, v_pi.unidade);
      if it->>'preco_nota' is not null and abs(v_nota * v_fpi - v_pi.preco_unitario) >= 0.005 then v_custo := v_nota; end if;
    else
      v_custo := v_nota;
    end if;
    if v_custo is null or not (v_custo > 0) then continue; end if;   -- sem preço: a entrada usa o custo médio
    -- última entrada com custo (a que foi zerada por correção não conta)
    select m.custo_unitario, m.data_hora into v_ult, v_data from public.movimentos m
     where m.produto_id = v_prod.id and m.tipo in ('entrada','implantacao') and m.custo_unitario > 0 and m.quantidade > 0
       and m.quantidade + coalesce((select sum(c.quantidade) from public.movimentos c where c.corrige_id = m.id), 0) > 0
     order by m.data_hora desc, m.id desc limit 1;
    v_ref := coalesce(v_ult, nullif(v_prod.custo_medio, 0));
    v_pct := case when v_ref > 0 then (v_custo - v_ref) / v_ref * 100 end;
    if v_pct is not null and abs(v_pct) <= v_lim + 0.0001 then continue; end if;
    v_dif := case when v_pct is null then 'primeira entrada com preço'
                  else format('%s%% %s do %s', public._fmt(round(abs(v_pct))), case when v_pct > 0 then 'acima' else 'abaixo' end, case when v_ult is null then 'custo médio' else 'último custo' end) end;
    v_res := v_res || jsonb_build_object('indice', v_i, 'produto_id', v_prod.id, 'custo', round(v_custo, 6), 'ultimo', v_ult, 'ultima_data', v_data,
      'medio', nullif(v_prod.custo_medio, 0), 'pct', round(v_pct, 1), 'resumo',
      format('%s · %s: PREÇO CONFERIDO COM A NOTA — R$ %s por %s, %s%s', v_prod.codigo, v_prod.descricao, public._fmt(round(v_custo, 4)), v_prod.unidade_estoque, v_dif,
        case when v_ref > 0 then format(' (R$ %s)', public._fmt(round(v_ref, 4))) else '' end));
  end loop;
  return v_res;
end $$;
revoke execute on function public.conferir_custos_recebimento(jsonb) from public, anon;
grant execute on function public.conferir_custos_recebimento(jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.registrar_recebimento(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_ped public.pedidos; v_pi public.pedido_itens; v_prod public.produtos; v_rec bigint; it jsonb;
  v_qbase numeric; v_custo numeric; v_fator numeric; v_fpi numeric; v_pend numeric; v_base_ped numeric;
  v_preco_base numeric; v_n int := 0; v_det text[] := '{}'; v_ids bigint[] := '{}'; r record;
  v_pedido bigint := (p->>'pedido_id')::bigint;
  v_encerrar boolean := coalesce((p->>'encerrar_pendente')::boolean, false);
  v_custos jsonb; v_custo_txt text;
begin
  perform public._exigir('recebimento');
  if v_pedido is not null then
    select * into v_ped from public.pedidos where id = v_pedido for update;
    if not found then raise exception 'Pedido não encontrado.'; end if;
    if v_ped.status not in ('aberto','parcial') then
      raise exception 'Pedido PC-% está % e não aceita recebimento.', lpad(v_pedido::text,6,'0'), v_ped.status;
    end if;
  end if;

  -- v2.42 (R10): nota fiscal obrigatória; sem nota, só com o motivo
  if public._texto(p,'nota_fiscal') is null and coalesce(length(public._texto(p,'motivo_sem_nota')), 0) < 5 then
    raise exception 'Informe o número da nota fiscal ou, se veio sem nota, escreva o motivo.';
  end if;
  if length(public._texto(p,'nota_fiscal')) > 60 then raise exception 'Número da nota fiscal muito longo.'; end if;
  -- v2.54 (dono, 30/12): preço muito diferente do último custo = quem recebe confere com a nota e confirma antes de gravar
  v_custos := public.conferir_custos_recebimento(p);
  if jsonb_array_length(v_custos) > 0 then
    select string_agg(c->>'resumo', E'\n') into v_custo_txt from jsonb_array_elements(v_custos) c;
    if not coalesce((p->>'custos_conferidos')::boolean, false) then
      raise exception 'Confira o preço com a nota antes de gravar: %', v_custo_txt;
    end if;
  end if;
  insert into public.recebimentos (pedido_id, fornecedor_id, nota_fiscal, observacao, usuario_id, comprador_avisado, motivo_sem_nota, custo_conferido)
  values (v_pedido, coalesce(v_ped.fornecedor_id, (p->>'fornecedor_id')::bigint),
          public._texto(p,'nota_fiscal'), public._texto(p,'observacao'), auth.uid(),
          coalesce((p->>'comprador_avisado')::boolean, false),
          case when public._texto(p,'nota_fiscal') is null then left(public._texto(p,'motivo_sem_nota'), 500) end, v_custo_txt)
  returning id into v_rec;

  for it in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    if coalesce((it->>'quantidade')::numeric, 0) < 0 then
      raise exception 'Quantidade recebida não pode ser negativa.';
    end if;
    select * into v_prod from public.produtos where id = (it->>'produto_id')::bigint;
    v_fator := public._fator(v_prod.id, it->>'unidade');
    v_qbase := coalesce((it->>'quantidade')::numeric, 0) * v_fator;
    v_custo := null;
    if it->>'pedido_item_id' is not null then
      select * into v_pi from public.pedido_itens
       where id = (it->>'pedido_item_id')::bigint and pedido_id = v_pedido for update;
      if not found then raise exception 'Item não pertence ao pedido.'; end if;
      v_ids := v_ids || v_pi.id;
      v_fpi := public._fator(v_pi.produto_id, v_pi.unidade);
      v_pend := greatest(v_pi.quantidade_base - v_pi.qtd_recebida_base, 0);
      if v_qbase > v_pend + 0.0001 then
        v_det := v_det || format('%s: veio A MAIS — pedido %s %s, recebido no total %s %s (+%s)', v_prod.descricao,
          public._fmt(v_pi.quantidade), public._un(v_pi.unidade, v_pi.quantidade),
          public._fmt((v_pi.qtd_recebida_base + v_qbase) / v_fpi), public._un(v_pi.unidade, (v_pi.qtd_recebida_base + v_qbase) / v_fpi),
          public._fmt((v_pi.qtd_recebida_base + v_qbase - v_pi.quantidade_base) / v_fpi));
      elsif v_qbase < v_pend - 0.0001 and v_encerrar then
        v_det := v_det || format('%s: veio A MENOS — pedido %s %s, recebido no total %s %s (−%s); o restante não virá', v_prod.descricao,
          public._fmt(v_pi.quantidade), public._un(v_pi.unidade, v_pi.quantidade),
          public._fmt((v_pi.qtd_recebida_base + v_qbase) / v_fpi), public._un(v_pi.unidade, (v_pi.qtd_recebida_base + v_qbase) / v_fpi),
          public._fmt((v_pi.quantidade_base - v_pi.qtd_recebida_base - v_qbase) / v_fpi));
      end if;
      v_base_ped := case when v_pi.quantidade_base > 0 then v_pi.valor_total / v_pi.quantidade_base end;
      v_custo := v_base_ped;
      if (it->>'preco_nota') is not null then
        v_preco_base := (it->>'preco_nota')::numeric / v_fator;
        if abs(v_preco_base * v_fpi - v_pi.preco_unitario) >= 0.005 then
          v_det := v_det || format('%s: PREÇO diferente — pedido R$ %s por %s, nota R$ %s por %s', v_prod.descricao,
            public._fmt2(v_pi.preco_unitario), v_pi.unidade, public._fmt2(v_preco_base * v_fpi), v_pi.unidade);
          v_custo := v_preco_base;
        end if;
      end if;
      if v_qbase = 0 then continue; end if;
      update public.pedido_itens set qtd_recebida_base = qtd_recebida_base + v_qbase where id = v_pi.id;
    else
      if v_qbase = 0 then continue; end if;
      if v_pedido is not null then
        v_det := v_det || format('%s: item FORA do pedido (%s %s)', v_prod.descricao, public._fmt((it->>'quantidade')::numeric),
          public._un(it->>'unidade', (it->>'quantidade')::numeric));
      end if;
      if coalesce(it->>'preco_nota', it->>'custo_unitario') is not null then
        v_custo := coalesce(it->>'preco_nota', it->>'custo_unitario')::numeric / v_fator;
      end if;
    end if;
    if (it->>'qtd2') is not null and (it->>'qtd2')::numeric < 0 then raise exception 'Nº de % não pode ser negativo.', coalesce(v_prod.unidade2,'volumes'); end if;
    perform public._movimentar(v_prod.id, 'entrada', v_qbase, v_custo,
      jsonb_build_object('recebimento_id', v_rec, 'pedido_item_id', (it->>'pedido_item_id')::bigint,
                         'qtd_informada', (it->>'quantidade')::numeric, 'unidade_informada', it->>'unidade',
                         'observacao', it->>'observacao', 'local_id', (it->>'local_id')::bigint,
                         'qtd2', (it->>'qtd2')::numeric));
    v_n := v_n + 1;
  end loop;

  if v_n = 0 then raise exception 'Nenhuma quantidade recebida foi informada.'; end if;

  if v_pedido is null then
    select array_agg(format('%s: %s %s', pr.descricao, public._fmt(m.qtd_informada), public._un(m.unidade_informada, m.qtd_informada)) order by m.id)
      into v_det from public.movimentos m join public.produtos pr on pr.id = m.produto_id where m.recebimento_id = v_rec;
    v_det := array['Recebido SEM PEDIDO de compra — ' || coalesce(array_to_string(v_det, '; '), 'itens sem controle de estoque')];
  end if;

  if v_pedido is not null then
    if v_encerrar then
      for r in select pi.*, pr.descricao from public.pedido_itens pi join public.produtos pr on pr.id = pi.produto_id
                where pi.pedido_id = v_pedido and not (pi.id = any(v_ids))
                  and pi.qtd_recebida_base < pi.quantidade_base - 0.0001 loop
        v_det := v_det || format('%s: NÃO VEIO — faltam %s %s; o restante não virá', r.descricao,
          public._fmt((r.quantidade_base - r.qtd_recebida_base) / public._fator(r.produto_id, r.unidade)),
          public._un(r.unidade, (r.quantidade_base - r.qtd_recebida_base) / public._fator(r.produto_id, r.unidade)));
      end loop;
    end if;
    if v_encerrar and exists (select 1 from public.pedido_itens where pedido_id = v_pedido
                              and qtd_recebida_base < quantidade_base - 0.0001) then
      update public.pedidos set status = 'encerrado',
             motivo_cancelamento = 'Encerrado no recebimento: entrega menor que o pedido (o restante não virá).'
       where id = v_pedido;
    else
      perform public._atualizar_status_pedido(v_pedido);
    end if;
  end if;

  if coalesce(array_length(v_det, 1), 0) > 0 then
    -- v2.48 (dono, 17/12): sem pedido ou com divergência, quem recebe CONFIRMA que avisou o comprador (nada automático)
    if not coalesce((p->>'comprador_avisado')::boolean, false) then
      raise exception 'Você avisou o comprador? Se sim, clique na opção "Avisei o comprador e ele autorizou receber".';
    end if;
    if public._texto(p,'observacao') is null then
      raise exception 'Recebimento com divergência: escreva a ressalva (o que aconteceu e com quem foi combinado).';
    end if;
    update public.recebimentos set divergencia = true, divergencia_detalhe = concat_ws(E'\n', array_to_string(v_det, E'\n'), v_custo_txt) where id = v_rec;
  end if;
  -- v2.48 (dono, 17/12): veio SEM NOTA FISCAL ("Informar compras") = aviso para o comprador dar ciência, mesmo com
  -- pedido, fornecedor e produto certinhos. Não exige ressalva (o motivo já é obrigatório).
  if public._texto(p,'nota_fiscal') is null then
    update public.recebimentos set divergencia = true,
           divergencia_detalhe = concat_ws(E'\n', divergencia_detalhe,
             'SEM NOTA FISCAL: o almoxarifado não soube informar o número da nota. Cheque com o fornecedor. Motivo informado: '
             || coalesce(motivo_sem_nota, '-'))
     where id = v_rec;
  end if;
  return v_rec;
end $function$;
revoke execute on function public.registrar_recebimento(jsonb) from public, anon;
grant execute on function public.registrar_recebimento(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.54.0', 'Recebimento: preço muito diferente do último custo pede conferência antes de gravar'
 where not exists (select 1 from public.versao_banco where versao = '2.54.0');

-- CONFERÊNCIA
select 'Coluna do preço conferido' as item, case when exists (select 1 from information_schema.columns where table_schema='public' and table_name='recebimentos' and column_name='custo_conferido') then 'OK' else 'ATENÇÃO' end as resultado
union all select 'Limite do aviso', case when public._param('alerta_custo_pct') is not null then 'OK (' || public._param('alerta_custo_pct') || '%)' else 'ATENÇÃO' end
union all select 'Recebimento exige a conferência', case when position('custos_conferidos' in pg_get_functiondef('public.registrar_recebimento(jsonb)'::regprocedure)) > 0 then 'OK' else 'ATENÇÃO' end
union all select 'Sem login não acessa', case when has_function_privilege('anon','public.conferir_custos_recebimento(jsonb)','execute') or has_function_privilege('anon','public.registrar_recebimento(jsonb)','execute') then 'ATENÇÃO' else 'OK' end
union all select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.54.0') then 'OK (2.54.0)' else 'ATENÇÃO' end;
