-- =====================================================================
-- Artas · atualização do banco v2.33 · MÓDULO FATURAMENTO · idempotente
-- Decisões do dono (30/11/2026):
--  · Telas: Pedidos pendentes (R$, pedidos, clientes, dias sem faturar); O que dá para faturar hoje (pedidos × a
--    produção programada para HOJE, sem estoque de pão pronto por enquanto); Simulação (troca a ordem dos pedidos).
--  · Quem vê: administrador, diretoria, gestor da produção, engenharia e o perfil Faturamento.
--  · A ordem da simulação é COMPARTILHADA: vale a última salva, com o registro de quem mudou e quando (histórico).
--  · O perfil Faturamento NÃO ganha leitura das tabelas da produção: recebe só o necessário pela função
--    faturamento_dados(), que confere a permissão.
-- Nenhum dado é apagado.
-- =====================================================================

-- 1. PERMISSÕES (mesma lista de antes + 'faturamento' e 'faturamento_ordem')
create or replace function public.pode(p_acao text)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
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
    when 'faturamento_ordem'   then array['admin','diretoria','gestor_producao','engenharia','faturamento']   -- v2.33: mudar a ordem da simulação
    else array[]::text[] end)::text[], false)
$$;

-- 2. ORDEM DA SIMULAÇÃO: cada vez que alguém salva, uma linha nova (a última vale; as anteriores são o histórico)
create table if not exists public.faturamento_ordens (
  id          bigint generated always as identity primary key,
  ordem       jsonb not null,                 -- ["empresa|nº do pedido", ...] na ordem escolhida
  criado_em   timestamptz not null default now(),
  criado_por  uuid references auth.users(id) default auth.uid(),
  constraint faturamento_ordens_lista check (jsonb_typeof(ordem) = 'array' and jsonb_array_length(ordem) <= 5000)
);
create index if not exists faturamento_ordens_criado on public.faturamento_ordens (criado_em desc);
alter table public.faturamento_ordens enable row level security;
alter table public.faturamento_ordens force row level security;
revoke all on public.faturamento_ordens from public, anon, authenticated;
grant select on public.faturamento_ordens to authenticated;
drop policy if exists leitura on public.faturamento_ordens;
create policy leitura on public.faturamento_ordens for select to authenticated
  using (public.usuario_ativo() and public.pode('faturamento'));
drop trigger if exists aud on public.faturamento_ordens;
create trigger aud after insert or update or delete on public.faturamento_ordens
  for each row execute function public.auditar();
comment on table public.faturamento_ordens is 'Faturamento: ordem dos pedidos na simulação (a última vale; histórico de quem mudou).';

create or replace function public.faturamento_salvar_ordem(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint;
begin
  if not (public.usuario_ativo() and public.pode('faturamento_ordem')) then raise exception 'Sem permissão para mudar a ordem do faturamento.'; end if;
  if jsonb_typeof(coalesce(p, 'null'::jsonb)) <> 'array' then raise exception 'Lista inválida.'; end if;
  if jsonb_array_length(p) > 5000 then raise exception 'Lista grande demais.'; end if;
  if exists (select 1 from jsonb_array_elements(p) x where jsonb_typeof(x) <> 'string' or length(x #>> '{}') not between 1 and 100) then
    raise exception 'Lista inválida.';
  end if;
  insert into public.faturamento_ordens (ordem) values (p) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.faturamento_salvar_ordem(jsonb) from public, anon;
grant execute on function public.faturamento_salvar_ordem(jsonb) to authenticated;

-- 3. TUDO O QUE O FATURAMENTO PRECISA, NUMA CONSULTA SÓ (só leitura)
--    pedidos em aberto do ERP · produtos comerciais (PA → massa) · fichas (rendimento em pacotes) ·
--    programação de HOJE (bateladas programadas, finalizadas e pacotes já produzidos, destino) · ordem salva
create or replace function public.faturamento_dados()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_hoje date := public._hoje(); r jsonb;
begin
  if not (public.usuario_ativo() and public.pode('faturamento')) then raise exception 'Sem permissão para o faturamento.'; end if;
  with prog as (
    select g.id, g.ficha_id, g.quantidade, g.produto_comercial_id, g.finalizada_em,
           count(b.id) filter (where b.situacao = 'finalizada') fin,
           count(b.id) filter (where b.situacao = 'em_producao') batendo,
           coalesce(sum(coalesce(b.quantidade_produzida, b.rendimento_padrao)) filter (where b.situacao = 'finalizada'), 0) produzido
      from public.programacoes g left join public.bateladas b on b.programacao_id = g.id
     where g.data = v_hoje and g.situacao = 'ativa'
     group by g.id),
  ult as (select o.ordem, o.criado_em, p.nome from public.faturamento_ordens o left join public.perfis p on p.user_id = o.criado_por
           order by o.id desc limit 1)
  select jsonb_build_object(
    'hoje', v_hoje,
    'pedidos', coalesce((select jsonb_agg(jsonb_build_object(
        'empresa', e.empresa, 'numero', e.numero, 'data', e.data_venda, 'romaneio', e.romaneio,
        'cliente_codigo', e.cliente_codigo, 'cliente', coalesce(nullif(btrim(e.cliente_fantasia), ''), e.cliente_nome, e.cliente_codigo),
        'cliente_nome', e.cliente_nome, 'rede', e.rede_nome, 'cidade', e.cidade, 'uf', e.uf,
        'produto_codigo', e.produto_codigo, 'produto_nome', e.produto_nome, 'grupo', e.grupo_nome,
        'quantidade', e.quantidade, 'valor', e.valor_total, 'vendedor', e.funcionario_nome) order by e.data_venda, e.numero)
      from public.erp_pedidos_itens e where e.removido_em is null), '[]'::jsonb),
    'produtos', coalesce((select jsonb_agg(jsonb_build_object('id', pc.id, 'codigo', pc.codigo, 'nome', pc.nome, 'ficha_id', pc.ficha_id, 'peso_g', pc.peso_pacote_g))
      from public.produtos_comerciais pc where pc.ativo), '[]'::jsonb),
    'fichas', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'codigo', f.codigo, 'nome', f.nome,
        'rendimento', f.rendimento_qtd, 'unidade', f.rendimento_unidade))
      from public.fichas_tecnicas f
     where f.id in (select ficha_id from public.produtos_comerciais where ativo and ficha_id is not null union select ficha_id from prog)), '[]'::jsonb),
    'programacao', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'ficha_id', g.ficha_id, 'receitas', g.quantidade,
        'destino_id', g.produto_comercial_id, 'encerrada', g.finalizada_em is not null,
        'finalizadas', g.fin, 'batendo', g.batendo, 'produzido', g.produzido)) from prog g), '[]'::jsonb),
    'ordem', (select jsonb_build_object('lista', u.ordem, 'em', u.criado_em, 'por', u.nome) from ult u),
    'historico', coalesce((select jsonb_agg(jsonb_build_object('em', h.criado_em, 'por', h.nome, 'itens', h.n) order by h.criado_em desc)
      from (select o.criado_em, p.nome, jsonb_array_length(o.ordem) n from public.faturamento_ordens o
              left join public.perfis p on p.user_id = o.criado_por order by o.id desc limit 15) h), '[]'::jsonb),
    'sincronizado_em', (select max(s.criado_em) from public.erp_sincronizacoes s where s.erro is null),
    'pode_ordenar', public.pode('faturamento_ordem')
  ) into r;
  return r;
end $$;
revoke execute on function public.faturamento_dados() from public, anon;
grant execute on function public.faturamento_dados() to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.33.0', 'Módulo Faturamento: pedidos pendentes, o que dá para faturar hoje e simulação da ordem')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Permissão do faturamento' as verificacao,
       case when pg_get_functiondef('public.pode(text)'::regprocedure) like '%''faturamento_ordem''%' then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Ordem da simulação protegida (RLS) e auditada',
       case when exists (select 1 from pg_class where relname = 'faturamento_ordens' and relrowsecurity and relforcerowsecurity)
             and exists (select 1 from pg_trigger where tgname = 'aud' and tgrelid = 'public.faturamento_ordens'::regclass)
             and not has_table_privilege('authenticated', 'public.faturamento_ordens', 'insert') then 'OK' else 'ATENÇÃO' end
union all
select 'Consulta do faturamento',
       case when to_regprocedure('public.faturamento_dados()') is not null and to_regprocedure('public.faturamento_salvar_ordem(jsonb)') is not null then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.33.0') then 'OK (2.33.0)' else 'ATENÇÃO' end;
