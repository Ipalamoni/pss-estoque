-- =====================================================================
-- Artas · v2.55 · CORRIGIR PREÇO DE ENTRADA JÁ GRAVADA (dono, 30/12/2026)
-- Administrador e comprador corrigem o preço de uma entrada, com motivo. O banco refaz o custo médio do produto desde o começo
-- e o custo dos lançamentos seguintes. A quantidade nunca muda. O preço antigo fica em correcoes_preco e na auditoria.
-- Idempotente. Conferência no fim.
-- =====================================================================
create table if not exists public.correcoes_preco (
  id bigint generated always as identity primary key,
  criado_em timestamptz not null default now(),
  movimento_id bigint not null references public.movimentos(id),
  produto_id bigint not null references public.produtos(id),
  custo_antes numeric not null, custo_depois numeric not null check (custo_depois > 0),
  medio_antes numeric not null, medio_depois numeric not null,
  estoque_antes numeric not null, estoque_depois numeric not null,
  lancamentos int not null default 0,
  motivo text not null check (length(btrim(motivo)) between 5 and 500),
  usuario_id uuid
);
create index if not exists correcoes_preco_mov on public.correcoes_preco (movimento_id);
create index if not exists correcoes_preco_prod on public.correcoes_preco (produto_id);
alter table public.correcoes_preco enable row level security;
revoke all on public.correcoes_preco from public, anon, authenticated;
grant select on public.correcoes_preco to authenticated;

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
    when 'corrigir_preco'      then array['admin','comprador']   -- v2.55: preço de entrada já gravada (dono, 30/12)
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
$function$;
revoke execute on function public.pode(text) from public, anon;
grant execute on function public.pode(text) to authenticated;

drop policy if exists ver_correcoes_preco on public.correcoes_preco;
create policy ver_correcoes_preco on public.correcoes_preco for select to authenticated using ((select public.pode('corrigir_preco')) or (select public.pode('custos')));
drop trigger if exists protege on public.correcoes_preco;
create trigger protege before update or delete on public.correcoes_preco for each row execute function public.bloquear_alteracao();
drop trigger if exists aud on public.correcoes_preco;
create trigger aud after insert on public.correcoes_preco for each row execute function public.auditar();

-- O extrato continua protegido: nada se apaga e nada muda, com UMA exceção: custo e valor, só dentro de corrigir_preco_entrada
create or replace function public._movimento_protegido()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'UPDATE' and current_setting('artas.corrigindo_preco', true) = 'sim'
     and (to_jsonb(new) - 'custo_unitario' - 'valor') = (to_jsonb(old) - 'custo_unitario' - 'valor') then
    return new;
  end if;
  raise exception 'Registro protegido: % não pode ser alterado nem apagado. Use uma correção.', tg_table_name;
end $$;
revoke execute on function public._movimento_protegido() from public, anon, authenticated;
drop trigger if exists protege on public.movimentos;
create trigger protege before update or delete on public.movimentos for each row execute function public._movimento_protegido();

-- custo médio depois de um lançamento com custo próprio (a conta do _movimentar, inclusive a 1ª compra de quem estava sem custo)
create or replace function public._medio_apos(p_saldo numeric, p_medio numeric, p_qtd numeric, p_custo numeric)
returns numeric language plpgsql immutable set search_path = public, pg_temp as $$
declare b numeric := greatest(p_saldo, 0); r numeric := p_medio;
begin
  if b + p_qtd > 0 then r := (b * p_medio + p_qtd * p_custo) / (b + p_qtd); end if;
  if r < 0 or (p_saldo <= 0 and p_qtd > 0) or (coalesce(p_medio, 0) = 0 and p_qtd > 0 and p_custo > 0) then
    r := case when p_qtd > 0 then p_custo else p_medio end;
  end if;
  return round(r, 6);
end $$;
revoke execute on function public._medio_apos(numeric, numeric, numeric, numeric) from public, anon, authenticated;

-- p_gravar = false: só mostra o antes e depois. p_preco é por p_unidade (ex.: milheiro).
create or replace function public.corrigir_preco_entrada(p_id bigint, p_preco numeric, p_unidade text, p_motivo text, p_gravar boolean default false)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  o public.movimentos; v public.produtos; m record; v_novo numeric; v_efetiva numeric;
  a_med numeric := 0; n_med numeric := 0;      -- custo médio andando: como foi (a) e como fica (n)
  a_c numeric; n_c numeric; v_s numeric; v_val numeric; v_proprio boolean; v_n int := 0; v_prod int := 0; v_res jsonb;
begin
  perform public._exigir('corrigir_preco');
  select * into o from public.movimentos where id = p_id;
  if not found then raise exception 'Lançamento não encontrado.'; end if;
  if o.tipo not in ('entrada','entrada_manual','implantacao') or not (o.quantidade > 0) then
    raise exception 'O preço só se corrige na ENTRADA do produto. Os outros lançamentos usam o custo médio e se acertam sozinhos.';
  end if;
  select * into v from public.produtos where id = o.produto_id for update;
  if v.de_terceiros then raise exception 'Produto de terceiros não tem custo.'; end if;
  if v.categoria in ('intermediario','produto_acabado') then raise exception 'O custo deste produto vem da receita, não da entrada.'; end if;
  if p_preco is null or not (p_preco > 0) or p_preco >= 100000000 then raise exception 'Informe o preço certo, maior que zero.'; end if;
  v_novo := round(p_preco / public._fator(o.produto_id, p_unidade), 6);
  if not (v_novo > 0) then raise exception 'Informe o preço certo, maior que zero.'; end if;
  if abs(v_novo - o.custo_unitario) < 0.000001 then raise exception 'O preço informado é igual ao que já está gravado.'; end if;
  if p_gravar and coalesce(length(btrim(p_motivo)), 0) not between 5 and 500 then raise exception 'Escreva o motivo da correção (pelo menos 5 letras).'; end if;
  select o.quantidade + coalesce(sum(c.quantidade), 0) into v_efetiva from public.movimentos c where c.corrige_id = o.id;
  if v_efetiva <= 0 then raise exception 'Esta entrada foi zerada por uma correção: não há preço para corrigir.'; end if;

  if p_gravar then perform set_config('artas.corrigindo_preco', 'sim', true); end if;
  -- refaz o extrato do produto na ordem em que aconteceu, com a MESMA conta do _movimentar
  for m in select id, tipo, quantidade, qtd_local, custo_unitario, valor, saldo_apos, corrige_id, producao_id, batelada_id
             from public.movimentos where produto_id = o.produto_id order by id loop
    a_c := m.custo_unitario;
    v_proprio := m.tipo <> 'transferencia' and (m.id = o.id or m.corrige_id = o.id and m.quantidade <> 0 or abs(a_c - a_med) >= 0.000001);
    n_c := case when m.id = o.id or m.corrige_id = o.id then v_novo when v_proprio then a_c else n_med end;
    if m.tipo <> 'transferencia' then
      v_s := m.saldo_apos - m.quantidade;
      if v_proprio then
        a_med := public._medio_apos(v_s, a_med, m.quantidade, a_c);
        n_med := public._medio_apos(v_s, n_med, m.quantidade, n_c);
      end if;
    end if;
    v_val := round((case when m.tipo = 'transferencia' then coalesce(m.qtd_local, 0) else m.quantidade end) * n_c, 2);
    if m.id >= o.id and (abs(n_c - a_c) >= 0.000001) then
      v_n := v_n + 1;
      if m.producao_id is not null or m.batelada_id is not null then v_prod := v_prod + 1; end if;
      if p_gravar then update public.movimentos set custo_unitario = round(n_c, 6), valor = v_val where id = m.id; end if;
    end if;
  end loop;
  -- prova: a conta refeita com o preço antigo tem que dar o custo médio de hoje; senão, para sem gravar nada
  if abs(a_med - v.custo_medio) > greatest(0.0001, v.custo_medio * 0.0001) then
    raise exception 'Não consegui refazer o custo de % · % com segurança. Nada foi alterado. Fale com o administrador do sistema.', v.codigo, v.descricao;
  end if;
  v_res := jsonb_build_object('custo_antes', o.custo_unitario, 'custo_depois', v_novo, 'medio_antes', v.custo_medio, 'medio_depois', round(n_med, 6),
    'estoque_antes', round(v.saldo * v.custo_medio, 2), 'estoque_depois', round(v.saldo * n_med, 2), 'lancamentos', v_n - 1, 'producoes', v_prod, 'gravado', p_gravar);
  if p_gravar then
    perform set_config('artas.corrigindo_preco', '', true);
    update public.produtos set custo_medio = round(n_med, 6) where id = v.id;
    insert into public.correcoes_preco (movimento_id, produto_id, custo_antes, custo_depois, medio_antes, medio_depois, estoque_antes, estoque_depois, lancamentos, motivo, usuario_id)
    values (o.id, v.id, o.custo_unitario, v_novo, v.custo_medio, round(n_med, 6), round(v.saldo * v.custo_medio, 2), round(v.saldo * n_med, 2), v_n - 1, btrim(p_motivo), auth.uid());
  end if;
  return v_res;
end $$;
revoke execute on function public.corrigir_preco_entrada(bigint, numeric, text, text, boolean) from public, anon;
grant execute on function public.corrigir_preco_entrada(bigint, numeric, text, text, boolean) to authenticated;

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
  -- v2.55 (dono, 30/12): preço fora do normal confirmado = o comprador recebe o aviso para conferir (mesmo com pedido)
  if exists (select 1 from jsonb_array_elements(v_custos) c where c->>'pct' is not null) then
    update public.recebimentos set divergencia = true,
           divergencia_detalhe = case when position(v_custo_txt in coalesce(divergencia_detalhe, '')) > 0 then divergencia_detalhe
                                      else concat_ws(E'\n', divergencia_detalhe, v_custo_txt) end
     where id = v_rec;
  end if;
  return v_rec;
end $function$;
revoke execute on function public.registrar_recebimento(jsonb) from public, anon;
grant execute on function public.registrar_recebimento(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.55.0', 'Corrigir preço de entrada já gravada (administrador e comprador), refazendo o custo médio'
 where not exists (select 1 from public.versao_banco where versao = '2.55.0');

-- CONFERÊNCIA
select 'Tabela de correções protegida (RLS)' as item, case when (select relrowsecurity from pg_class where oid='public.correcoes_preco'::regclass) and not has_table_privilege('authenticated','public.correcoes_preco','insert') then 'OK' else 'ATENÇÃO' end as resultado
union all select 'Sem login não acessa', case when has_function_privilege('anon','public.corrigir_preco_entrada(bigint,numeric,text,text,boolean)','execute') or has_table_privilege('anon','public.correcoes_preco','select') then 'ATENÇÃO' else 'OK' end
union all select 'Extrato continua protegido', case when exists (select 1 from pg_trigger where tgrelid='public.movimentos'::regclass and tgname='protege' and tgenabled='O') then 'OK' else 'ATENÇÃO' end
union all select 'Comprador avisado do preço fora do normal', case when position('v2.55' in pg_get_functiondef('public.registrar_recebimento(jsonb)'::regprocedure)) > 0 then 'OK' else 'ATENÇÃO' end
union all select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.55.0') then 'OK (2.55.0)' else 'ATENÇÃO' end;
