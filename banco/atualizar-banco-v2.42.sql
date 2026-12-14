-- =====================================================================
-- Artas · atualização do banco v2.42 · DECISÕES DA HOMOLOGAÇÃO (questionário do dono, 09/12/2026) · idempotente
--  R1  Pedido: o preço do item fica travado depois que a mercadoria foi recebida.
--  R2  Pedido: a data do pedido não muda depois de emitido; mudar a previsão de entrega pede o motivo (fica no pedido).
--  R3  Pedido: depois que o financeiro lançou no contas a pagar, só o financeiro (ou o administrador) muda a data de pagamento.
--  R5  Inventário: todo ajuste registra quem fez e uma observação; ajuste acima de R$ 5.000,00 (parâmetro
--      inventario_limite_aprovacao) fica ESPERANDO o OK do comprador e só mexe no estoque depois do OK.
--  R9  Diretoria só consulta: não muda mais a ordem da simulação do faturamento.
--  R10 Recebimento: nota fiscal obrigatória; sem nota, só com o motivo.
--  R12 Pedido: data do pedido não pode ser depois de hoje; preço zero só em item marcado como bonificação.
--  R15 Pesagem acima do programado: avisa e pede o motivo (fica registrado na pesagem).
--  R20 Requisição só de embalagem por enquanto (parâmetro requisicao_categorias).
--  X1  Grafia "Masseira" nos nomes que aparecem nas telas (locais, masseiras, usuário do tablet, mensagens).
-- Nenhum dado é apagado. Os nomes técnicos (tabela maceiras, tipo de local 'maceiras', login do tablet) não mudam.
-- =====================================================================

-- 0. COLUNAS NOVAS
alter table public.pedidos add column if not exists entrega_obs text;
comment on column public.pedidos.entrega_obs is 'v2.42 (R2): histórico das mudanças da previsão de entrega, com o motivo';
alter table public.pedido_itens add column if not exists bonificacao boolean not null default false;
comment on column public.pedido_itens.bonificacao is 'v2.42 (R12): item de bonificação (sem preço)';
alter table public.recebimentos add column if not exists motivo_sem_nota text;
comment on column public.recebimentos.motivo_sem_nota is 'v2.42 (R10): por que a mercadoria entrou sem nota fiscal';
alter table public.inventario_itens add column if not exists local_id bigint references public.locais(id);
alter table public.inventario_itens add column if not exists qtd_informada numeric;
alter table public.inventario_itens add column if not exists unidade_informada text;
alter table public.inventario_itens add column if not exists valor_ajuste numeric;
alter table public.inventario_itens add column if not exists situacao text not null default 'aplicado';
alter table public.inventario_itens add column if not exists aprovado_por uuid;
alter table public.inventario_itens add column if not exists aprovado_em timestamptz;
alter table public.inventario_itens add column if not exists aprovado_obs text;
alter table public.inventario_itens drop constraint if exists inventario_itens_situacao_check;
alter table public.inventario_itens add constraint inventario_itens_situacao_check
  check (situacao in ('sem_diferenca','aplicado','aguardando','aprovado','recusado'));
comment on column public.inventario_itens.situacao is 'v2.42 (R5): aplicado = estoque ajustado na hora; aguardando = espera o OK do comprador (acima do limite); aprovado/recusado = decisão do comprador';
-- o item do inventário continua protegido (não se altera nem se apaga); a ÚNICA mudança aceita é a decisão do
-- comprador num ajuste que está esperando o OK (situação, quem, quando e o comentário)
create or replace function public._inventario_item_protegido()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'UPDATE' and old.situacao = 'aguardando' and new.situacao in ('aprovado','recusado')
     and (new.id, new.inventario_id, new.produto_id, new.saldo_sistema, new.contado, new.diferenca, new.motivo, new.observacao,
          new.local_id, new.qtd_informada, new.unidade_informada, new.valor_ajuste)
         is not distinct from
         (old.id, old.inventario_id, old.produto_id, old.saldo_sistema, old.contado, old.diferenca, old.motivo, old.observacao,
          old.local_id, old.qtd_informada, old.unidade_informada, old.valor_ajuste) then
    return new;
  end if;
  raise exception 'Registro protegido: % não pode ser alterado nem apagado. Use uma correção.', tg_table_name;
end $$;
revoke execute on function public._inventario_item_protegido() from public, anon, authenticated;
drop trigger if exists protege on public.inventario_itens;
create trigger protege before update or delete on public.inventario_itens
  for each row execute function public._inventario_item_protegido();
create index if not exists inventario_itens_aguardando on public.inventario_itens (inventario_id) where situacao = 'aguardando';

-- parâmetros novos (o administrador muda em Configurações)
insert into public.parametros (chave, valor, descricao) values
  ('inventario_limite_aprovacao', '5000', 'Ajuste de inventário acima deste valor (R$) espera o OK do comprador'),
  ('requisicao_categorias', 'embalagem', 'Categorias que podem ser requisitadas (separe por vírgula; ex.: embalagem)')
on conflict (chave) do nothing;

-- 1. PERMISSÕES: diretoria só consulta (R9) · OK do ajuste de estoque grande é do comprador (R5)
CREATE OR REPLACE FUNCTION public.pode(p_acao text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce(public.meus_papeis() && (case p_acao
    when 'cadastro_produto'    then array['admin','comprador']
    when 'cadastro_fornecedor' then array['admin','comprador']
    when 'ficha_tecnica'       then array['admin','engenharia']
    when 'pedido'              then array['admin','comprador']
    when 'recebimento'         then array['admin','almoxarifado','recebimento']
    when 'saida_receita'       then array['admin','pesagem','almoxarifado']
    when 'saida_avulsa'        then array['admin','pesagem','almoxarifado','padeiro','engenharia','gestor_producao']
    when 'saida_almox'         then array['admin','almoxarifado','recebimento']
    when 'inventario'          then array['admin','almoxarifado','recebimento']
    when 'corrigir'            then array['admin','almoxarifado']
    when 'implantacao'         then array['admin']
    when 'contagem_inicial'    then array['admin','almoxarifado']
    when 'usuarios'            then array['admin']
    when 'parametros'          then array['admin']
    when 'auditoria'           then array['admin','diretoria']
    when 'importacao'          then array['admin']
    when 'programacao'         then array['admin','engenharia','gestor_producao']
    when 'financeiro'          then array['admin','financeiro']
    when 'data_pagamento'      then array['admin','comprador','financeiro']
    when 'previsao_producao'   then array['admin','engenharia','diretoria','financeiro','faturamento','gestor_producao']
    when 'custos'              then array['admin','diretoria']
    when 'requisicao'          then array['admin','engenharia','gestor_producao']
    when 'producao_config'     then array['admin','engenharia','gestor_producao']
    when 'batelada'            then array['admin','padeiro','engenharia','gestor_producao']
    when 'finalizar_batelada'  then array['admin','engenharia','gestor_producao']
    when 'consumo'             then array['admin','engenharia','almoxarifado','padeiro','pesagem','gestor_producao']
    when 'locais'              then array['admin']
    when 'frota'               then array['admin','frota']
    when 'pedidos_erp'         then array['admin']   -- v2.25: só o administrador enquanto o módulo Previsão é construído
    when 'integracao_erp'      then array['admin','integracao']
    when 'produto_comercial'   then array['admin','engenharia']                     -- v2.27: cadastrar/editar
    when 'produto_comercial_ver' then array['admin','engenharia','gestor_producao']   -- v2.27: ver
    when 'faturamento'         then array['admin','diretoria','gestor_producao','engenharia','faturamento']   -- v2.33: ver o módulo
    when 'faturamento_ordem'   then array['admin','gestor_producao','engenharia','faturamento']   -- v2.42: diretoria só consulta (R9)
    when 'aprovar_ajuste'      then array['admin','comprador']   -- v2.42: OK do comprador no ajuste de estoque acima do limite (R5)
    else array[]::text[] end)::text[], false)
$function$
;
revoke execute on function public.pode(text) from public, anon;
grant execute on function public.pode(text) to authenticated;

-- 2. PEDIDO DE COMPRA: preço travado depois do recebimento (R1); data do pedido travada e motivo ao mudar a previsão
--    de entrega (R2); data de pagamento lançada só pelo financeiro (R3); sem data futura e preço zero só como bonificação (R12)
CREATE OR REPLACE FUNCTION public.salvar_pedido(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_status text; it jsonb; v_pi public.pedido_itens;
        v_ids bigint[] := '{}'; v_base numeric; v_qtd numeric; v_preco numeric;
        v_ped public.pedidos; v_bonif boolean; v_motivo text := public._texto(p,'motivo_entrega');
begin
  perform public._exigir('pedido');
  if (p->>'fornecedor_id') is null then raise exception 'Escolha o fornecedor.'; end if;
  if (p->>'data_pedido') is null then raise exception 'Informe a data do pedido.'; end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) = 0 then
    raise exception 'O pedido precisa de pelo menos 1 item.';
  end if;
  if (p->>'previsao_entrega') is not null and (p->>'previsao_entrega')::date < (p->>'data_pedido')::date then
    raise exception 'A previsão de entrega não pode ser antes da data do pedido.';
  end if;
  -- v2.42 (R12): data do pedido no futuro não existe (o pedido é emitido hoje ou já foi emitido)
  if (p->>'data_pedido')::date > public._hoje() then
    raise exception 'A data do pedido não pode ser depois de hoje (%). Use a previsão de entrega para datas futuras.', to_char(public._hoje(), 'DD/MM/YYYY');
  end if;
  if (p->>'previsao_pagamento') is null then raise exception 'Informe a previsão de pagamento (o financeiro usa para o contas a pagar).'; end if;
  if (p->>'previsao_pagamento')::date < (p->>'data_pedido')::date then
    raise exception 'A previsão de pagamento não pode ser antes da data do pedido.';
  end if;

  if v_id is null then
    insert into public.pedidos (fornecedor_id, data_pedido, previsao_entrega, previsao_pagamento, condicao_pagamento,
                                observacao, comprador_id)
    values ((p->>'fornecedor_id')::bigint, (p->>'data_pedido')::date, (p->>'previsao_entrega')::date, (p->>'previsao_pagamento')::date,
            public._texto(p,'condicao_pagamento'), public._texto(p,'observacao'), auth.uid())
    returning id into v_id;
  else
    select * into v_ped from public.pedidos where id = v_id for update;
    if not found then raise exception 'Pedido não encontrado.'; end if;
    v_status := v_ped.status;
    if v_status not in ('aberto','parcial') then
      raise exception 'Pedido % está % e não pode ser alterado.', v_id, v_status;
    end if;
    -- v2.42 (R2): a data do pedido não muda depois de emitido
    if (p->>'data_pedido')::date <> v_ped.data_pedido then
      raise exception 'A data do pedido não pode ser alterada (emitido em %). Se precisar, cancele e use "Copiar pedido".', to_char(v_ped.data_pedido, 'DD/MM/YYYY');
    end if;
    -- v2.42 (R2): mudar a previsão de entrega pede o motivo (fica registrado no pedido)
    if (p->>'previsao_entrega')::date is distinct from v_ped.previsao_entrega then
      if v_motivo is null then raise exception 'Informe o motivo da mudança da previsão de entrega.'; end if;
      update public.pedidos set entrega_obs = left(concat_ws(' | ', entrega_obs, to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI') || ' entrega '
        || coalesce(to_char(v_ped.previsao_entrega, 'DD/MM/YYYY'), '—') || ' → ' || coalesce(to_char((p->>'previsao_entrega')::date, 'DD/MM/YYYY'), '—') || ': ' || v_motivo), 2000)
      where id = v_id;
    end if;
    -- v2.42 (R3): depois que o financeiro lançou, só o financeiro (ou o administrador) muda a data de pagamento
    if (p->>'previsao_pagamento')::date is distinct from v_ped.previsao_pagamento and v_ped.fin_lancado
       and not (public.meus_papeis() && array['admin','financeiro']) then
      raise exception 'O financeiro já lançou este pedido no contas a pagar: só o financeiro muda a data de pagamento.';
    end if;
    update public.pedidos set fornecedor_id = (p->>'fornecedor_id')::bigint,
      data_pedido = (p->>'data_pedido')::date, previsao_entrega = (p->>'previsao_entrega')::date,
      previsao_pagamento = (p->>'previsao_pagamento')::date,
      condicao_pagamento = public._texto(p,'condicao_pagamento'), observacao = public._texto(p,'observacao'),
      atualizado_em = now(), atualizado_por = auth.uid()
    where id = v_id;
  end if;

  -- ids de itens existentes que continuam no pedido
  select coalesce(array_agg((x->>'id')::bigint), '{}') into v_ids
    from jsonb_array_elements(p->'itens') x where x->>'id' is not null;

  -- itens removidos (só se nada foi recebido deles)
  if exists (select 1 from public.pedido_itens where pedido_id = v_id
             and not (id = any(v_ids)) and qtd_recebida_base > 0) then
    raise exception 'Não é possível remover um item que já teve recebimento.';
  end if;
  delete from public.pedido_itens where pedido_id = v_id and not (id = any(v_ids));

  for it in select * from jsonb_array_elements(p->'itens') loop
    v_qtd := (it->>'quantidade')::numeric;
    v_preco := coalesce((it->>'preco_unitario')::numeric, 0);
    if coalesce(v_qtd, 0) <= 0 then raise exception 'Quantidade do item precisa ser maior que zero.'; end if;
    if v_preco < 0 then raise exception 'Preço não pode ser negativo.'; end if;
    -- v2.42 (R12): preço zero só quando o item é bonificação (e bonificação não tem preço)
    v_bonif := coalesce((it->>'bonificacao')::boolean, false);
    if v_preco = 0 and not v_bonif then
      raise exception 'Item sem preço: informe o preço ou marque o item como bonificação.';
    end if;
    if v_bonif then v_preco := 0; end if;
    v_base := v_qtd * public._fator((it->>'produto_id')::bigint, it->>'unidade');
    if it->>'id' is null then
      insert into public.pedido_itens (pedido_id, produto_id, quantidade, unidade, quantidade_base,
                                       preco_unitario, valor_total, bonificacao)
      values (v_id, (it->>'produto_id')::bigint, v_qtd, it->>'unidade', v_base, v_preco, round(v_qtd * v_preco, 2), v_bonif);
    else
      select * into v_pi from public.pedido_itens where id = (it->>'id')::bigint and pedido_id = v_id;
      if not found then raise exception 'Item % não pertence ao pedido.', it->>'id'; end if;
      if v_pi.qtd_recebida_base > 0 and v_pi.produto_id <> (it->>'produto_id')::bigint then
        raise exception 'Não é possível trocar o produto de um item que já teve recebimento.';
      end if;
      if v_base < v_pi.qtd_recebida_base - 0.0001 then
        raise exception 'A quantidade não pode ficar menor do que já foi recebido.';
      end if;
      -- v2.42 (R1): o preço do item fica travado depois que a mercadoria foi recebida
      if v_pi.qtd_recebida_base > 0 and (abs(v_preco - v_pi.preco_unitario) >= 0.000001 or v_bonif <> v_pi.bonificacao or it->>'unidade' <> v_pi.unidade) then
        raise exception 'O preço de % não pode mudar: a mercadoria já foi recebida.', (select descricao from public.produtos where id = v_pi.produto_id);
      end if;
      update public.pedido_itens set produto_id = (it->>'produto_id')::bigint, quantidade = v_qtd,
        unidade = it->>'unidade', quantidade_base = v_base, preco_unitario = v_preco,
        valor_total = round(v_qtd * v_preco, 2), bonificacao = v_bonif
      where id = v_pi.id;
    end if;
  end loop;

  perform public._atualizar_status_pedido(v_id);
  return v_id;
end $function$
;
revoke execute on function public.salvar_pedido(jsonb) from public, anon;
grant execute on function public.salvar_pedido(jsonb) to authenticated;

-- 3. DATA DE PAGAMENTO depois de lançada: só o financeiro (R3)
CREATE OR REPLACE FUNCTION public.ajustar_previsao_pagamento(p_pedido bigint, p_data date, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v public.pedidos;
begin
  perform public._exigir('data_pagamento');
  if p_data is null then raise exception 'Informe a nova data de pagamento.'; end if;
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo da mudança da data.'; end if;
  select * into v from public.pedidos where id = p_pedido for update;
  if not found then raise exception 'Pedido não encontrado.'; end if;
  if v.fin_lancado and not (public.meus_papeis() && array['admin','financeiro']) then
    raise exception 'O financeiro já lançou este pedido no contas a pagar: só o financeiro muda a data de pagamento.';
  end if;
  if p_data < v.data_pedido then raise exception 'A previsão de pagamento não pode ser antes da data do pedido.'; end if;
  update public.pedidos set previsao_pagamento = p_data,
    fin_obs = left(concat_ws(' | ', fin_obs, to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI') || ' data '
      || coalesce(to_char(v.previsao_pagamento, 'DD/MM/YYYY'), '—') || ' → ' || to_char(p_data, 'DD/MM/YYYY') || ': ' || btrim(p_motivo)), 2000),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_pedido;
end $function$
;
revoke execute on function public.ajustar_previsao_pagamento(bigint, date, text) from public, anon;
grant execute on function public.ajustar_previsao_pagamento(bigint, date, text) to authenticated;

-- 4. RECEBIMENTO: nota fiscal obrigatória ou motivo para receber sem nota (R10)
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
  insert into public.recebimentos (pedido_id, fornecedor_id, nota_fiscal, observacao, usuario_id, comprador_avisado, motivo_sem_nota)
  values (v_pedido, coalesce(v_ped.fornecedor_id, (p->>'fornecedor_id')::bigint),
          public._texto(p,'nota_fiscal'), public._texto(p,'observacao'), auth.uid(),
          coalesce((p->>'comprador_avisado')::boolean, false),
          case when public._texto(p,'nota_fiscal') is null then left(public._texto(p,'motivo_sem_nota'), 500) end)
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
    if public._texto(p,'observacao') is null then
      raise exception 'Recebimento com divergência: escreva a ressalva (o que aconteceu e com quem foi combinado).';
    end if;
    update public.recebimentos set divergencia = true, divergencia_detalhe = array_to_string(v_det, E'\n') where id = v_rec;
  end if;
  return v_rec;
end $function$
;
revoke execute on function public.registrar_recebimento(jsonb) from public, anon;
grant execute on function public.registrar_recebimento(jsonb) to authenticated;

-- 5. INVENTÁRIO: todo ajuste com observação; acima do limite (R$ 5.000,00) espera o OK do comprador (R5)
CREATE OR REPLACE FUNCTION public.registrar_inventario(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_inv bigint; itj jsonb; v public.produtos; v_cont numeric; v_dif numeric; v_n int := 0;
        v_local bigint; v_fis numeric; v_valor numeric; v_lim numeric; v_ok boolean; v_esp int := 0;
begin
  perform public._exigir('inventario');
  v_lim := coalesce(nullif(public._param('inventario_limite_aprovacao'), '')::numeric, 5000);
  -- quem tem o papel de aprovar (comprador/admin) já é o OK
  v_ok := public.pode('aprovar_ajuste');
  insert into public.inventarios (observacao, usuario_id)
  values (public._texto(p,'observacao'), auth.uid()) returning id into v_inv;

  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    if (itj->>'contado') is null then continue; end if;
    select * into v from public.produtos where id = (itj->>'produto_id')::bigint for update;
    if not found then raise exception 'Produto não encontrado.'; end if;
    v_local := coalesce((itj->>'local_id')::bigint, (p->>'local_id')::bigint, v.local_padrao_id, public._local_tipo('almoxarifado'));
    select coalesce(sum(disponivel + separado), 0) into v_fis from public.estoque_local where produto_id = v.id and local_id = v_local;
    v_cont := (itj->>'contado')::numeric * public._fator(v.id, itj->>'unidade');
    if v_cont < 0 then raise exception 'Quantidade contada não pode ser negativa (%).', v.codigo; end if;
    v_dif := round(v_cont - v_fis, 4);
    if v_dif <> 0 and public._texto(itj,'motivo') is null then
      raise exception 'Informe o motivo da diferença do item % (%).', v.codigo, v.descricao;
    end if;
    -- v2.42 (R5): todo ajuste registra quem fez e uma observação
    if v_dif <> 0 and coalesce(length(public._texto(itj,'observacao')), 0) < 3 then
      raise exception 'Escreva a observação do ajuste do item % (%): o que aconteceu.', v.codigo, v.descricao;
    end if;
    v_valor := round(abs(v_dif) * coalesce(v.custo_medio, 0), 2);
    insert into public.inventario_itens (inventario_id, produto_id, saldo_sistema, contado, diferenca, motivo, observacao,
                                         local_id, qtd_informada, unidade_informada, valor_ajuste, situacao)
    values (v_inv, v.id, v_fis, v_cont, v_dif,
            case when v_dif <> 0 then public._texto(itj,'motivo') end, public._texto(itj,'observacao'),
            v_local, (itj->>'contado')::numeric, itj->>'unidade', case when v_dif <> 0 then v_valor end,
            case when v_dif = 0 then 'sem_diferenca' when v_valor > v_lim and not v_ok then 'aguardando' else 'aplicado' end);
    -- v2.42 (R5): ajuste acima do limite espera o OK do comprador; o estoque só muda depois do OK
    if v_dif <> 0 and v_valor > v_lim and not v_ok then v_esp := v_esp + 1;
    elsif v_dif <> 0 then
      perform public._movimentar(v.id, 'inventario', v_dif, null,
        jsonb_build_object('inventario_id', v_inv, 'motivo', public._texto(itj,'motivo'),
                           'observacao', public._texto(itj,'observacao'), 'local_id', v_local,
                           'qtd_informada', (itj->>'contado')::numeric, 'unidade_informada', itj->>'unidade'));
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhum item contado.'; end if;
  return v_inv;
end $function$
;
revoke execute on function public.registrar_inventario(jsonb) from public, anon;
grant execute on function public.registrar_inventario(jsonb) to authenticated;

-- 6. REQUISIÇÃO só de embalagem (R20)
CREATE OR REPLACE FUNCTION public.criar_requisicao(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint; itj jsonb; v_q numeric; v_n int := 0; v_prod public.produtos;
        v_org bigint := coalesce((p->>'origem_id')::bigint, public._local_tipo('almoxarifado'));
        v_dst bigint := coalesce((p->>'destino_id')::bigint, public._local_tipo('pcp'));
begin
  perform public._exigir('requisicao');
  if v_org is null or v_dst is null or v_org = v_dst then raise exception 'Escolha de onde sai e para onde vai o material.'; end if;
  insert into public.requisicoes (origem_id, destino_id, observacao) values (v_org, v_dst, public._texto(p,'observacao'))
  returning id into v_id;
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into v_prod from public.produtos where id = (itj->>'produto_id')::bigint;
    if not found then raise exception 'Produto não encontrado.'; end if;
    if not (v_prod.controla_estoque and v_prod.baixa_requisicao) then
      raise exception '% não é baixado por requisição (veja o cadastro do produto).', v_prod.descricao;
    end if;
    -- v2.42 (R20): por enquanto a requisição é só de EMBALAGEM (parâmetro requisicao_categorias)
    if not (v_prod.categoria = any(string_to_array(replace(coalesce(nullif(public._param('requisicao_categorias'), ''), 'embalagem'), ' ', ''), ','))) then
      raise exception '% não pode ser requisitado: a requisição é só de embalagem.', v_prod.descricao;
    end if;
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator(v_prod.id, coalesce(itj->>'unidade', v_prod.unidade_estoque));
    if v_q <= 0 then continue; end if;
    insert into public.requisicao_itens (requisicao_id, produto_id, quantidade, qtd2)
    values (v_id, v_prod.id, v_q, (itj->>'qtd2')::numeric);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Adicione pelo menos um item com quantidade.'; end if;
  return v_id;
end $function$
;
revoke execute on function public.criar_requisicao(jsonb) from public, anon;
grant execute on function public.criar_requisicao(jsonb) to authenticated;

-- 7. PESAGEM acima do programado: aviso e motivo (R15)
CREATE OR REPLACE FUNCTION public.registrar_producao(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_prod bigint; v_mult numeric := (p->>'multiplicador')::numeric;
        v_alt boolean := coalesce((p->>'alterada')::boolean, false); it record; itj jsonb; v_q numeric;
        v_itens jsonb := p->'itens'; v_ficha bigint := (p->>'ficha_id')::bigint;
        v_progid bigint := (p->>'programacao_id')::bigint; v_prog public.programacoes;
        v_pes bigint := public._local_tipo('pesagem'); v_mac bigint := public._local_tipo('maceiras');
        v_mis bigint; v_custo numeric := 0; v_pr public.produtos; v_mov bigint;
        v_oper bigint := nullif(p->>'operador_id', '')::bigint;   -- v2.28: operadora da balança (tablet compartilhado)
        v_base bigint;   -- v2.30: ficha da BASE (estrutura em cascata); no modelo antigo é a própria ficha
        v_feito numeric; v_acima text := public._texto(p,'motivo_acima');   -- v2.42 (R15)
begin
  perform public._exigir('saida_receita');
  if coalesce(v_mult, 0) <= 0 then raise exception 'Informe quantas receitas foram pesadas.'; end if;
  if v_mult > 1000 then raise exception 'Quantidade de receitas muito alta.'; end if;
  -- v2.28: no tablet compartilhado da balança, cada pesagem leva a senha de 6 números de quem pesou
  if v_oper is not null and not public._operador_ok_area(v_oper, p->>'pin', 'pesagem') then
    raise exception 'Senha incorreta (ou esta pessoa não trabalha na balança).';
  end if;
  -- v2.28: base FORA da programação (avulsa) exige o motivo
  if v_progid is null and public._texto(p,'observacao') is null then
    raise exception 'Base fora da programação: informe o motivo (quem pediu e por quê).';
  end if;
  if v_progid is not null then
    select * into v_prog from public.programacoes where id = v_progid for update;
    if not found or v_prog.situacao <> 'ativa' then raise exception 'Programação não encontrada ou cancelada.'; end if;
    if v_prog.finalizada_em is not null then raise exception 'Esta programação já foi finalizada pela engenharia; lance como pesagem fora da programação.'; end if;
    -- v2.37.1: dia que passou, passou. A pesagem trabalha sempre no dia de hoje.
    if v_prog.data < public._hoje() then
      raise exception 'Esta programação é do dia %, que já passou: não dá mais para pesar nela. Pese pela programação de hoje (se precisar, o engenheiro aumenta a de hoje).', to_char(v_prog.data, 'DD/MM');
    end if;
    if v_ficha is null then v_ficha := v_prog.ficha_id; end if;
    if v_ficha <> v_prog.ficha_id then raise exception 'A receita não confere com a programação.'; end if;
    if not v_alt and v_prog.itens_alterados is not null then v_alt := true; v_itens := v_prog.itens_alterados; end if;
    -- v2.42 (R15): pesar ACIMA do programado avisa e pede o motivo (fica registrado na pesagem)
    select coalesce(sum(multiplicador), 0) into v_feito from public.producoes where programacao_id = v_progid;
    if v_feito + v_mult > v_prog.quantidade + 0.0005 then
      if coalesce(length(v_acima), 0) < 5 then
        raise exception 'Acima do programado: programado %, já pesado %, agora %. Escreva o motivo para pesar a mais.',
          public._fmt(v_prog.quantidade), public._fmt(v_feito), public._fmt(v_mult);
      end if;
      p := jsonb_set(p, '{observacao}', to_jsonb(concat_ws(' ', public._texto(p,'observacao'),
        format('Acima do programado (%s de %s): %s', public._fmt(v_feito + v_mult), public._fmt(v_prog.quantidade), left(v_acima, 300)))));
    end if;
  end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Ficha técnica não encontrada ou inativa.';
  end if;
  v_mis := public._mistura_da_ficha(v_ficha);
  v_base := coalesce((select ficha_id from public.produtos where id = v_mis), v_ficha);
  insert into public.producoes (ficha_id, multiplicador, alterada, observacao, programacao_id, usuario_id, local_id, operador_id)
  values (v_ficha, v_mult, v_alt, left(public._texto(p,'observacao'), 1000), v_progid, auth.uid(), v_pes, v_oper)
  returning id into v_prod;

  -- só os itens da PESAGEM (pós); farinha e fermento ficam para a maceira; embalagem não baixa aqui
  if not v_alt then
    for it in select fi.produto_id, fi.quantidade from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
               where fi.ficha_id = v_base and pr.categoria = 'materia_prima' and (v_base <> v_ficha or coalesce(pr.usado_na,'pesagem') = 'pesagem')
                 and pr.baixa_producao and pr.controla_estoque loop
      v_mov := public._movimentar(it.produto_id, 'saida_receita', -(it.quantidade * v_mult), null,
        jsonb_build_object('producao_id', v_prod, 'local_id', v_pes, 'programacao_id', v_progid));
      v_custo := v_custo + coalesce((select -valor from public.movimentos where id = v_mov), 0);
    end loop;
  else
    if jsonb_array_length(coalesce(v_itens,'[]'::jsonb)) = 0 then
      raise exception 'A receita alterada precisa de pelo menos 1 ingrediente.';
    end if;
    for itj in select * from jsonb_array_elements(v_itens) loop
      select * into v_pr from public.produtos where id = (itj->>'produto_id')::bigint;
      if v_pr.categoria <> 'materia_prima' then raise exception 'Pesagem só aceita matéria-prima.'; end if;
      if (v_base = v_ficha and coalesce(v_pr.usado_na,'pesagem') <> 'pesagem') or not v_pr.baixa_producao or not v_pr.controla_estoque then continue; end if;
      v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator(v_pr.id, itj->>'unidade') * v_mult;
      if v_q > 0 then
        v_mov := public._movimentar(v_pr.id, 'saida_receita', -v_q, null,
          jsonb_build_object('producao_id', v_prod, 'local_id', v_pes, 'programacao_id', v_progid));
        v_custo := v_custo + coalesce((select -valor from public.movimentos where id = v_mov), 0);
      end if;
    end loop;
  end if;

  -- entra a base (1 por receita) na Pesagem, com o custo dos pós
  perform public._movimentar(v_mis, 'entrada_producao', v_mult, v_custo / v_mult,
    jsonb_build_object('producao_id', v_prod, 'local_id', v_pes, 'programacao_id', v_progid,
                       'observacao', 'Mistura pesada'));

  if coalesce((p->>'enviar')::boolean, false) and v_mac is not null then
    perform public.criar_transferencia(jsonb_build_object('origem_id', v_pes, 'destino_id', v_mac, 'enviar', true,
      'observacao', 'Misturas da pesagem',
      'itens', jsonb_build_array(jsonb_build_object('produto_id', v_mis, 'quantidade', v_mult, 'programacao_id', v_progid))));
  end if;
  return v_prod;
end $function$
;
revoke execute on function public.registrar_producao(jsonb) from public, anon;
grant execute on function public.registrar_producao(jsonb) to authenticated;

-- 8. OK DO COMPRADOR no ajuste de inventário que passou do limite (R5)
create or replace function public.aprovar_ajuste_inventario(p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare i public.inventario_itens; v_aprovar boolean := coalesce((p->>'aprovar')::boolean, false);
        v_obs text := left(public._texto(p,'observacao'), 500);
begin
  perform public._exigir('aprovar_ajuste');
  select * into i from public.inventario_itens where id = (p->>'id')::bigint for update;
  if not found then raise exception 'Ajuste não encontrado.'; end if;
  if i.situacao <> 'aguardando' then raise exception 'Este ajuste já foi decidido.'; end if;
  if not v_aprovar and coalesce(length(v_obs), 0) < 3 then raise exception 'Para recusar, escreva o motivo.'; end if;
  if v_aprovar then
    perform public._movimentar(i.produto_id, 'inventario', i.diferenca, null,
      jsonb_build_object('inventario_id', i.inventario_id, 'motivo', i.motivo,
        'observacao', concat_ws(' · ', i.observacao, 'aprovado pelo comprador' || coalesce(': ' || v_obs, '')),
        'local_id', i.local_id, 'qtd_informada', i.qtd_informada, 'unidade_informada', i.unidade_informada));
  end if;
  update public.inventario_itens set situacao = case when v_aprovar then 'aprovado' else 'recusado' end,
    aprovado_por = auth.uid(), aprovado_em = now(), aprovado_obs = v_obs
  where id = i.id;
end $$;
revoke execute on function public.aprovar_ajuste_inventario(jsonb) from public, anon;
grant execute on function public.aprovar_ajuste_inventario(jsonb) to authenticated;

-- 9. GRAFIA "MASSEIRA" (X1): só nos nomes que aparecem nas telas; ids e nomes técnicos ficam
update public.locais set nome = replace(replace(nome, 'Maceira', 'Masseira'), 'maceira', 'masseira') where nome ilike '%maceira%';
update public.maceiras set nome = replace(replace(nome, 'Maceira', 'Masseira'), 'maceira', 'masseira') where nome ilike '%maceira%';
update public.perfis set nome = replace(replace(nome, 'Maceira', 'Masseira'), 'maceira', 'masseira') where nome ilike '%maceira%';
update public.parametros set descricao = replace(replace(descricao, 'Maceira', 'Masseira'), 'maceira', 'masseira') where descricao ilike '%maceira%';
-- 10. MENSAGENS com a grafia "masseira" (X1)
CREATE OR REPLACE FUNCTION public.dividir_programacao(p_id bigint, p_qtd numeric, p_maceira bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v public.programacoes; v_feito numeric; v_novo bigint;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' or v.finalizada_em is not null then raise exception 'Programação não disponível para dividir.'; end if;
  select coalesce(sum(multiplicador), 0) into v_feito from public.producoes where programacao_id = p_id;
  if coalesce(p_qtd, 0) <= 0 or p_qtd > v.quantidade - v_feito + 0.0001 then
    raise exception 'Dá para dividir no máximo % receitas (as ainda não pesadas).', public._fmt(v.quantidade - v_feito);
  end if;
  if p_qtd >= v.quantidade - 0.0001 then raise exception 'Para mudar tudo de masseira, arraste o cartão em vez de dividir.'; end if;
  update public.programacoes set quantidade = quantidade - p_qtd, atualizado_em = now(), atualizado_por = auth.uid() where id = p_id;
  insert into public.programacoes (data, ficha_id, quantidade, itens_alterados, observacao, criado_por, atualizado_em, atualizado_por,
                                   maceira_id, operador_id, prioridade, origem_id)
  values (v.data, v.ficha_id, p_qtd, v.itens_alterados, v.observacao, auth.uid(), now(), auth.uid(), p_maceira, null,
          (select coalesce(max(prioridade),0)+1 from public.programacoes where data = v.data and maceira_id is not distinct from p_maceira and situacao = 'ativa'),
          p_id)
  returning id into v_novo;
  return v_novo;
end $function$
;

CREATE OR REPLACE FUNCTION public.iniciar_batelada(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_b bigint; v_prog public.programacoes; v_ficha bigint := (p->>'ficha_id')::bigint; f public.fichas_tecnicas;
        v_mac bigint := public._local_tipo('maceiras'); v_mis bigint; e numeric; itj jsonb; v_pr public.produtos;
        v_q numeric; v_mov bigint; v_cm numeric := 0; v_cmac numeric := 0; v_oper bigint := (p->>'operador_id')::bigint;
        v_itens jsonb := '[]'::jsonb; v_padrao jsonb; t record; v_det jsonb := '[]'::jsonb; v_local bigint;
begin
  perform public._exigir('batelada');
  if v_oper is null then raise exception 'Escolha quem está batendo.'; end if;
  if not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  if (p->>'programacao_id') is not null then
    select * into v_prog from public.programacoes where id = (p->>'programacao_id')::bigint;
    if not found or v_prog.situacao <> 'ativa' then raise exception 'Programação não encontrada ou cancelada.'; end if;
    if v_prog.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
    -- v2.37.1: dia que passou, passou. A masseira trabalha sempre no dia de hoje (batelada já batendo não muda).
    if v_prog.data < public._hoje() then
      raise exception 'Esta programação é do dia %, que já passou: não dá mais para iniciar batelada nela. Use a programação de hoje.', to_char(v_prog.data, 'DD/MM');
    end if;
    v_ficha := v_prog.ficha_id;
  end if;
  select * into f from public.fichas_tecnicas where id = v_ficha;
  if not found then raise exception 'Receita não encontrada.'; end if;
  if (p->>'maceira_id') is null or not exists (select 1 from public.maceiras where id = (p->>'maceira_id')::bigint) then
    raise exception 'Escolha a masseira.'; end if;
  v_mis := public._mistura_da_ficha(v_ficha);

  -- "Receber e iniciar": recebe as bases desta receita que estão a caminho
  if coalesce((p->>'receber')::boolean, false) then
    for t in select distinct tr.id from public.transferencias tr join public.transferencia_itens ti on ti.transferencia_id = tr.id
              where tr.situacao = 'enviada' and tr.destino_id = v_mac and ti.produto_id = v_mis loop
      perform public.receber_transferencia(jsonb_build_object('id', t.id, 'operador_id', v_oper, 'pin', p->>'pin'));
    end loop;
  end if;

  select coalesce(disponivel, 0) into e from public.estoque_local where produto_id = v_mis and local_id = v_mac;
  if coalesce(e, 0) < 0.9999 then
    raise exception 'A base de % ainda não chegou na masseira. Receba da pesagem antes de iniciar.', f.nome;
  end if;

  insert into public.bateladas (programacao_id, ficha_id, maceira_id, operador_id, rendimento_padrao, observacao)
  values ((p->>'programacao_id')::bigint, v_ficha, (p->>'maceira_id')::bigint, v_oper, f.rendimento_qtd, public._texto(p,'observacao'))
  returning id into v_b;

  -- 1 base sai da Produção Maceiras
  v_mov := public._movimentar(v_mis, 'saida_receita', -1, null,
    jsonb_build_object('batelada_id', v_b, 'local_id', v_mac, 'programacao_id', (p->>'programacao_id')::bigint, 'operador_id', v_oper));
  v_cm := coalesce((select -valor from public.movimentos where id = v_mov), 0);

  -- itens da maceira: os informados (farinha confirmada/trocada, fermento ajustado)
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into v_pr from public.produtos where id = (itj->>'produto_id')::bigint;
    if not found then raise exception 'Produto não encontrado.'; end if;
    if v_pr.categoria <> 'materia_prima' then raise exception 'Na masseira só entra matéria-prima.'; end if;
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator(v_pr.id, coalesce(itj->>'unidade', v_pr.unidade_estoque));
    if v_q < 0 then raise exception 'Quantidade não pode ser negativa.'; end if;
    v_itens := v_itens || jsonb_build_array(jsonb_build_object('produto_id', v_pr.id, 'quantidade', v_q,
                 'padrao', (itj->>'padrao')::numeric, 'trocou_de', (itj->>'trocou_de')::bigint));
    if v_q = 0 or not v_pr.controla_estoque or not v_pr.baixa_producao then continue; end if;
    v_local := coalesce(v_pr.local_padrao_id, public._local_tipo('deposito'));
    v_mov := public._movimentar(v_pr.id, 'saida_receita', -v_q, null,
      jsonb_build_object('batelada_id', v_b, 'local_id', v_local, 'programacao_id', (p->>'programacao_id')::bigint, 'operador_id', v_oper));
    v_cmac := v_cmac + coalesce((select -valor from public.movimentos where id = v_mov), 0);
    v_det := v_det || jsonb_build_array(jsonb_build_object('produto_id', v_pr.id, 'quantidade', v_q,
               'valor', (select -valor from public.movimentos where id = v_mov)));
  end loop;
  update public.bateladas set itens = v_itens where id = v_b;
  insert into public.batelada_custos (batelada_id, custo_mistura, custo_maceira, custo_total, detalhe)
  values (v_b, v_cm, v_cmac, v_cm + v_cmac, jsonb_build_object('maceira', v_det));
  return v_b;
end $function$
;

CREATE OR REPLACE FUNCTION public.salvar_maceira(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint;
        v_lin bigint[] := coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(p->'linhas') x), '{}');
        v_op bigint[] := coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(p->'operadores') x), '{}');
        v_local bigint := coalesce((p->>'local_id')::bigint, public._local_tipo('maceiras'));
begin
  perform public._exigir('producao_config');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da masseira.'; end if;
  if v_local is null then raise exception 'Cadastre antes o local Produção Masseiras.'; end if;
  if v_id is null then
    insert into public.maceiras (local_id, nome, capacidade_kg, linhas, operadores, tempo_min, ordem, ativa)
    values (v_local, btrim(p->>'nome'), (p->>'capacidade_kg')::numeric, v_lin, v_op, (p->>'tempo_min')::int,
            coalesce((p->>'ordem')::int, (select coalesce(max(ordem),0)+1 from public.maceiras)), coalesce((p->>'ativa')::boolean, true))
    returning id into v_id;
  else
    update public.maceiras set local_id = v_local, nome = btrim(p->>'nome'), capacidade_kg = (p->>'capacidade_kg')::numeric,
           linhas = v_lin, operadores = v_op, tempo_min = (p->>'tempo_min')::int,
           ordem = coalesce((p->>'ordem')::int, ordem), ativa = coalesce((p->>'ativa')::boolean, true)
     where id = v_id;
    if not found then raise exception 'Masseira não encontrada.'; end if;
  end if;
  return v_id;
end $function$
;

CREATE OR REPLACE FUNCTION public.salvar_produto(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_old public.produtos;
        v_ucompra text := public._texto(p, 'unidade_compra');
        v_fator numeric := coalesce((p->>'fator_compra')::numeric, 1);
        v_cat text := p->>'categoria';
        v_ctrl boolean := coalesce((p->>'controla_estoque')::boolean, true);
        v_bp boolean := coalesce((p->>'baixa_producao')::boolean, p->>'categoria' = 'materia_prima');
        v_br boolean := coalesce((p->>'baixa_requisicao')::boolean, true);
        v_local bigint := (p->>'local_padrao_id')::bigint;
        v_usado text := public._texto(p,'usado_na');
        v_peso numeric := (p->>'peso_embalagem_g')::numeric;
begin
  perform public._exigir('cadastro_produto');
  if public._texto(p,'codigo') is null then raise exception 'Informe o código do produto.'; end if;
  if public._texto(p,'descricao') is null then raise exception 'Informe a descrição do produto.'; end if;
  if public._texto(p,'unidade_estoque') is null then raise exception 'Informe a unidade de estoque.'; end if;
  if coalesce(v_cat,'') not in ('materia_prima','embalagem','escritorio','limpeza','outros','intermediario','produto_acabado') then
    raise exception 'Categoria inválida: "%". Use: materia_prima, embalagem, escritorio, limpeza ou outros.', v_cat;
  end if;
  if v_ucompra is null or v_ucompra = p->>'unidade_estoque' then v_ucompra := null; v_fator := 1; end if;
  if v_fator <= 0 then raise exception 'O fator de conversão precisa ser maior que zero.'; end if;
  if v_ctrl and not (v_bp or v_br) then
    raise exception 'Produto que controla estoque precisa de pelo menos uma forma de baixa: por produção e/ou por requisição.';
  end if;
  if v_usado is not null and v_usado not in ('pesagem','maceira') then raise exception 'Usado na: pesagem ou masseira.'; end if;
  if v_cat = 'embalagem' and v_ctrl and lower(btrim(p->>'unidade_estoque')) in ('kg','g') and coalesce(v_peso, 0) <= 0 then
    raise exception 'Embalagem controlada em % : informe o peso médio por embalagem (g).', btrim(p->>'unidade_estoque');
  end if;
  if v_local is not null and not exists (select 1 from public.locais where id = v_local) then raise exception 'Local padrão inválido.'; end if;
  if v_local is null then
    v_local := public._local_tipo(case when v_cat = 'materia_prima' and v_usado = 'maceira' then 'deposito'
                                       when v_cat = 'materia_prima' then 'pesagem' else 'almoxarifado' end);
  end if;
  if exists (select 1 from public.produtos where lower(codigo) = lower(btrim(p->>'codigo'))
             and id is distinct from v_id) then
    raise exception 'Já existe um produto com o código %.', p->>'codigo';
  end if;

  if v_id is null then
    insert into public.produtos (codigo, codigo_erp, descricao, categoria, grupo, classificacao, marca, unidade_estoque, unidade_compra,
        fator_compra, estoque_minimo, prazo_entrega_dias, fornecedor_padrao_id, observacao, ativo,
        controla_estoque, baixa_producao, baixa_requisicao, usado_na, local_padrao_id, unidade2, peso_embalagem_g, ficha_id)
    values (btrim(p->>'codigo'), public._texto(p,'codigo_erp'), btrim(p->>'descricao'), v_cat,
        public._texto(p,'grupo'), upper(public._texto(p,'classificacao')), public._texto(p,'marca'), btrim(p->>'unidade_estoque'),
        v_ucompra, v_fator, (p->>'estoque_minimo')::numeric, (p->>'prazo_entrega_dias')::int,
        (p->>'fornecedor_padrao_id')::bigint, public._texto(p,'observacao'),
        coalesce((p->>'ativo')::boolean, true),
        v_ctrl, v_bp, v_br, v_usado, v_local, public._texto(p,'unidade2'), v_peso, (p->>'ficha_id')::bigint)
    returning id into v_id;
    update public.produtos set atualizado_em = now(), atualizado_por = auth.uid() where id = v_id;
  else
    select * into v_old from public.produtos where id = v_id;
    if not found then raise exception 'Produto não encontrado.'; end if;
    if v_old.unidade_estoque <> btrim(p->>'unidade_estoque')
       and exists (select 1 from public.movimentos where produto_id = v_id) then
      raise exception 'A unidade de estoque não pode mudar depois que o produto já tem movimentos.';
    end if;
    update public.produtos set
      codigo = btrim(p->>'codigo'), codigo_erp = public._texto(p,'codigo_erp'), descricao = btrim(p->>'descricao'), categoria = v_cat,
      grupo = public._texto(p,'grupo'), classificacao = upper(public._texto(p,'classificacao')), marca = public._texto(p,'marca'),
      unidade_estoque = btrim(p->>'unidade_estoque'), unidade_compra = v_ucompra, fator_compra = v_fator,
      estoque_minimo = (p->>'estoque_minimo')::numeric, prazo_entrega_dias = (p->>'prazo_entrega_dias')::int,
      fornecedor_padrao_id = (p->>'fornecedor_padrao_id')::bigint, observacao = public._texto(p,'observacao'),
      ativo = coalesce((p->>'ativo')::boolean, true),
      controla_estoque = v_ctrl, baixa_producao = v_bp, baixa_requisicao = v_br, usado_na = v_usado,
      local_padrao_id = v_local, unidade2 = public._texto(p,'unidade2'), peso_embalagem_g = v_peso,
      atualizado_em = now(), atualizado_por = auth.uid()
    where id = v_id;
  end if;
  return v_id;
end $function$
;

insert into public.versao_banco (versao, descricao)
values ('2.42.0', 'Decisões da homologação: pedido (preço, datas, bonificação), nota fiscal, ajuste com OK do comprador, diretoria só consulta, pesagem acima do programado, requisição só de embalagem, grafia Masseira')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Pedido: preço travado, data travada, motivo da entrega, bonificação (R1 R2 R12)' as verificacao,
       case when pg_get_functiondef('public.salvar_pedido(jsonb)'::regprocedure) like '%a mercadoria já foi recebida%'
             and pg_get_functiondef('public.salvar_pedido(jsonb)'::regprocedure) like '%motivo da mudança da previsão de entrega%'
             and pg_get_functiondef('public.salvar_pedido(jsonb)'::regprocedure) like '%marque o item como bonificação%'
             and exists (select 1 from information_schema.columns where table_name = 'pedido_itens' and column_name = 'bonificacao')
            then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Data de pagamento lançada só pelo financeiro (R3)',
       case when pg_get_functiondef('public.ajustar_previsao_pagamento(bigint,date,text)'::regprocedure) like '%só o financeiro muda%'
             and pg_get_functiondef('public.salvar_pedido(jsonb)'::regprocedure) like '%só o financeiro muda%' then 'OK' else 'ATENÇÃO' end
union all
select 'Inventário: observação e OK do comprador acima do limite (R5)',
       case when pg_get_functiondef('public.registrar_inventario(jsonb)'::regprocedure) like '%aguardando%'
             and to_regprocedure('public.aprovar_ajuste_inventario(jsonb)') is not null
             and (select valor from public.parametros where chave = 'inventario_limite_aprovacao') is not null
            then 'OK (limite R$ ' || (select valor from public.parametros where chave = 'inventario_limite_aprovacao') || ')' else 'ATENÇÃO' end
union all
select 'Diretoria só consulta (R9)',
       case when pg_get_functiondef('public.pode(text)'::regprocedure) like '%''faturamento_ordem''   then array[''admin'',''gestor_producao''%' then 'OK' else 'ATENÇÃO' end
union all
select 'Nota fiscal ou motivo no recebimento (R10)',
       case when pg_get_functiondef('public.registrar_recebimento(jsonb)'::regprocedure) like '%motivo_sem_nota%' then 'OK' else 'ATENÇÃO' end
union all
select 'Pesagem acima do programado pede motivo (R15)',
       case when pg_get_functiondef('public.registrar_producao(jsonb)'::regprocedure) like '%Acima do programado%' then 'OK' else 'ATENÇÃO' end
union all
select 'Requisição só de embalagem (R20)',
       case when pg_get_functiondef('public.criar_requisicao(jsonb)'::regprocedure) like '%requisicao_categorias%'
            then 'OK (' || coalesce((select valor from public.parametros where chave = 'requisicao_categorias'), '?') || ')' else 'ATENÇÃO' end
union all
select 'Grafia Masseira nos nomes (X1)',
       case when not exists (select 1 from public.locais where nome ilike '%maceira%')
             and not exists (select 1 from public.maceiras where nome ilike '%maceira%') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.42.0') then 'OK (2.42.0)' else 'ATENÇÃO' end;
