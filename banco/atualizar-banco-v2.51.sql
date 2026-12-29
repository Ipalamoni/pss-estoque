-- =====================================================================
-- Artas Indústria · atualização do banco v2.51 (29/12/2026)
-- ESTOQUE DE TERCEIROS: o cliente manda a embalagem dele para produzirmos com a marca dele. Entra no estoque só para
-- controlar a quantidade: sem custo, sem pedido, fora das compras e do financeiro, sem ciência do comprador.
-- Pode ser rodado mais de uma vez.
-- =====================================================================
alter table public.produtos add column if not exists de_terceiros boolean not null default false;
alter table public.produtos add column if not exists terceiro_nome text;
alter table public.recebimentos add column if not exists de_terceiros boolean not null default false;
alter table public.recebimentos add column if not exists terceiro_nome text;
comment on column public.produtos.de_terceiros is 'Estoque de terceiros: a mercadoria é do cliente (sem custo, fora das compras e do financeiro)';
comment on column public.produtos.terceiro_nome is 'Cliente dono da mercadoria (estoque de terceiros)';

-- Produto de terceiros não pode ter custo nem pedido de compra em aberto
create or replace function public._produto_terceiros_ok()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $function$
begin
  if new.de_terceiros and not coalesce(old.de_terceiros, false) then
    if coalesce(new.custo_medio, 0) > 0 then
      raise exception '% tem custo de compra: é da empresa, não de terceiros. Escolha o produto do cliente ou faça o pré-cadastro.', new.descricao;
    end if;
    if new.categoria in ('intermediario', 'produto_acabado') then raise exception 'Este tipo de produto não pode ser de terceiros.'; end if;
    if exists (select 1 from public.pedido_itens i join public.pedidos p on p.id = i.pedido_id
                where i.produto_id = new.id and p.status in ('aberto', 'parcial')) then
      raise exception '% está em um pedido de compra em aberto: não pode ser de terceiros.', new.descricao;
    end if;
  end if;
  if not new.de_terceiros then new.terceiro_nome := null; end if;
  return new;
end $function$;
revoke execute on function public._produto_terceiros_ok() from public, anon, authenticated;
drop trigger if exists terceiros_ok on public.produtos;
create trigger terceiros_ok before update of de_terceiros on public.produtos
  for each row execute function public._produto_terceiros_ok();

-- Não entra em pedido de compra
create or replace function public._pedido_sem_terceiros()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $function$
begin
  if exists (select 1 from public.produtos where id = new.produto_id and de_terceiros) then
    raise exception '% é estoque de terceiros (do cliente): não entra em pedido de compra.', (select descricao from public.produtos where id = new.produto_id);
  end if;
  return new;
end $function$;
revoke execute on function public._pedido_sem_terceiros() from public, anon, authenticated;
drop trigger if exists sem_terceiros on public.pedido_itens;
create trigger sem_terceiros before insert or update of produto_id on public.pedido_itens
  for each row execute function public._pedido_sem_terceiros();

-- Entrada de produto de terceiros: só pelo recebimento de terceiros e nunca com custo
create or replace function public._movimento_terceiros_ok()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $function$
declare v public.produtos;
begin
  if new.quantidade <= 0 then return new; end if;
  select * into v from public.produtos where id = new.produto_id;
  if not v.de_terceiros then return new; end if;
  if new.tipo = 'entrada' and not coalesce((select de_terceiros from public.recebimentos where id = new.recebimento_id), false) then
    raise exception '% é estoque de terceiros: no recebimento sem pedido, toque no botão "Estoque de terceiros".', v.descricao;
  end if;
  if coalesce(new.custo_unitario, 0) > 0 then raise exception '% é estoque de terceiros: não tem custo.', v.descricao; end if;
  return new;
end $function$;
revoke execute on function public._movimento_terceiros_ok() from public, anon, authenticated;
drop trigger if exists terceiros_ok on public.movimentos;
create trigger terceiros_ok before insert on public.movimentos
  for each row execute function public._movimento_terceiros_ok();

-- Recebimento sem pedido: fornecedor obrigatório, menos no de terceiros (nele, o cliente dono é obrigatório e a nota, opcional)
create or replace function public._recebimento_sem_pedido_ok()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $function$
begin
  if new.de_terceiros then
    if new.pedido_id is not null then raise exception 'Estoque de terceiros não tem pedido de compra.'; end if;
    if coalesce(length(btrim(new.terceiro_nome)), 0) < 2 then raise exception 'Informe de qual cliente é a mercadoria.'; end if;
  elsif new.pedido_id is null then
    if new.fornecedor_id is null then raise exception 'Escolha o fornecedor (se não estiver cadastrado, toque em "+ Pré-cadastro").'; end if;
    if nullif(btrim(coalesce(new.nota_fiscal, '')), '') is null and coalesce(length(btrim(new.motivo_sem_nota)), 0) < 5 then
      raise exception 'Informe o número da nota fiscal ou, se veio sem nota, toque em "Informar compras" e escreva o motivo.';
    end if;
  end if;
  if new.nota_fiscal is not null and length(new.nota_fiscal) > 60 then raise exception 'Número da nota fiscal muito longo.'; end if;
  return new;
end $function$;
revoke execute on function public._recebimento_sem_pedido_ok() from public, anon, authenticated;

-- Recebimento de terceiros: p = {terceiro_nome, nota_fiscal?, observacao?, itens: [{produto_id, quantidade, unidade, local_id?, qtd2?}]}
create or replace function public.registrar_recebimento_terceiros(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $function$
declare v_rec bigint; it jsonb; v public.produtos; v_q numeric; v_n int := 0;
        v_cli text := btrim(regexp_replace(coalesce(p->>'terceiro_nome', ''), '\s+', ' ', 'g'));
begin
  perform public._exigir('recebimento');
  if length(v_cli) < 2 or length(v_cli) > 100 then raise exception 'Informe de qual cliente é a mercadoria (de 2 a 100 letras).'; end if;
  if length(public._texto(p, 'observacao')) > 1000 then raise exception 'Observação muito longa.'; end if;
  if jsonb_typeof(coalesce(p->'itens', '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p->'itens', '[]'::jsonb)) > 100 then
    raise exception 'Lista de itens inválida.';
  end if;
  insert into public.recebimentos (nota_fiscal, observacao, usuario_id, de_terceiros, terceiro_nome)
  values (public._texto(p, 'nota_fiscal'), public._texto(p, 'observacao'), auth.uid(), true, v_cli)
  returning id into v_rec;

  for it in select * from jsonb_array_elements(coalesce(p->'itens', '[]'::jsonb)) loop
    v_q := (it->>'quantidade')::numeric;
    if v_q is null or not (v_q > 0 and v_q < 100000000) then raise exception 'Informe a quantidade de cada item.'; end if;
    select * into v from public.produtos where id = (it->>'produto_id')::bigint for update;
    if not found or not v.ativo then raise exception 'Produto não encontrado ou inativo.'; end if;
    if not v.controla_estoque then raise exception '% não controla estoque.', v.descricao; end if;
    if v.de_terceiros and lower(v.terceiro_nome) <> lower(v_cli) then
      raise exception '% é do cliente %, não de %. Cada cliente tem o seu produto.', v.descricao, v.terceiro_nome, v_cli;
    end if;
    if not v.de_terceiros or v.terceiro_nome is null then
      update public.produtos set de_terceiros = true, terceiro_nome = v_cli where id = v.id;
      -- a marca de "completar o cadastro" continua valendo
      if v.pre_cadastro then update public.produtos set pre_cadastro = true where id = v.id and not pre_cadastro; end if;
    end if;
    if (it->>'qtd2')::numeric < 0 then raise exception 'Nº de volumes não pode ser negativo.'; end if;
    perform public._movimentar(v.id, 'entrada', v_q * public._fator(v.id, it->>'unidade'), 0,
      jsonb_build_object('recebimento_id', v_rec, 'qtd_informada', v_q, 'unidade_informada', it->>'unidade',
                         'observacao', 'Estoque de terceiros: ' || v_cli, 'local_id', (it->>'local_id')::bigint, 'qtd2', (it->>'qtd2')::numeric));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Informe pelo menos 1 item e a quantidade.'; end if;
  return v_rec;
end $function$;
revoke execute on function public.registrar_recebimento_terceiros(jsonb) from public, anon;
grant execute on function public.registrar_recebimento_terceiros(jsonb) to authenticated;

-- Cadastro: marcar ou desmarcar o produto como de terceiros (administrador e comprador)
create or replace function public.produto_de_terceiros(p_produto bigint, p_sim boolean, p_cliente text default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $function$
declare v_cli text := btrim(regexp_replace(coalesce(p_cliente, ''), '\s+', ' ', 'g'));
begin
  perform public._exigir('cadastro_produto');
  if p_sim is null then raise exception 'Informe se o produto é de terceiros.'; end if;
  if p_sim and (length(v_cli) < 2 or length(v_cli) > 100) then raise exception 'Informe de qual cliente é a mercadoria (de 2 a 100 letras).'; end if;
  update public.produtos set de_terceiros = p_sim, terceiro_nome = case when p_sim then v_cli end,
         atualizado_em = now(), atualizado_por = auth.uid() where id = p_produto;
  if not found then raise exception 'Produto não encontrado.'; end if;
end $function$;
revoke execute on function public.produto_de_terceiros(bigint, boolean, text) from public, anon;
grant execute on function public.produto_de_terceiros(bigint, boolean, text) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.51.0', 'Estoque de terceiros: mercadoria do cliente, sem custo, fora das compras e do financeiro'
 where not exists (select 1 from public.versao_banco where versao = '2.51.0');

-- CONFERÊNCIA
select 'Colunas de terceiros' as item, case when (select count(*) from information_schema.columns where table_schema = 'public'
         and table_name in ('produtos', 'recebimentos') and column_name in ('de_terceiros', 'terceiro_nome')) = 4 then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Travas (produto, pedido, movimento)', case when (select count(*) from pg_trigger where tgname in ('terceiros_ok', 'sem_terceiros')) = 3 then 'OK' else 'ATENÇÃO' end
union all
select 'Só com login (anon não executa)', case when has_function_privilege('anon', 'public.registrar_recebimento_terceiros(jsonb)', 'execute')
         or has_function_privilege('anon', 'public.produto_de_terceiros(bigint,boolean,text)', 'execute') then 'ATENÇÃO' else 'OK' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.51.0') then 'OK (2.51.0)' else 'ATENÇÃO' end;
