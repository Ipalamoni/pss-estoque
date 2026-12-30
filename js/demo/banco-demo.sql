-- simulação mínima do Supabase (papéis e auth) — só na demonstração
create role anon nologin; create role authenticated nologin; create role service_role nologin;
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb, created_at timestamptz default now());
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select '{}'::jsonb $$;


-- =====================================================================
-- Sistema de Compras e Estoque PSS
-- Arquivo 01 de 04: ESTRUTURA (tabelas)
-- Rodar no Supabase: SQL Editor -> New query -> colar tudo -> Run
-- Ordem: 01_estrutura, 02_seguranca, 03_funcoes, 04_dados_iniciais
-- =====================================================================

-- ---------------------------------------------------------------------
-- PERFIS: um registro por usuário de login (Supabase Auth)
-- ---------------------------------------------------------------------
create table if not exists public.perfis (
  user_id     uuid primary key references auth.users(id) on delete cascade,
  usuario     text not null unique,              -- login curto (ex.: carlos)
  nome        text not null,                     -- nome para exibir
  funcao      text,                              -- função/cargo (ex.: Engenheiro de produção)
  papeis      text[] not null default '{}'         -- uma pessoa pode ter mais de um papel
              check (papeis <@ array['admin','comprador','almoxarifado','recebimento',
                                     'pesagem','engenharia','diretoria','financeiro',
                                     'faturamento']::text[]),
  ativo       boolean not null default false,
  criado_em   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- PARÂMETROS GERAIS (chave/valor)
-- ---------------------------------------------------------------------
create table if not exists public.parametros (
  chave       text primary key,
  valor       text,
  descricao   text
);

-- ---------------------------------------------------------------------
-- FORNECEDORES
-- ---------------------------------------------------------------------
create table if not exists public.fornecedores (
  id                  bigint generated always as identity primary key,
  nome                text not null,                 -- nome fantasia (o que aparece nas telas)
  razao_social        text,
  tipo_pessoa         text not null default 'PJ' check (tipo_pessoa in ('PJ','PF')),  -- PJ = jurídica (CNPJ) · PF = física (CPF)
  cnpj                text,                          -- CNPJ ou CPF, SEM pontuação (a tela formata)
  inscricao_estadual  text,
  contato             text,
  telefone            text,
  whatsapp            text,
  email               text,
  endereco            text,                          -- rua, número, complemento
  bairro              text,
  cidade              text,
  uf                  text,
  cep                 text,
  condicao_pagamento  text,                          -- condição padrão (vem no pedido)
  prazo_entrega_dias  integer,
  observacao          text,
  ativo               boolean not null default true,
  criado_em           timestamptz not null default now(),
  atualizado_em       timestamptz,
  atualizado_por      uuid references auth.users(id)
);

-- ---------------------------------------------------------------------
-- PRODUTOS
-- id     = código interno (nunca muda, amarra todo o histórico)
-- codigo = código gerencial (pode ser trocado pelo admin/comprador)
-- saldo e custo_medio só são alterados pelas funções de movimentação
-- ---------------------------------------------------------------------
create table if not exists public.produtos (
  id                    bigint generated always as identity primary key,
  codigo                text not null unique,
  codigo_erp            text,                          -- código do mesmo produto no ERP (para conciliar)
  descricao             text not null,
  categoria             text not null check (categoria in
                          ('materia_prima','embalagem','escritorio','limpeza','outros')),
  grupo                 text,                          -- ex.: Farinha, Fermento, Melhorador, Bobina
  classificacao         text,                          -- ex.: A, B, C, D (farinha mais forte/fraca)
  marca                 text,                          -- ex.: Coamo, Moinho X
  unidade_estoque       text not null,                 -- kg, g, L, un, m...
  unidade_compra        text,                          -- saco, caixa, bobina...
  fator_compra          numeric(14,4) not null default 1 check (fator_compra > 0),
  estoque_minimo        numeric(14,4),                 -- mínimo DEFINIDO (digitado)
  prazo_entrega_dias    integer,                       -- prazo padrão (usado até ter histórico)
  fornecedor_padrao_id  bigint references public.fornecedores(id),
  observacao            text,
  ativo                 boolean not null default true,
  saldo                 numeric(14,4) not null default 0,
  custo_medio           numeric(16,6) not null default 0,
  criado_em             timestamptz not null default now(),
  atualizado_em         timestamptz,
  atualizado_por        uuid references auth.users(id)
);

-- ---------------------------------------------------------------------
-- FICHAS TÉCNICAS (receitas) e seus itens
-- quantidade do item = quantidade por 1 receita, na unidade de estoque
-- ---------------------------------------------------------------------
create table if not exists public.fichas_tecnicas (
  id            bigint generated always as identity primary key,
  codigo        text not null unique,                -- código da receita (ex.: R001)
  nome          text not null,
  produto_final text,
  rendimento    text,                                -- texto livre (ex.: 180 pacotes)
  rendimento_qtd     numeric(12,3) check (rendimento_qtd is null or rendimento_qtd > 0),  -- quanto 1 receita rende
  rendimento_unidade text,                           -- unidade do rendimento (pacotes, unidades...)
  observacao    text,
  ativo         boolean not null default true,
  criado_em     timestamptz not null default now(),
  atualizado_em   timestamptz,
  atualizado_por  uuid references auth.users(id)
);

-- Histórico legível de cada alteração de ficha técnica (quem, quando, o quê)
create table if not exists public.fichas_historico (
  id          bigint generated always as identity primary key,
  ficha_id    bigint not null references public.fichas_tecnicas(id),
  data_hora   timestamptz not null default now(),
  usuario_id  uuid references auth.users(id),
  descricao   text not null
);

create table if not exists public.ficha_itens (
  id          bigint generated always as identity primary key,
  ficha_id    bigint not null references public.fichas_tecnicas(id),
  produto_id  bigint not null references public.produtos(id),
  quantidade  numeric(14,4) not null check (quantidade > 0)
);

-- ---------------------------------------------------------------------
-- PEDIDOS DE COMPRA e itens
-- ---------------------------------------------------------------------
create table if not exists public.pedidos (
  id                 bigint generated always as identity primary key,  -- nº do pedido (PC-000001)
  fornecedor_id      bigint not null references public.fornecedores(id),
  data_pedido        date not null,
  previsao_entrega   date,
  condicao_pagamento text,
  observacao         text,
  status             text not null default 'aberto'
                     check (status in ('aberto','parcial','recebido','cancelado','encerrado')),
  motivo_cancelamento text,
  comprador_id       uuid references auth.users(id),       -- quem criou
  -- FINANCEIRO: previsão de pagamento e controle do lançamento no contas a pagar
  previsao_pagamento date,
  fin_lancado        boolean not null default false,
  fin_lancado_em     timestamptz,
  fin_lancado_por    uuid references auth.users(id),
  fin_obs            text,
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz,
  atualizado_por     uuid references auth.users(id)
);

create table if not exists public.pedido_itens (
  id                 bigint generated always as identity primary key,
  pedido_id          bigint not null references public.pedidos(id),
  produto_id         bigint not null references public.produtos(id),
  quantidade         numeric(14,4) not null check (quantidade > 0),  -- na unidade informada
  unidade            text not null,
  quantidade_base    numeric(14,4) not null,                           -- na unidade de estoque
  preco_unitario     numeric(16,6) not null default 0,                 -- por unidade informada
  valor_total        numeric(16,2) not null default 0,
  qtd_recebida_base  numeric(14,4) not null default 0
);

-- ---------------------------------------------------------------------
-- RECEBIMENTOS (cabeçalho; os itens viram movimentos tipo 'entrada')
-- ---------------------------------------------------------------------
create table if not exists public.recebimentos (
  id             bigint generated always as identity primary key,
  data_hora      timestamptz not null default now(),
  pedido_id      bigint references public.pedidos(id),
  fornecedor_id  bigint references public.fornecedores(id),
  nota_fiscal    text,
  divergencia    boolean not null default false,  -- veio diferente do pedido (quantidade, preço, item)
  divergencia_detalhe text,                        -- descrição automática da diferença
  comprador_avisado   boolean not null default false,  -- quem recebeu disse que avisou o comprador
  ciente_por     uuid references auth.users(id),  -- comprador que deu "estou ciente"
  ciente_em      timestamptz,
  ciente_obs     text,
  observacao     text,                            -- ressalva de quem recebeu
  usuario_id     uuid references auth.users(id)   -- quem recebeu
);

-- ---------------------------------------------------------------------
-- PROGRAMAÇÃO DE PRODUÇÃO: o engenheiro programa quantas receitas fazer
-- em cada dia; a pesagem dá baixa (producoes.programacao_id).
-- Nada é apagado: o que não foi feito fica pendente no dia (histórico).
-- itens_alterados = receita alterada SÓ nesta programação (por 1 receita):
--   [{"produto_id": 1, "quantidade": 50, "unidade": "kg"}, ...]
-- ---------------------------------------------------------------------
create table if not exists public.programacoes (
  id               bigint generated always as identity primary key,
  data             date not null,
  ficha_id         bigint not null references public.fichas_tecnicas(id),
  quantidade       numeric(10,3) not null check (quantidade > 0),   -- nº de receitas programadas
  itens_alterados  jsonb,
  observacao       text,
  situacao         text not null default 'ativa' check (situacao in ('ativa','cancelada')),
  cancelado_motivo text,
  criado_por       uuid references auth.users(id),
  criado_em        timestamptz not null default now(),
  atualizado_em    timestamptz,
  atualizado_por   uuid references auth.users(id),
  -- a engenharia confere com a pesagem e FINALIZA (depois disso não há mais baixa)
  finalizada_em    timestamptz,
  finalizada_por   uuid references auth.users(id),
  finalizada_obs   text
);
create index if not exists programacoes_data_idx on public.programacoes (data);

-- ---------------------------------------------------------------------
-- PRODUÇÕES (saída por ficha técnica)
-- ---------------------------------------------------------------------
create table if not exists public.producoes (
  id            bigint generated always as identity primary key,
  data_hora     timestamptz not null default now(),
  ficha_id      bigint not null references public.fichas_tecnicas(id),
  multiplicador numeric(10,3) not null check (multiplicador > 0),
  alterada      boolean not null default false,
  observacao    text,
  programacao_id bigint references public.programacoes(id),   -- baixa de uma programação (opcional)
  usuario_id    uuid references auth.users(id)
);
create index if not exists producoes_prog_idx on public.producoes (programacao_id);

-- ---------------------------------------------------------------------
-- INVENTÁRIOS (contagens)
-- ---------------------------------------------------------------------
create table if not exists public.inventarios (
  id          bigint generated always as identity primary key,
  data_hora   timestamptz not null default now(),
  observacao  text,
  usuario_id  uuid references auth.users(id)
);

create table if not exists public.inventario_itens (
  id             bigint generated always as identity primary key,
  inventario_id  bigint not null references public.inventarios(id),
  produto_id     bigint not null references public.produtos(id),
  saldo_sistema  numeric(14,4) not null,
  contado        numeric(14,4) not null,
  diferenca      numeric(14,4) not null,
  motivo         text check (motivo in ('extravio','perda','vencido','avariado','outros')),
  observacao     text
);

-- ---------------------------------------------------------------------
-- MOVIMENTOS: o "extrato" do estoque. NUNCA é alterado nem apagado.
-- quantidade: positiva = entra, negativa = sai (sempre na unidade de estoque)
-- correção = nova linha tipo 'correcao' apontando para a linha original
-- ---------------------------------------------------------------------
create table if not exists public.movimentos (
  id                bigint generated always as identity primary key,
  data_hora         timestamptz not null default now(),
  produto_id        bigint not null references public.produtos(id),
  tipo              text not null check (tipo in ('implantacao','entrada','saida_receita',
                      'saida_avulsa','saida_almox','inventario','correcao')),
  quantidade        numeric(14,4) not null,
  qtd_informada     numeric(14,4),
  unidade_informada text,
  custo_unitario    numeric(16,6) not null default 0,
  valor             numeric(16,2) not null default 0,
  saldo_apos        numeric(14,4) not null,
  motivo            text,
  observacao        text,
  destino           text,
  usuario_id        uuid references auth.users(id),
  recebimento_id    bigint references public.recebimentos(id),
  pedido_item_id    bigint references public.pedido_itens(id),
  producao_id       bigint references public.producoes(id),
  inventario_id     bigint references public.inventarios(id),
  corrige_id        bigint references public.movimentos(id)
);

create index if not exists movimentos_data_idx    on public.movimentos (data_hora);
create index if not exists movimentos_produto_idx on public.movimentos (produto_id, data_hora);
create index if not exists movimentos_corrige_idx on public.movimentos (corrige_id);
create index if not exists movimentos_pitem_idx   on public.movimentos (pedido_item_id);
create index if not exists pedido_itens_ped_idx   on public.pedido_itens (pedido_id);
create index if not exists ficha_itens_ficha_idx  on public.ficha_itens (ficha_id);

-- ---------------------------------------------------------------------
-- AUDITORIA: registro de toda alteração em cadastros, pedidos e perfis
-- ---------------------------------------------------------------------
create table if not exists public.auditoria (
  id           bigint generated always as identity primary key,
  data_hora    timestamptz not null default now(),
  usuario_id   uuid,
  tabela       text not null,
  registro_id  text,
  acao         text not null,
  antes        jsonb,
  depois       jsonb
);
create index if not exists auditoria_data_idx on public.auditoria (data_hora);

-- ---------------------------------------------------------------------
-- ACESSOS: entradas no sistema, "ver como" do administrador, troca de senha
-- (só o administrador lê; ninguém altera nem apaga)
-- ---------------------------------------------------------------------
create table if not exists public.acessos (
  id          bigint generated always as identity primary key,
  data_hora   timestamptz not null default now(),
  usuario_id  uuid references auth.users(id) default auth.uid(),
  evento      text not null check (evento in ('entrada','saida','ver_como','senha_trocada','usuario_criado','senha_redefinida','usuario_bloqueado','usuario_desbloqueado')),
  detalhe     text,
  agente      text
);
create index if not exists acessos_data_idx on public.acessos (data_hora);

-- ---------------------------------------------------------------------
-- VERSÃO DO BANCO: cada atualização (sql/atualizacoes/NNN_*.sql) grava uma linha
-- ---------------------------------------------------------------------
create table if not exists public.versao_banco (
  versao      text primary key,
  descricao   text,
  aplicada_em timestamptz not null default now()
);
insert into public.versao_banco (versao, descricao) values ('1.0.0', 'Instalação inicial'),
  ('1.1.0', 'Financeiro (contas a pagar dos pedidos), previsão de produção e perfil faturamento'),
  ('1.2.0', 'Gestão de custos (último custo e custo médio; fichas com custo) e últimas compras')
on conflict (versao) do nothing;


-- =====================================================================
-- Sistema de Compras e Estoque PSS
-- Arquivo 02 de 04: SEGURANÇA (permissões, regras RLS, auditoria)
-- =====================================================================
-- Princípio: os usuários do app só podem LER as tabelas.
-- Toda gravação passa por funções do banco (arquivo 03), que conferem
-- o papel de quem está logado antes de gravar. Ninguém consegue alterar
-- ou apagar movimentos, nem mexer em saldo/custo direto na tabela.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Funções auxiliares de permissão
-- ---------------------------------------------------------------------
create or replace function public.meus_papeis()
returns text[] language sql stable security definer set search_path = public as $$
  select coalesce((select papeis from public.perfis where user_id = auth.uid() and ativo), '{}'::text[])
$$;

create or replace function public.usuario_ativo()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis
                 where user_id = auth.uid() and ativo and cardinality(papeis) > 0)
$$;

-- Acesso amplo = qualquer papel da operação. Financeiro e faturamento NÃO têm:
-- o banco só entrega a eles as tabelas de que precisam (ver regras de leitura abaixo).
create or replace function public.acesso_amplo()
returns boolean language sql stable security definer set search_path = public as $$
  select public.usuario_ativo() and public.meus_papeis() &&
         array['admin','comprador','almoxarifado','recebimento','pesagem','engenharia','diretoria']::text[]
$$;

-- Matriz de permissões: ação -> papéis que podem executá-la (basta a pessoa ter UM deles)
-- (a mesma matriz existe no app, em js/util.js, só para esconder botões)
create or replace function public.pode(p_acao text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.meus_papeis() && (case p_acao
    when 'cadastro_produto'    then array['admin','comprador']
    when 'cadastro_fornecedor' then array['admin','comprador']
    when 'ficha_tecnica'       then array['admin','engenharia']
    when 'pedido'              then array['admin','comprador']
    when 'recebimento'         then array['admin','almoxarifado','recebimento']
    when 'saida_receita'       then array['admin','pesagem','almoxarifado']
    when 'saida_avulsa'        then array['admin','pesagem','almoxarifado']
    when 'saida_almox'         then array['admin','almoxarifado','recebimento']
    when 'inventario'          then array['admin','almoxarifado','recebimento']
    when 'corrigir'            then array['admin','almoxarifado']
    when 'implantacao'         then array['admin']
    when 'contagem_inicial'    then array['admin','almoxarifado']
    when 'usuarios'            then array['admin']
    when 'parametros'          then array['admin']
    when 'auditoria'           then array['admin','diretoria']
    when 'importacao'          then array['admin']
    when 'programacao'         then array['admin','engenharia']
    when 'financeiro'          then array['admin','financeiro']
    when 'data_pagamento'      then array['admin','comprador','financeiro']
    when 'previsao_producao'   then array['admin','engenharia','diretoria','financeiro','faturamento']
    when 'custos'              then array['admin']
    else array[]::text[] end)::text[], false)
$$;

-- ---------------------------------------------------------------------
-- Permissões das tabelas: tirar tudo de todos e liberar só LEITURA
-- ---------------------------------------------------------------------
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
grant usage on schema public to authenticated;
grant select on all tables in schema public to authenticated;

-- Novas tabelas criadas no futuro também não ficam abertas por padrão
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke execute on functions from public, anon;

-- ---------------------------------------------------------------------
-- RLS (Row Level Security): ligada em todas as tabelas
-- Leitura: só usuário logado, ativo e com papel definido
-- (a auditoria também é visível a todos os ativos, para mostrar "quem alterou")
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['perfis','parametros','fornecedores','produtos','fichas_tecnicas',
    'fichas_historico','ficha_itens','pedidos','pedido_itens','recebimentos','programacoes','producoes','inventarios',
    'inventario_itens','movimentos','auditoria']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('drop policy if exists leitura on public.%I', t);
    if t = 'perfis' then
      -- cada um sempre enxerga o próprio perfil (para o app saber se está inativo)
      execute format('create policy leitura on public.%I for select to authenticated using (public.usuario_ativo() or user_id = auth.uid())', t);
    elsif t = 'parametros' then
      execute format('create policy leitura on public.%I for select to authenticated using (public.usuario_ativo())', t);
    elsif t in ('pedidos','pedido_itens','recebimentos','fornecedores','produtos') then
      -- o financeiro precisa dos pedidos (e dos nomes de fornecedor/produto); o faturamento não
      execute format('create policy leitura on public.%I for select to authenticated using (public.acesso_amplo() or (public.usuario_ativo() and ''financeiro'' = any(public.meus_papeis())))', t);
    else
      -- estoque, produção, fichas, inventário, movimentos e auditoria: só papéis da operação
      execute format('create policy leitura on public.%I for select to authenticated using (public.acesso_amplo())', t);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- AUDITORIA automática (gatilho genérico)
-- argumentos do gatilho = colunas a ignorar (ex.: saldo, que muda a cada movimento)
-- ---------------------------------------------------------------------
create or replace function public.auditar()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_antes  jsonb := case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) end;
  v_depois jsonb := case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) end;
  v_col    text;
  v_a jsonb; v_d jsonb;
begin
  if tg_op = 'UPDATE' then
    v_a := v_antes; v_d := v_depois;
    if tg_nargs > 0 then
      foreach v_col in array tg_argv loop
        v_a := v_a - v_col; v_d := v_d - v_col;
      end loop;
    end if;
    if v_a = v_d then return new; end if;   -- só mudou coluna ignorada
  end if;
  insert into public.auditoria (usuario_id, tabela, registro_id, acao, antes, depois)
  values (auth.uid(), tg_table_name,
          coalesce(v_depois->>'id', v_antes->>'id', v_depois->>'user_id', v_antes->>'user_id', v_depois->>'chave', v_antes->>'chave'),
          tg_op, v_antes, v_depois);
  return coalesce(new, old);
end $$;

drop trigger if exists aud on public.perfis;
create trigger aud after insert or update or delete on public.perfis
  for each row execute function public.auditar();
drop trigger if exists aud on public.parametros;
create trigger aud after insert or update or delete on public.parametros
  for each row execute function public.auditar();
drop trigger if exists aud on public.fornecedores;
create trigger aud after insert or update or delete on public.fornecedores
  for each row execute function public.auditar();
drop trigger if exists aud on public.produtos;
create trigger aud after insert or update or delete on public.produtos
  for each row execute function public.auditar('saldo','custo_medio');
drop trigger if exists aud on public.fichas_tecnicas;
create trigger aud after insert or update or delete on public.fichas_tecnicas
  for each row execute function public.auditar();
drop trigger if exists aud on public.ficha_itens;
create trigger aud after insert or update or delete on public.ficha_itens
  for each row execute function public.auditar();
drop trigger if exists aud on public.pedidos;
create trigger aud after insert or update or delete on public.pedidos
  for each row execute function public.auditar('status');
drop trigger if exists aud on public.pedido_itens;
create trigger aud after insert or update or delete on public.pedido_itens
  for each row execute function public.auditar('qtd_recebida_base');
drop trigger if exists aud on public.recebimentos;
create trigger aud after insert or update or delete on public.recebimentos
  for each row execute function public.auditar();
drop trigger if exists aud on public.programacoes;
create trigger aud after insert or update or delete on public.programacoes
  for each row execute function public.auditar();

-- ---------------------------------------------------------------------
-- BLINDAGEM extra: movimentos, auditoria e itens de inventário
-- não aceitam UPDATE nem DELETE de ninguém (nem das funções)
-- ---------------------------------------------------------------------
create or replace function public.bloquear_alteracao()
returns trigger language plpgsql as $$
begin
  raise exception 'Registro protegido: % não pode ser alterado nem apagado. Use uma correção.', tg_table_name;
end $$;

drop trigger if exists protege on public.movimentos;
create trigger protege before update or delete on public.movimentos
  for each row execute function public.bloquear_alteracao();
drop trigger if exists protege on public.auditoria;
create trigger protege before update or delete on public.auditoria
  for each row execute function public.bloquear_alteracao();
drop trigger if exists protege on public.fichas_historico;
create trigger protege before update or delete on public.fichas_historico
  for each row execute function public.bloquear_alteracao();
drop trigger if exists protege on public.inventario_itens;
create trigger protege before update or delete on public.inventario_itens
  for each row execute function public.bloquear_alteracao();

-- ---------------------------------------------------------------------
-- Novo login criado no painel do Supabase -> cria o perfil (inativo)
-- O administrador ativa e escolhe o papel na tela "Usuários" do app.
-- ---------------------------------------------------------------------
create or replace function public.novo_usuario()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.perfis (user_id, usuario, nome, papeis, ativo)
  values (new.id,
          lower(split_part(new.email, '@', 1)),
          coalesce(new.raw_user_meta_data->>'nome', split_part(new.email, '@', 1)),
          '{}', false)
  on conflict (user_id) do nothing;
  return new;
end $$;

drop trigger if exists ao_criar_usuario on auth.users;
create trigger ao_criar_usuario after insert on auth.users
  for each row execute function public.novo_usuario();

-- ---------------------------------------------------------------------
-- NADA SE EXCLUI: cadastros, pedidos, recebimentos, produções e
-- programações não aceitam DELETE (só inativar / cancelar)
-- ---------------------------------------------------------------------
create or replace function public.bloquear_exclusao()
returns trigger language plpgsql as $$
begin
  raise exception 'Registro protegido: % não pode ser excluído. Inative ou cancele.', tg_table_name;
end $$;
do $$
declare t text;
begin
  foreach t in array array['fornecedores','produtos','fichas_tecnicas','pedidos','recebimentos','producoes','programacoes','perfis']
  loop
    execute format('drop trigger if exists sem_exclusao on public.%I', t);
    execute format('create trigger sem_exclusao before delete on public.%I for each row execute function public.bloquear_exclusao()', t);
  end loop;
end $$;
-- produções também não mudam depois de lançadas
drop trigger if exists protege on public.producoes;
create trigger protege before update on public.producoes
  for each row execute function public.bloquear_alteracao();

-- acessos: só o administrador lê; versão do banco: todos os ativos leem
alter table public.acessos enable row level security;
alter table public.acessos force row level security;
revoke all on public.acessos from anon, authenticated;
grant select on public.acessos to authenticated;
drop policy if exists ler on public.acessos;
create policy ler on public.acessos for select to authenticated using ('admin' = any(public.meus_papeis()));
drop trigger if exists protege on public.acessos;
create trigger protege before update or delete on public.acessos for each row execute function public.bloquear_alteracao();

alter table public.versao_banco enable row level security;
alter table public.versao_banco force row level security;
revoke all on public.versao_banco from anon, authenticated;
grant select on public.versao_banco to authenticated;
drop policy if exists ler on public.versao_banco;
create policy ler on public.versao_banco for select to authenticated using (public.usuario_ativo());

-- ---------------------------------------------------------------------
-- Função "admin-usuarios" (servidor): a chave secreta (service_role) só
-- precisa LER perfis e GRAVAR o registro de acessos. Necessário quando o
-- projeto foi criado sem "Automatically expose new tables" (recomendado).
-- ---------------------------------------------------------------------
grant usage on schema public to service_role;
grant select on public.perfis to service_role;
grant insert on public.acessos to service_role;


-- =====================================================================
-- Sistema de Compras e Estoque PSS
-- Arquivo 03 de 04: FUNÇÕES (todas as gravações passam por aqui)
-- =====================================================================

-- ---------------------------------------------------------------------
-- Utilitários internos
-- ---------------------------------------------------------------------
create or replace function public._hoje()
returns date language sql stable as $$
  select (now() at time zone 'America/Sao_Paulo')::date
$$;

create or replace function public._param(p_chave text)
returns text language sql stable security definer set search_path = public as $$
  select valor from public.parametros where chave = p_chave
$$;

create or replace function public._exigir(p_acao text)
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not public.pode(p_acao) then
    raise exception 'Sem permissão para esta ação (%).', p_acao using errcode = '42501';
  end if;
end $$;

create or replace function public._texto(p jsonb, p_campo text)
returns text language sql immutable as $$
  select nullif(btrim(p->>p_campo), '')
$$;

-- CNPJ / CPF: guarda sem pontuação (só números; no CNPJ novo, letras maiúsculas e números)
create or replace function public._doc_limpo(p text)
returns text language sql immutable as $$
  select nullif(upper(regexp_replace(coalesce(p,''), '[^0-9A-Za-z]', '', 'g')), '')
$$;

-- CNPJ válido (numérico ou alfanumérico, regra da Receita a partir de jul/2026):
-- 12 posições com 0-9 ou A-Z + 2 dígitos verificadores (módulo 11, valor = código ASCII − 48)
create or replace function public._cnpj_valido(p text)
returns boolean language plpgsql immutable as $$
declare d text := public._doc_limpo(p); s int; i int; dv int;
        w1 int[] := array[5,4,3,2,9,8,7,6,5,4,3,2];
        w2 int[] := array[6,5,4,3,2,9,8,7,6,5,4,3,2];
begin
  if d is null or d !~ '^[0-9A-Z]{12}[0-9]{2}$' or d = repeat(substr(d,1,1), 14) then return false; end if;
  s := 0;
  for i in 1..12 loop s := s + (ascii(substr(d,i,1)) - 48) * w1[i]; end loop;
  dv := case when s % 11 < 2 then 0 else 11 - s % 11 end;
  if dv <> substr(d,13,1)::int then return false; end if;
  s := 0;
  for i in 1..13 loop s := s + (ascii(substr(d,i,1)) - 48) * w2[i]; end loop;
  dv := case when s % 11 < 2 then 0 else 11 - s % 11 end;
  return dv = substr(d,14,1)::int;
end $$;

-- CPF válido: 11 números + 2 dígitos verificadores (módulo 11)
create or replace function public._cpf_valido(p text)
returns boolean language plpgsql immutable as $$
declare d text := public._doc_limpo(p); s int; i int; dv int;
begin
  if d is null or d !~ '^[0-9]{11}$' or d = repeat(substr(d,1,1), 11) then return false; end if;
  s := 0;
  for i in 1..9 loop s := s + substr(d,i,1)::int * (11 - i); end loop;
  dv := (s * 10) % 11; if dv = 10 then dv := 0; end if;
  if dv <> substr(d,10,1)::int then return false; end if;
  s := 0;
  for i in 1..10 loop s := s + substr(d,i,1)::int * (12 - i); end loop;
  dv := (s * 10) % 11; if dv = 10 then dv := 0; end if;
  return dv = substr(d,11,1)::int;
end $$;

-- CNPJ / CPF formatado (00.000.000/0000-00 · 000.000.000-00) — usado em mensagens
create or replace function public._doc_formatado(p text)
returns text language sql immutable as $$
  select case
    when length(public._doc_limpo(p)) = 14 then regexp_replace(public._doc_limpo(p), '^(..)(...)(...)(....)(..)$', '\1.\2.\3/\4-\5')
    when length(public._doc_limpo(p)) = 11 then regexp_replace(public._doc_limpo(p), '^(...)(...)(...)(..)$', '\1.\2.\3-\4')
    else p end
$$;

-- Formata número no padrão brasileiro para textos de histórico (5 / 0,5 / 4,25)
create or replace function public._fmt(v numeric)
returns text language sql immutable as $$
  select replace(rtrim(rtrim(to_char(round(v, 3), 'FM999999990.000'), '0'), '.'), '.', ',')
$$;
create or replace function public._fmt2(v numeric)
returns text language sql immutable as $$
  select replace(to_char(round(v, 2), 'FM999999990.00'), '.', ',')
$$;

-- Plural da unidade conforme a quantidade (1 saco, 2 sacos; kg/g/L não mudam)
create or replace function public._un(p_un text, v numeric)
returns text language sql immutable as $$
  select case
    when p_un is null then ''
    when lower(p_un) in ('kg','g','l','ml','un','m','cx','pct','mg','t') then p_un
    when abs(v) > 0 and abs(v) < 2 then p_un   -- menos de 2 fica no singular
    when p_un ~ 'ão$' then regexp_replace(p_un, 'ão$', 'ões')
    when p_un ~ '[aeiouáéíóúâêô]$' then p_un || 's'
    when p_un ~ 'l$' then regexp_replace(p_un, 'l$', 'is')
    when p_un ~ '[rzs]$' then p_un || 'es'
    else p_un || 's' end
$$;

-- Fator para converter a unidade informada na unidade de estoque
create or replace function public._fator(p_produto bigint, p_unidade text)
returns numeric language plpgsql stable security definer set search_path = public as $$
declare v public.produtos;
begin
  select * into v from public.produtos where id = p_produto;
  if not found then raise exception 'Produto % não encontrado.', p_produto; end if;
  if p_unidade is null or p_unidade = v.unidade_estoque then return 1; end if;
  if p_unidade = v.unidade_compra then return v.fator_compra; end if;
  if lower(v.unidade_estoque) = 'kg' and lower(p_unidade) = 'g'  then return 0.001; end if;
  if lower(v.unidade_estoque) = 'g'  and lower(p_unidade) = 'kg' then return 1000; end if;
  if lower(v.unidade_estoque) = 'l'  and lower(p_unidade) = 'ml' then return 0.001; end if;
  if lower(v.unidade_estoque) = 'ml' and lower(p_unidade) = 'l'  then return 1000; end if;
  raise exception 'Unidade "%" não serve para o produto % (%).', p_unidade, v.codigo, v.descricao;
end $$;

-- ---------------------------------------------------------------------
-- MOTOR DO ESTOQUE: grava 1 movimento e atualiza saldo e custo médio
-- p_qtd na unidade de estoque (+ entra, - sai)
-- p_custo = custo por unidade de estoque (só para entradas com custo)
-- ---------------------------------------------------------------------
create or replace function public._movimentar(p_produto bigint, p_tipo text, p_qtd numeric,
                                              p_custo numeric, p_extra jsonb default '{}'::jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  v public.produtos;
  v_custo_mov numeric;
  v_novo_medio numeric;
  v_base numeric;
  v_id bigint;
begin
  if p_qtd is null or p_qtd = 0 then
    raise exception 'Quantidade zerada não gera movimento.';
  end if;
  select * into v from public.produtos where id = p_produto for update;
  if not found then raise exception 'Produto % não encontrado.', p_produto; end if;

  if coalesce(public._param('permitir_saldo_negativo'), 'sim') = 'nao'
     and v.saldo + p_qtd < 0 then
    raise exception 'Saldo insuficiente de % (%): saldo % %, saída de % %.',
      v.codigo, v.descricao, round(v.saldo, 3), v.unidade_estoque, round(-p_qtd, 3), v.unidade_estoque;
  end if;

  v_novo_medio := v.custo_medio;
  if p_custo is not null and p_custo >= 0 then
    v_custo_mov := p_custo;
    v_base := greatest(v.saldo, 0);
    if v_base + p_qtd > 0 then
      v_novo_medio := (v_base * v.custo_medio + p_qtd * p_custo) / (v_base + p_qtd);
    end if;
    if v_novo_medio < 0 or (v.saldo <= 0 and p_qtd > 0) then
      v_novo_medio := case when p_qtd > 0 then p_custo else v.custo_medio end;
    end if;
  else
    v_custo_mov := v.custo_medio;
  end if;

  update public.produtos
     set saldo = saldo + p_qtd, custo_medio = round(v_novo_medio, 6)
   where id = p_produto;

  insert into public.movimentos (produto_id, tipo, quantidade, qtd_informada, unidade_informada,
      custo_unitario, valor, saldo_apos, motivo, observacao, destino, usuario_id,
      recebimento_id, pedido_item_id, producao_id, inventario_id, corrige_id)
  values (p_produto, p_tipo, p_qtd,
      (p_extra->>'qtd_informada')::numeric, p_extra->>'unidade_informada',
      round(v_custo_mov, 6), round(p_qtd * v_custo_mov, 2), v.saldo + p_qtd,
      public._texto(p_extra, 'motivo'), public._texto(p_extra, 'observacao'),
      public._texto(p_extra, 'destino'), auth.uid(),
      (p_extra->>'recebimento_id')::bigint, (p_extra->>'pedido_item_id')::bigint,
      (p_extra->>'producao_id')::bigint, (p_extra->>'inventario_id')::bigint,
      (p_extra->>'corrige_id')::bigint)
  returning id into v_id;
  return v_id;
end $$;

create or replace function public._atualizar_status_pedido(p_pedido bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_status text; v_total int; v_completos int; v_algum int;
begin
  select status into v_status from public.pedidos where id = p_pedido;
  if v_status in ('cancelado','encerrado') then return; end if;
  select count(*),
         count(*) filter (where qtd_recebida_base >= quantidade_base * 0.999),
         count(*) filter (where qtd_recebida_base > 0)
    into v_total, v_completos, v_algum
    from public.pedido_itens where pedido_id = p_pedido;
  update public.pedidos set status =
    case when v_total > 0 and v_completos = v_total then 'recebido'
         when v_algum > 0 then 'parcial' else 'aberto' end
   where id = p_pedido;
end $$;

-- =====================================================================
-- CADASTROS
-- =====================================================================
create or replace function public.salvar_produto(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_old public.produtos;
        v_ucompra text := public._texto(p, 'unidade_compra');
        v_fator numeric := coalesce((p->>'fator_compra')::numeric, 1);
begin
  perform public._exigir('cadastro_produto');
  if public._texto(p,'codigo') is null then raise exception 'Informe o código do produto.'; end if;
  if public._texto(p,'descricao') is null then raise exception 'Informe a descrição do produto.'; end if;
  if public._texto(p,'unidade_estoque') is null then raise exception 'Informe a unidade de estoque.'; end if;
  if coalesce(p->>'categoria','') not in ('materia_prima','embalagem','escritorio','limpeza','outros') then
    raise exception 'Categoria inválida: "%". Use: materia_prima, embalagem, escritorio, limpeza ou outros.', p->>'categoria';
  end if;
  if v_ucompra is null or v_ucompra = p->>'unidade_estoque' then v_ucompra := null; v_fator := 1; end if;
  if v_fator <= 0 then raise exception 'O fator de conversão precisa ser maior que zero.'; end if;
  if exists (select 1 from public.produtos where lower(codigo) = lower(btrim(p->>'codigo'))
             and id is distinct from v_id) then
    raise exception 'Já existe um produto com o código %.', p->>'codigo';
  end if;

  if v_id is null then
    insert into public.produtos (codigo, codigo_erp, descricao, categoria, grupo, classificacao, marca, unidade_estoque, unidade_compra,
        fator_compra, estoque_minimo, prazo_entrega_dias, fornecedor_padrao_id, observacao, ativo)
    values (btrim(p->>'codigo'), public._texto(p,'codigo_erp'), btrim(p->>'descricao'), p->>'categoria',
        public._texto(p,'grupo'), upper(public._texto(p,'classificacao')), public._texto(p,'marca'), btrim(p->>'unidade_estoque'),
        v_ucompra, v_fator, (p->>'estoque_minimo')::numeric, (p->>'prazo_entrega_dias')::int,
        (p->>'fornecedor_padrao_id')::bigint, public._texto(p,'observacao'),
        coalesce((p->>'ativo')::boolean, true))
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
      codigo = btrim(p->>'codigo'), codigo_erp = public._texto(p,'codigo_erp'), descricao = btrim(p->>'descricao'), categoria = p->>'categoria',
      grupo = public._texto(p,'grupo'), classificacao = upper(public._texto(p,'classificacao')), marca = public._texto(p,'marca'),
      unidade_estoque = btrim(p->>'unidade_estoque'), unidade_compra = v_ucompra, fator_compra = v_fator,
      estoque_minimo = (p->>'estoque_minimo')::numeric, prazo_entrega_dias = (p->>'prazo_entrega_dias')::int,
      fornecedor_padrao_id = (p->>'fornecedor_padrao_id')::bigint, observacao = public._texto(p,'observacao'),
      ativo = coalesce((p->>'ativo')::boolean, true), atualizado_em = now(), atualizado_por = auth.uid()
    where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function public.salvar_fornecedor(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_uf text := upper(public._texto(p,'uf'));
        v_doc text := public._doc_limpo(p->>'cnpj');   -- CNPJ ou CPF, sem pontuação
        v_tipo text; v_ant public.fornecedores; v_nome_doc text;
begin
  perform public._exigir('cadastro_fornecedor');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome do fornecedor.'; end if;
  if v_uf is not null and v_uf !~ '^[A-Z]{2}$' then raise exception 'UF deve ter 2 letras (ex.: SP).'; end if;
  if v_id is not null then select * into v_ant from public.fornecedores where id = v_id; end if;
  -- tipo: o informado; sem tipo (planilha), deduz pelo número (11 números = CPF) ou mantém o do cadastro
  v_tipo := upper(coalesce(public._texto(p,'tipo_pessoa'),
                           case when v_doc ~ '^[0-9]{11}$' then 'PF' when v_doc is not null then 'PJ' end,
                           v_ant.tipo_pessoa, 'PJ'));
  if v_tipo not in ('PJ','PF') then raise exception 'Tipo de pessoa inválido (use PJ = jurídica ou PF = física).'; end if;
  v_nome_doc := case v_tipo when 'PF' then 'CPF' else 'CNPJ' end;
  if v_doc is not null then
    -- confere os dígitos só quando o documento ou o tipo mudam (não trava cadastros antigos)
    if v_doc is distinct from public._doc_limpo(v_ant.cnpj) or v_tipo is distinct from v_ant.tipo_pessoa then
      if v_tipo = 'PJ' and not public._cnpj_valido(v_doc) then
        raise exception 'CNPJ inválido: %. Confira os números digitados.', public._doc_formatado(v_doc);
      end if;
      if v_tipo = 'PF' and not public._cpf_valido(v_doc) then
        raise exception 'CPF inválido: %. Confira os números digitados.', public._doc_formatado(v_doc);
      end if;
    end if;
    if exists (select 1 from public.fornecedores where public._doc_limpo(cnpj) = v_doc and id is distinct from v_id) then
      raise exception 'Já existe um fornecedor com o % %.', v_nome_doc, public._doc_formatado(v_doc);
    end if;
  end if;
  if v_id is null then
    insert into public.fornecedores (nome, ativo) values (btrim(p->>'nome'), true) returning id into v_id;
  elsif v_ant.id is null then
    raise exception 'Fornecedor não encontrado.';
  end if;
  update public.fornecedores set nome = btrim(p->>'nome'), razao_social = public._texto(p,'razao_social'),
    tipo_pessoa = v_tipo, cnpj = v_doc, inscricao_estadual = public._texto(p,'inscricao_estadual'),
    contato = public._texto(p,'contato'), telefone = public._texto(p,'telefone'), whatsapp = public._texto(p,'whatsapp'),
    email = public._texto(p,'email'), endereco = public._texto(p,'endereco'), bairro = public._texto(p,'bairro'),
    cidade = public._texto(p,'cidade'), uf = v_uf, cep = public._texto(p,'cep'),
    condicao_pagamento = public._texto(p,'condicao_pagamento'), prazo_entrega_dias = (p->>'prazo_entrega_dias')::int,
    observacao = public._texto(p,'observacao'), ativo = coalesce((p->>'ativo')::boolean, true),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = v_id;
  return v_id;
end $$;

create or replace function public.salvar_ficha(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_old public.fichas_tecnicas; it jsonb; r record;
        v_novos jsonb := '{}'::jsonb; v_desc text[] := '{}'; v_pid bigint; v_q numeric;
        k text; v text; v_pr public.produtos; v_n int;
begin
  perform public._exigir('ficha_tecnica');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da ficha técnica.'; end if;
  -- rendimento numérico (quanto 1 receita rende). Se não vier, tenta ler do texto: "180 pacotes", "1.000 unidades"
  if public._texto(p,'rendimento_qtd') is null and public._texto(p,'rendimento') ~ '^\s*[0-9][0-9.]*(,[0-9]+)?\s*\S' then
    p := p || jsonb_build_object(
      'rendimento_qtd', replace(replace(substring(p->>'rendimento' from '^\s*([0-9][0-9.]*(,[0-9]+)?)'), '.', ''), ',', '.'),
      'rendimento_unidade', coalesce(public._texto(p,'rendimento_unidade'), btrim(regexp_replace(p->>'rendimento', '^\s*[0-9][0-9.]*(,[0-9]+)?\s*', ''))));
  end if;
  if public._texto(p,'rendimento_qtd') is not null and (p->>'rendimento_qtd')::numeric <= 0 then
    raise exception 'O rendimento precisa ser maior que zero.';
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) = 0 then
    raise exception 'A ficha técnica precisa de pelo menos 1 ingrediente.';
  end if;
  if public._texto(p,'codigo') is not null and exists (select 1 from public.fichas_tecnicas
       where lower(codigo) = lower(btrim(p->>'codigo')) and id is distinct from v_id) then
    raise exception 'Já existe uma ficha técnica com o código %.', p->>'codigo';
  end if;
  -- ingredientes informados (somando repetidos), já na unidade de estoque
  for it in select * from jsonb_array_elements(p->'itens') loop
    v_pid := (it->>'produto_id')::bigint;
    if not exists (select 1 from public.produtos where id = v_pid and categoria = 'materia_prima') then
      raise exception 'Ficha técnica só aceita matéria-prima (produto %).', v_pid;
    end if;
    if coalesce((it->>'quantidade')::numeric, 0) <= 0 then
      raise exception 'Quantidade do ingrediente precisa ser maior que zero.';
    end if;
    v_q := (it->>'quantidade')::numeric * public._fator(v_pid, it->>'unidade');
    v_novos := jsonb_set(v_novos, array[v_pid::text], to_jsonb(coalesce((v_novos->>v_pid::text)::numeric, 0) + v_q));
  end loop;

  if v_id is null then
    insert into public.fichas_tecnicas (codigo, nome, produto_final, rendimento, rendimento_qtd, rendimento_unidade, observacao, ativo, atualizado_em, atualizado_por)
    values (coalesce(btrim(p->>'codigo'), 'R' || lpad((select coalesce(max(id),0)+1 from public.fichas_tecnicas)::text, 3, '0')),
            btrim(p->>'nome'), public._texto(p,'produto_final'), public._texto(p,'rendimento'),
            (public._texto(p,'rendimento_qtd'))::numeric, public._texto(p,'rendimento_unidade'),
            public._texto(p,'observacao'), coalesce((p->>'ativo')::boolean, true), now(), auth.uid())
    returning id into v_id;
    select count(*) into v_n from jsonb_object_keys(v_novos);
    v_desc := array[format('Criou a ficha com %s %s', v_n, case when v_n = 1 then 'ingrediente' else 'ingredientes' end)];
  else
    select * into v_old from public.fichas_tecnicas where id = v_id for update;
    if not found then raise exception 'Ficha técnica não encontrada.'; end if;
    if public._texto(p,'codigo') is not null and v_old.codigo is distinct from btrim(p->>'codigo') then
      v_desc := v_desc || format('código: "%s" → "%s"', v_old.codigo, btrim(p->>'codigo')); end if;
    if v_old.nome is distinct from btrim(p->>'nome') then
      v_desc := v_desc || format('nome: "%s" → "%s"', v_old.nome, btrim(p->>'nome')); end if;
    if v_old.produto_final is distinct from public._texto(p,'produto_final') then
      v_desc := v_desc || format('produto final: "%s" → "%s"', coalesce(v_old.produto_final,''), coalesce(public._texto(p,'produto_final'),'')); end if;
    if v_old.rendimento is distinct from public._texto(p,'rendimento') then
      v_desc := v_desc || format('rendimento: "%s" → "%s"', coalesce(v_old.rendimento,''), coalesce(public._texto(p,'rendimento'),'')); end if;
    if v_old.rendimento_qtd is distinct from (public._texto(p,'rendimento_qtd'))::numeric
       or v_old.rendimento_unidade is distinct from public._texto(p,'rendimento_unidade') then
      v_desc := v_desc || format('rendimento por receita: %s %s → %s %s', coalesce(public._fmt(v_old.rendimento_qtd),'–'), coalesce(v_old.rendimento_unidade,''),
                                 coalesce(public._fmt((public._texto(p,'rendimento_qtd'))::numeric),'–'), coalesce(public._texto(p,'rendimento_unidade'),'')); end if;
    if v_old.observacao is distinct from public._texto(p,'observacao') then
      v_desc := v_desc || 'alterou a observação'::text; end if;
    if v_old.ativo is distinct from coalesce((p->>'ativo')::boolean, true) then
      v_desc := v_desc || (case when coalesce((p->>'ativo')::boolean, true) then 'reativou a ficha' else 'desativou a ficha' end); end if;
    update public.fichas_tecnicas set codigo = coalesce(btrim(p->>'codigo'), codigo), nome = btrim(p->>'nome'), produto_final = public._texto(p,'produto_final'),
      rendimento = public._texto(p,'rendimento'), rendimento_qtd = (public._texto(p,'rendimento_qtd'))::numeric,
      rendimento_unidade = public._texto(p,'rendimento_unidade'), observacao = public._texto(p,'observacao'),
      ativo = coalesce((p->>'ativo')::boolean, true), atualizado_em = now(), atualizado_por = auth.uid()
    where id = v_id;
    -- compara item a item com o que já existia
    for r in select fi.id, fi.produto_id, fi.quantidade, pr.descricao, pr.unidade_estoque
               from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = v_id order by fi.id loop
      if not (v_novos ? r.produto_id::text) then
        delete from public.ficha_itens where id = r.id;
        v_desc := v_desc || format('retirou %s (%s %s)', r.descricao, public._fmt(r.quantidade), public._un(r.unidade_estoque, r.quantidade));
      elsif abs((v_novos->>r.produto_id::text)::numeric - r.quantidade) > 0.00005 then
        update public.ficha_itens set quantidade = (v_novos->>r.produto_id::text)::numeric where id = r.id;
        v_desc := v_desc || format('%s: %s → %s %s', r.descricao, public._fmt(r.quantidade),
                                   public._fmt((v_novos->>r.produto_id::text)::numeric),
                                   public._un(r.unidade_estoque, (v_novos->>r.produto_id::text)::numeric));
      end if;
      v_novos := v_novos - r.produto_id::text;
    end loop;
  end if;
  -- ingredientes novos
  for k, v in select key, value from jsonb_each_text(v_novos) loop
    insert into public.ficha_itens (ficha_id, produto_id, quantidade) values (v_id, k::bigint, v::numeric);
    if v_old.id is not null then
      select * into v_pr from public.produtos where id = k::bigint;
      v_desc := v_desc || format('incluiu %s (%s %s)', v_pr.descricao, public._fmt(v::numeric), public._un(v_pr.unidade_estoque, v::numeric));
    end if;
  end loop;
  if coalesce(array_length(v_desc, 1), 0) > 0 then
    insert into public.fichas_historico (ficha_id, usuario_id, descricao)
    values (v_id, auth.uid(), array_to_string(v_desc, '; '));
  end if;
  return v_id;
end $$;

-- =====================================================================
-- PEDIDOS DE COMPRA
-- =====================================================================
create or replace function public.salvar_pedido(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_status text; it jsonb; v_pi public.pedido_itens;
        v_ids bigint[] := '{}'; v_base numeric; v_qtd numeric; v_preco numeric;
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
    select status into v_status from public.pedidos where id = v_id for update;
    if not found then raise exception 'Pedido não encontrado.'; end if;
    if v_status not in ('aberto','parcial') then
      raise exception 'Pedido % está % e não pode ser alterado.', v_id, v_status;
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
    v_base := v_qtd * public._fator((it->>'produto_id')::bigint, it->>'unidade');
    if it->>'id' is null then
      insert into public.pedido_itens (pedido_id, produto_id, quantidade, unidade, quantidade_base,
                                       preco_unitario, valor_total)
      values (v_id, (it->>'produto_id')::bigint, v_qtd, it->>'unidade', v_base, v_preco, round(v_qtd * v_preco, 2));
    else
      select * into v_pi from public.pedido_itens where id = (it->>'id')::bigint and pedido_id = v_id;
      if not found then raise exception 'Item % não pertence ao pedido.', it->>'id'; end if;
      if v_pi.qtd_recebida_base > 0 and v_pi.produto_id <> (it->>'produto_id')::bigint then
        raise exception 'Não é possível trocar o produto de um item que já teve recebimento.';
      end if;
      if v_base < v_pi.qtd_recebida_base - 0.0001 then
        raise exception 'A quantidade não pode ficar menor do que já foi recebido.';
      end if;
      update public.pedido_itens set produto_id = (it->>'produto_id')::bigint, quantidade = v_qtd,
        unidade = it->>'unidade', quantidade_base = v_base, preco_unitario = v_preco,
        valor_total = round(v_qtd * v_preco, 2)
      where id = v_pi.id;
    end if;
  end loop;

  perform public._atualizar_status_pedido(v_id);
  return v_id;
end $$;

create or replace function public.cancelar_pedido(p_id bigint, p_motivo text)
returns void language plpgsql security definer set search_path = public as $$
declare v_status text; v_recebeu boolean;
begin
  perform public._exigir('pedido');
  if nullif(btrim(p_motivo), '') is null then raise exception 'Informe o motivo.'; end if;
  select status into v_status from public.pedidos where id = p_id for update;
  if not found then raise exception 'Pedido não encontrado.'; end if;
  if v_status not in ('aberto','parcial') then
    raise exception 'Pedido já está % .', v_status;
  end if;
  select exists (select 1 from public.pedido_itens where pedido_id = p_id and qtd_recebida_base > 0)
    into v_recebeu;
  update public.pedidos set status = case when v_recebeu then 'encerrado' else 'cancelado' end,
         motivo_cancelamento = btrim(p_motivo)
   where id = p_id;
end $$;

-- =====================================================================
-- RECEBIMENTO (entrada de mercadoria, com ou sem pedido)
-- =====================================================================
create or replace function public.registrar_recebimento(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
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

  insert into public.recebimentos (pedido_id, fornecedor_id, nota_fiscal, observacao, usuario_id, comprador_avisado)
  values (v_pedido, coalesce(v_ped.fornecedor_id, (p->>'fornecedor_id')::bigint),
          public._texto(p,'nota_fiscal'), public._texto(p,'observacao'), auth.uid(),
          coalesce((p->>'comprador_avisado')::boolean, false))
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
      -- quantidade diferente do pedido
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
      -- custo: o do pedido, ou o da nota se for diferente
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
    perform public._movimentar(v_prod.id, 'entrada', v_qbase, v_custo,
      jsonb_build_object('recebimento_id', v_rec, 'pedido_item_id', (it->>'pedido_item_id')::bigint,
                         'qtd_informada', (it->>'quantidade')::numeric, 'unidade_informada', it->>'unidade',
                         'observacao', it->>'observacao'));
    v_n := v_n + 1;
  end loop;

  if v_n = 0 then raise exception 'Nenhuma quantidade recebida foi informada.'; end if;

  if v_pedido is null then
    -- sem pedido: sempre exige ressalva e ciência do comprador
    select array_agg(format('%s: %s %s', pr.descricao, public._fmt(m.qtd_informada), public._un(m.unidade_informada, m.qtd_informada)) order by m.id)
      into v_det from public.movimentos m join public.produtos pr on pr.id = m.produto_id where m.recebimento_id = v_rec;
    v_det := array['Recebido SEM PEDIDO de compra — ' || array_to_string(v_det, '; ')];
  end if;

  if v_pedido is not null then
    -- itens do pedido que nem vieram nesta entrega, quando o restante não virá mais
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
end $$;

-- Comprador confirma que está ciente de um recebimento com divergência
create or replace function public.dar_ciencia_divergencia(p_recebimento bigint, p_obs text)
returns void language plpgsql security definer set search_path = public as $$
declare r public.recebimentos;
begin
  perform public._exigir('pedido');
  select * into r from public.recebimentos where id = p_recebimento for update;
  if not found then raise exception 'Recebimento não encontrado.'; end if;
  if not r.divergencia then raise exception 'Este recebimento não tem divergência.'; end if;
  if r.ciente_por is not null then raise exception 'A ciência deste recebimento já foi registrada.'; end if;
  update public.recebimentos set ciente_por = auth.uid(), ciente_em = now(), ciente_obs = nullif(btrim(p_obs), '')
   where id = p_recebimento;
end $$;

-- =====================================================================
-- SAÍDAS
-- =====================================================================
-- Saída por ficha técnica (receita inteira x multiplicador, ou receita alterada)
create or replace function public.registrar_producao(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_prod bigint; v_mult numeric := (p->>'multiplicador')::numeric;
        v_alt boolean := coalesce((p->>'alterada')::boolean, false); it record; itj jsonb; v_q numeric;
        v_itens jsonb := p->'itens'; v_ficha bigint := (p->>'ficha_id')::bigint;
        v_progid bigint := (p->>'programacao_id')::bigint; v_prog public.programacoes;
begin
  perform public._exigir('saida_receita');
  if coalesce(v_mult, 0) <= 0 then raise exception 'Informe quantas receitas foram feitas.'; end if;
  -- baixa de uma programação: a receita é a programada (e a alteração programada, se houver)
  if v_progid is not null then
    select * into v_prog from public.programacoes where id = v_progid for update;
    if not found or v_prog.situacao <> 'ativa' then raise exception 'Programação não encontrada ou cancelada.'; end if;
    if v_prog.finalizada_em is not null then raise exception 'Esta programação já foi finalizada pela engenharia; lance como saída fora da programação.'; end if;
    if v_ficha is null then v_ficha := v_prog.ficha_id; end if;
    if v_ficha <> v_prog.ficha_id then raise exception 'A receita não confere com a programação.'; end if;
    if not v_alt and v_prog.itens_alterados is not null then v_alt := true; v_itens := v_prog.itens_alterados; end if;
  end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Ficha técnica não encontrada ou inativa.';
  end if;
  insert into public.producoes (ficha_id, multiplicador, alterada, observacao, programacao_id, usuario_id)
  values (v_ficha, v_mult, v_alt, public._texto(p,'observacao'), v_progid, auth.uid())
  returning id into v_prod;

  if not v_alt then
    for it in select fi.produto_id, fi.quantidade from public.ficha_itens fi
               where fi.ficha_id = v_ficha loop
      perform public._movimentar(it.produto_id, 'saida_receita', -(it.quantidade * v_mult), null,
        jsonb_build_object('producao_id', v_prod));
    end loop;
  else
    if jsonb_array_length(coalesce(v_itens,'[]'::jsonb)) = 0 then
      raise exception 'A receita alterada precisa de pelo menos 1 ingrediente.';
    end if;
    -- itens = quantidade POR RECEITA (já com a alteração), vezes o multiplicador
    for itj in select * from jsonb_array_elements(v_itens) loop
      if not exists (select 1 from public.produtos where id = (itj->>'produto_id')::bigint
                     and categoria = 'materia_prima') then
        raise exception 'Saída por receita só aceita matéria-prima.';
      end if;
      v_q := coalesce((itj->>'quantidade')::numeric, 0)
             * public._fator((itj->>'produto_id')::bigint, itj->>'unidade') * v_mult;
      if v_q > 0 then
        perform public._movimentar((itj->>'produto_id')::bigint, 'saida_receita', -v_q, null,
          jsonb_build_object('producao_id', v_prod));
      end if;
    end loop;
  end if;
  return v_prod;
end $$;

-- ---------------------------------------------------------------------
-- PROGRAMAÇÃO DE PRODUÇÃO (engenharia)
-- p: {id?, data, ficha_id, quantidade, itens?:[{produto_id, quantidade, unidade}], observacao}
-- ---------------------------------------------------------------------
create or replace function public.salvar_programacao(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_old public.programacoes; v_feito numeric := 0;
        v_qtd numeric := (p->>'quantidade')::numeric; v_data date := (p->>'data')::date;
        v_ficha bigint := (p->>'ficha_id')::bigint; v_itens jsonb := null; itj jsonb;
begin
  perform public._exigir('programacao');
  if v_data is null then raise exception 'Informe o dia da produção.'; end if;
  if coalesce(v_qtd, 0) <= 0 then raise exception 'Informe quantas receitas programar.'; end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Receita não encontrada ou inativa.';
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) > 0 then
    v_itens := '[]'::jsonb;
    for itj in select * from jsonb_array_elements(p->'itens') loop
      if coalesce((itj->>'quantidade')::numeric, 0) <= 0 then continue; end if;
      if not exists (select 1 from public.produtos where id = (itj->>'produto_id')::bigint and categoria = 'materia_prima') then
        raise exception 'A receita só aceita matéria-prima.';
      end if;
      perform public._fator((itj->>'produto_id')::bigint, itj->>'unidade');   -- confere a unidade
      v_itens := v_itens || jsonb_build_array(jsonb_build_object('produto_id', (itj->>'produto_id')::bigint,
        'quantidade', (itj->>'quantidade')::numeric, 'unidade', itj->>'unidade'));
    end loop;
    if jsonb_array_length(v_itens) = 0 then raise exception 'A receita alterada precisa de pelo menos 1 ingrediente.'; end if;
  end if;

  if v_id is null then
    insert into public.programacoes (data, ficha_id, quantidade, itens_alterados, observacao, criado_por, atualizado_em, atualizado_por)
    values (v_data, v_ficha, v_qtd, v_itens, public._texto(p,'observacao'), auth.uid(), now(), auth.uid())
    returning id into v_id;
    return v_id;
  end if;

  select * into v_old from public.programacoes where id = v_id for update;
  if not found then raise exception 'Programação não encontrada.'; end if;
  if v_old.situacao <> 'ativa' then raise exception 'Esta programação foi cancelada.'; end if;
  if v_old.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
  select coalesce(sum(multiplicador), 0) into v_feito from public.producoes where programacao_id = v_id;
  if v_feito > 0 and (v_data <> v_old.data or v_ficha <> v_old.ficha_id) then
    raise exception 'Já houve baixa nesta programação: o dia e a receita não podem mudar. Programe o restante em outro dia.';
  end if;
  if v_qtd < v_feito then
    raise exception 'Já foram feitas % receitas desta programação; a quantidade não pode ficar menor.', public._fmt(v_feito);
  end if;
  update public.programacoes set data = v_data, ficha_id = v_ficha, quantidade = v_qtd, itens_alterados = v_itens,
    observacao = public._texto(p,'observacao'), atualizado_em = now(), atualizado_por = auth.uid()
  where id = v_id;
  return v_id;
end $$;

create or replace function public.cancelar_programacao(p_id bigint, p_motivo text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._exigir('programacao');
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo do cancelamento.'; end if;
  update public.programacoes set situacao = 'cancelada', cancelado_motivo = btrim(p_motivo),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_id and situacao = 'ativa' and finalizada_em is null;
  if not found then raise exception 'Programação não encontrada, já cancelada ou já finalizada.'; end if;
end $$;

-- ---------------------------------------------------------------------
-- FINANCEIRO
-- ---------------------------------------------------------------------
-- Marca se o pedido já foi lançado no contas a pagar (ou volta para pendente)
create or replace function public.financeiro_marcar(p_pedido bigint, p_lancado boolean, p_obs text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._exigir('financeiro');
  update public.pedidos set fin_lancado = coalesce(p_lancado, false),
    fin_lancado_em = case when coalesce(p_lancado, false) then now() else null end,
    fin_lancado_por = case when coalesce(p_lancado, false) then auth.uid() else null end,
    fin_obs = coalesce(nullif(btrim(coalesce(p_obs,'')), ''), fin_obs),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_pedido;
  if not found then raise exception 'Pedido não encontrado.'; end if;
end $$;

-- Comprador ou financeiro ajusta a previsão de pagamento (com motivo; fica na auditoria)
create or replace function public.ajustar_previsao_pagamento(p_pedido bigint, p_data date, p_motivo text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.pedidos;
begin
  perform public._exigir('data_pagamento');
  if p_data is null then raise exception 'Informe a nova data de pagamento.'; end if;
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo da mudança da data.'; end if;
  select * into v from public.pedidos where id = p_pedido for update;
  if not found then raise exception 'Pedido não encontrado.'; end if;
  if p_data < v.data_pedido then raise exception 'A previsão de pagamento não pode ser antes da data do pedido.'; end if;
  update public.pedidos set previsao_pagamento = p_data,
    fin_obs = left(concat_ws(' | ', fin_obs, to_char(now() at time zone 'America/Sao_Paulo', 'DD/MM HH24:MI') || ' data '
      || coalesce(to_char(v.previsao_pagamento, 'DD/MM/YYYY'), '—') || ' → ' || to_char(p_data, 'DD/MM/YYYY') || ': ' || btrim(p_motivo)), 2000),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_pedido;
end $$;

-- Engenharia confere com a pesagem e finaliza a produção programada
create or replace function public.finalizar_programacao(p_id bigint, p_obs text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.programacoes; v_feito numeric;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' then raise exception 'Programação não encontrada ou cancelada.'; end if;
  if v.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
  select coalesce(sum(multiplicador), 0) into v_feito from public.producoes where programacao_id = p_id;
  if v_feito < v.quantidade - 0.0005 and nullif(btrim(coalesce(p_obs,'')), '') is null then
    raise exception 'Foram feitas % de % receitas: explique a diferença na observação.', public._fmt(v_feito), public._fmt(v.quantidade);
  end if;
  update public.programacoes set finalizada_em = now(), finalizada_por = auth.uid(),
    finalizada_obs = nullif(btrim(coalesce(p_obs,'')), ''), atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_id;
end $$;

-- Registro de acesso (entrada, saída, "ver como", troca de senha)
create or replace function public.registrar_acesso(p_evento text, p_detalhe text, p_agente text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Sem sessão.'; end if;
  if p_evento not in ('entrada','saida','ver_como','senha_trocada') then raise exception 'Evento inválido.'; end if;
  if p_evento = 'ver_como' and not ('admin' = any(public.meus_papeis())) then raise exception 'Só o administrador usa "ver como".'; end if;
  insert into public.acessos (usuario_id, evento, detalhe, agente)
  values (auth.uid(), p_evento, left(p_detalhe, 300), left(p_agente, 300));
end $$;

-- Saída avulsa de matéria-prima (pesagem, observação obrigatória)
-- ou saída do almoxarifado (embalagens, escritório, limpeza...)
create or replace function public.registrar_saida(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare v_tipo text := p->>'tipo'; itj jsonb; v_q numeric; v_n int := 0; v_cat text;
begin
  if v_tipo not in ('saida_avulsa','saida_almox') then raise exception 'Tipo de saída inválido.'; end if;
  perform public._exigir(v_tipo);
  if v_tipo = 'saida_avulsa' and public._texto(p,'observacao') is null then
    raise exception 'Na saída avulsa a observação (justificativa) é obrigatória.';
  end if;
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select categoria into v_cat from public.produtos where id = (itj->>'produto_id')::bigint;
    if v_tipo = 'saida_avulsa' and v_cat <> 'materia_prima' then
      raise exception 'Saída avulsa da pesagem só aceita matéria-prima.';
    end if;
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
    if v_q < 0 then raise exception 'Quantidade não pode ser negativa.'; end if;
    if v_q = 0 then continue; end if;
    perform public._movimentar((itj->>'produto_id')::bigint, v_tipo, -v_q, null,
      jsonb_build_object('qtd_informada', (itj->>'quantidade')::numeric, 'unidade_informada', itj->>'unidade',
                         'observacao', coalesce(public._texto(itj,'observacao'), public._texto(p,'observacao')),
                         'destino', public._texto(p,'destino'), 'motivo', public._texto(p,'motivo')));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  return v_n;
end $$;

-- =====================================================================
-- INVENTÁRIO (contagem física -> ajuste das diferenças)
-- =====================================================================
create or replace function public.registrar_inventario(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_inv bigint; itj jsonb; v public.produtos; v_cont numeric; v_dif numeric; v_n int := 0;
begin
  perform public._exigir('inventario');
  insert into public.inventarios (observacao, usuario_id)
  values (public._texto(p,'observacao'), auth.uid()) returning id into v_inv;

  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    if (itj->>'contado') is null then continue; end if;
    select * into v from public.produtos where id = (itj->>'produto_id')::bigint for update;
    if not found then raise exception 'Produto não encontrado.'; end if;
    v_cont := (itj->>'contado')::numeric * public._fator(v.id, itj->>'unidade');
    if v_cont < 0 then raise exception 'Quantidade contada não pode ser negativa (%).', v.codigo; end if;
    v_dif := round(v_cont - v.saldo, 4);
    if v_dif <> 0 and public._texto(itj,'motivo') is null then
      raise exception 'Informe o motivo da diferença do item % (%).', v.codigo, v.descricao;
    end if;
    if public._texto(itj,'motivo') = 'outros' and public._texto(itj,'observacao') is null then
      raise exception 'Motivo "outros": escreva a observação do item % (%).', v.codigo, v.descricao;
    end if;
    insert into public.inventario_itens (inventario_id, produto_id, saldo_sistema, contado, diferenca, motivo, observacao)
    values (v_inv, v.id, v.saldo, v_cont, v_dif,
            case when v_dif <> 0 then public._texto(itj,'motivo') end, public._texto(itj,'observacao'));
    if v_dif <> 0 then
      perform public._movimentar(v.id, 'inventario', v_dif, null,
        jsonb_build_object('inventario_id', v_inv, 'motivo', public._texto(itj,'motivo'),
                           'observacao', public._texto(itj,'observacao'),
                           'qtd_informada', (itj->>'contado')::numeric, 'unidade_informada', itj->>'unidade'));
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhum item contado.'; end if;
  return v_inv;
end $$;

-- =====================================================================
-- CORREÇÃO DE LANÇAMENTO (o original fica, e entra uma linha de correção)
-- =====================================================================
create or replace function public.corrigir_movimento(p_id bigint, p_quantidade_correta numeric,
                                                     p_unidade text, p_motivo text)
returns bigint language plpgsql security definer set search_path = public as $$
declare o public.movimentos; v_prod public.produtos; v_efetiva numeric; v_nova numeric; v_delta numeric;
        v_custo numeric; v_novo bigint; v_proprio boolean;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if nullif(btrim(p_motivo), '') is null then raise exception 'Informe o motivo da correção.'; end if;
  select * into o from public.movimentos where id = p_id;
  if not found then raise exception 'Lançamento não encontrado.'; end if;
  if o.tipo = 'correcao' then raise exception 'Corrija o lançamento original, não a correção.'; end if;

  v_proprio := o.usuario_id = auth.uid()
               and (o.data_hora at time zone 'America/Sao_Paulo')::date = public._hoje()
               and o.tipo in ('entrada','saida_receita','saida_avulsa','saida_almox');
  if o.tipo in ('implantacao','inventario') then
    if not ('admin' = any(public.meus_papeis())) then
      raise exception 'Só o administrador corrige implantação de saldo e inventário.' using errcode = '42501';
    end if;
  elsif not (public.pode('corrigir') or v_proprio) then
    raise exception 'Sem permissão: você só pode corrigir os seus próprios lançamentos do dia.' using errcode = '42501';
  end if;

  if p_quantidade_correta is null or p_quantidade_correta < 0 then
    raise exception 'Informe a quantidade correta (zero se o lançamento não deveria existir).';
  end if;
  select * into v_prod from public.produtos where id = o.produto_id;
  select o.quantidade + coalesce(sum(c.quantidade), 0) into v_efetiva
    from public.movimentos c where c.corrige_id = o.id;
  v_nova := sign(o.quantidade) * p_quantidade_correta * public._fator(o.produto_id, p_unidade);
  v_delta := round(v_nova - v_efetiva, 4);
  if v_delta = 0 then raise exception 'A quantidade informada é igual à atual; nada a corrigir.'; end if;

  v_custo := case when o.quantidade > 0 then o.custo_unitario end;
  v_novo := public._movimentar(o.produto_id, 'correcao', v_delta, v_custo,
    jsonb_build_object('corrige_id', o.id, 'motivo', btrim(p_motivo),
      'observacao', format('Corrige lançamento #%s: de %s para %s %s', o.id,
                           public._fmt(abs(v_efetiva)), public._fmt(abs(v_nova)), public._un(v_prod.unidade_estoque, abs(v_nova)))));

  if o.pedido_item_id is not null then
    update public.pedido_itens set qtd_recebida_base = greatest(qtd_recebida_base + v_delta, 0)
     where id = o.pedido_item_id;
    perform public._atualizar_status_pedido((select pedido_id from public.pedido_itens where id = o.pedido_item_id));
  end if;
  return v_novo;
end $$;

-- =====================================================================
-- IMPLANTAÇÃO DE SALDO (início do sistema) — só administrador
-- =====================================================================
create or replace function public.implantar_saldo(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare itj jsonb; v_f numeric; v_q numeric; v_n int := 0;
begin
  perform public._exigir('implantacao');
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    v_f := public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * v_f;
    if v_q < 0 then raise exception 'Quantidade não pode ser negativa.'; end if;
    if v_q = 0 then continue; end if;
    perform public._movimentar((itj->>'produto_id')::bigint, 'implantacao', v_q,
      coalesce((itj->>'custo_unitario')::numeric, 0) / v_f,
      jsonb_build_object('observacao', coalesce(public._texto(p,'observacao'), 'Implantação de saldo'),
                         'qtd_informada', (itj->>'quantidade')::numeric, 'unidade_informada', itj->>'unidade'));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  return v_n;
end $$;

-- =====================================================================
-- USUÁRIOS E PARÂMETROS — só administrador
-- =====================================================================
create or replace function public.salvar_perfil(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_uid uuid := (p->>'user_id')::uuid;
begin
  perform public._exigir('usuarios');
  if v_uid = auth.uid() and (coalesce((p->>'ativo')::boolean, true) = false
     or not coalesce(p->'papeis', '[]'::jsonb) ? 'admin') then
    raise exception 'Você não pode desativar nem tirar o papel de administrador de si mesmo.';
  end if;
  update public.perfis set nome = coalesce(public._texto(p,'nome'), nome), funcao = public._texto(p,'funcao'),
         papeis = coalesce((select array_agg(x) from jsonb_array_elements_text(p->'papeis') x), '{}'),
         ativo = coalesce((p->>'ativo')::boolean, false)
   where user_id = v_uid;
  if not found then raise exception 'Usuário não encontrado.'; end if;
end $$;

create or replace function public.salvar_parametros(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  perform public._exigir('parametros');
  for k, v in select * from jsonb_each_text(p) loop
    if k = 'empresa_cnpj' then   -- guarda sem pontuação; aceita CNPJ (ou CPF)
      v := coalesce(public._doc_limpo(v), '');
      if v <> '' and not (public._cnpj_valido(v) or public._cpf_valido(v)) then
        raise exception 'CNPJ da empresa inválido: %. Confira os números digitados.', public._doc_formatado(v);
      end if;
    end if;
    update public.parametros set valor = v where chave = k;
  end loop;
end $$;

-- =====================================================================
-- IMPORTAÇÃO EM MASSA (planilha) — somente administrador
-- p = { fornecedores:[{linha,...}], produtos:[{linha,..., fornecedor}], receitas:[{linha, codigo, nome, ...,
--       itens:[{linha, codigo_produto, quantidade, unidade}]}], saldos:[{linha, codigo_produto, quantidade, unidade, custo_unitario}] }
-- Tudo ou nada: se uma linha tiver erro, nada é gravado e a mensagem diz a aba e a linha.
-- =====================================================================
create or replace function public.importar_cadastros(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare it jsonb; ing jsonb; v_id bigint; v_forn bigint; v_prod bigint; v_itens jsonb; v_linha text;
        r jsonb := '{"fornecedores_novos":0,"fornecedores_atualizados":0,"produtos_novos":0,"produtos_atualizados":0,
                     "receitas_novas":0,"receitas_atualizadas":0,"saldos_implantados":0}'::jsonb;
  procedure_conta text;
begin
  perform public._exigir('importacao');

  for it in select * from jsonb_array_elements(coalesce(p->'fornecedores','[]'::jsonb)) loop
    v_linha := it->>'linha';
    begin
      select id into v_id from public.fornecedores
       where (public._doc_limpo(it->>'cnpj') is not null and public._doc_limpo(cnpj) = public._doc_limpo(it->>'cnpj'))
          or lower(nome) = lower(btrim(it->>'nome')) order by id limit 1;
      perform public.salvar_fornecedor(it || jsonb_build_object('id', v_id));
      procedure_conta := case when v_id is null then 'fornecedores_novos' else 'fornecedores_atualizados' end;
      r := jsonb_set(r, array[procedure_conta], to_jsonb((r->>procedure_conta)::int + 1));
    exception when others then
      raise exception 'Aba Fornecedores, linha %: %', v_linha, sqlerrm;
    end;
  end loop;

  for it in select * from jsonb_array_elements(coalesce(p->'produtos','[]'::jsonb)) loop
    v_linha := it->>'linha';
    begin
      v_forn := null;
      if public._texto(it,'fornecedor') is not null then
        select id into v_forn from public.fornecedores where lower(nome) = lower(btrim(it->>'fornecedor')) limit 1;
        if v_forn is null then raise exception 'fornecedor "%" não está cadastrado.', it->>'fornecedor'; end if;
      end if;
      select id into v_id from public.produtos where lower(codigo) = lower(btrim(it->>'codigo'));
      perform public.salvar_produto(it || jsonb_build_object('id', v_id, 'fornecedor_padrao_id', v_forn));
      procedure_conta := case when v_id is null then 'produtos_novos' else 'produtos_atualizados' end;
      r := jsonb_set(r, array[procedure_conta], to_jsonb((r->>procedure_conta)::int + 1));
    exception when others then
      raise exception 'Aba Produtos, linha %: %', v_linha, sqlerrm;
    end;
  end loop;

  for it in select * from jsonb_array_elements(coalesce(p->'receitas','[]'::jsonb)) loop
    v_linha := it->>'linha';
    begin
      v_itens := '[]'::jsonb;
      for ing in select * from jsonb_array_elements(coalesce(it->'itens','[]'::jsonb)) loop
        v_linha := ing->>'linha';
        select id into v_prod from public.produtos where lower(codigo) = lower(btrim(ing->>'codigo_produto'));
        if v_prod is null then raise exception 'ingrediente com código "%" não está cadastrado.', ing->>'codigo_produto'; end if;
        v_itens := v_itens || jsonb_build_object('produto_id', v_prod, 'quantidade', ing->'quantidade', 'unidade', ing->>'unidade');
      end loop;
      v_linha := it->>'linha';
      select id into v_id from public.fichas_tecnicas where lower(codigo) = lower(btrim(it->>'codigo'));
      perform public.salvar_ficha((it - 'itens') || jsonb_build_object('id', v_id, 'itens', v_itens));
      procedure_conta := case when v_id is null then 'receitas_novas' else 'receitas_atualizadas' end;
      r := jsonb_set(r, array[procedure_conta], to_jsonb((r->>procedure_conta)::int + 1));
    exception when others then
      raise exception 'Aba Receitas, linha %: %', v_linha, sqlerrm;
    end;
  end loop;

  for it in select * from jsonb_array_elements(coalesce(p->'saldos','[]'::jsonb)) loop
    v_linha := it->>'linha';
    begin
      select id into v_prod from public.produtos where lower(codigo) = lower(btrim(it->>'codigo_produto'));
      if v_prod is null then raise exception 'produto com código "%" não está cadastrado.', it->>'codigo_produto'; end if;
      perform public.implantar_saldo(jsonb_build_object('observacao', 'Implantação de saldo (planilha)',
        'itens', jsonb_build_array(jsonb_build_object('produto_id', v_prod, 'quantidade', it->'quantidade',
                                                      'unidade', it->>'unidade', 'custo_unitario', it->'custo_unitario'))));
      r := jsonb_set(r, '{saldos_implantados}', to_jsonb((r->>'saldos_implantados')::int + 1));
    exception when others then
      raise exception 'Aba Saldo inicial, linha %: %', v_linha, sqlerrm;
    end;
  end loop;
  return r;
end $$;

-- =====================================================================
-- ESTATÍSTICAS para relatórios (consumo médio, desvio, prazo de entrega)
-- =====================================================================
create or replace function public.estatisticas_estoque(p_janela integer default 90)
returns table (produto_id bigint, dias_historico integer, consumo_total numeric,
               media_dia numeric, desvio_dia numeric, a_receber numeric,
               lt_medio numeric, lt_desvio numeric, lt_qtd integer, ultima_saida timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare v_ini date; v_fim date := public._hoje() - 1; v_dias int;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if not public.acesso_amplo() then return; end if;   -- financeiro/faturamento não veem estoque
  select coalesce(min((data_hora at time zone 'America/Sao_Paulo')::date), public._hoje())
    into v_ini from public.movimentos;
  v_ini := greatest(v_ini, public._hoje() - p_janela);
  v_dias := greatest(v_fim - v_ini + 1, 0);

  return query
  with consumo as (   -- consumo por produto e dia (saídas + correções das saídas)
    select m.produto_id,
           (coalesce(o.data_hora, m.data_hora) at time zone 'America/Sao_Paulo')::date as dia,
           -m.quantidade as q
      from public.movimentos m
      left join public.movimentos o on o.id = m.corrige_id
     where (m.tipo in ('saida_receita','saida_avulsa','saida_almox')
            or (m.tipo = 'correcao' and o.tipo in ('saida_receita','saida_avulsa','saida_almox')))
  ),
  dias as (select generate_series(v_ini, v_fim, interval '1 day')::date as dia where v_dias > 0),
  serie as (
    select p.id as produto_id, d.dia, coalesce(sum(c.q), 0) as q
      from public.produtos p cross join dias d
      left join consumo c on c.produto_id = p.id and c.dia = d.dia
     group by p.id, d.dia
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
     where m.tipo in ('saida_receita','saida_avulsa','saida_almox') group by m.produto_id
  )
  select p.id, v_dias, coalesce(e.total, 0), coalesce(e.media, 0), coalesce(e.desvio, 0),
         coalesce(r.q, 0), l.media, l.desvio, coalesce(l.n, 0)::int, u.d
    from public.produtos p
    left join est e on e.produto_id = p.id
    left join receber r on r.produto_id = p.id
    left join ltp l on l.produto_id = p.id
    left join ult u on u.produto_id = p.id;
end $$;

-- ---------------------------------------------------------------------
-- PREVISÃO DE PRODUÇÃO: receitas programadas × rendimento, por dia e produto.
-- Entrega só números agregados (sem ingredientes), por isso o financeiro e o
-- faturamento podem ver sem ter acesso às fichas técnicas.
-- ---------------------------------------------------------------------
create or replace function public.previsao_producao(p_de date, p_ate date)
returns table (data date, ficha_id bigint, codigo text, nome text, produto_final text,
               receitas numeric, receitas_pesadas numeric, rendimento_qtd numeric, rendimento_unidade text,
               previsto numeric, finalizada boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public._exigir('previsao_producao');
  if p_de is null or p_ate is null or p_ate < p_de then raise exception 'Período inválido.'; end if;
  if p_ate - p_de > 400 then raise exception 'Período máximo: 400 dias.'; end if;
  return query
  select pg.data, f.id, f.codigo, f.nome, f.produto_final,
         sum(pg.quantidade)::numeric,
         coalesce(sum((select sum(pr.multiplicador) from public.producoes pr where pr.programacao_id = pg.id)), 0)::numeric,
         f.rendimento_qtd, f.rendimento_unidade,
         case when f.rendimento_qtd is null then null else round(sum(pg.quantidade) * f.rendimento_qtd, 3) end,
         bool_and(pg.finalizada_em is not null)
    from public.programacoes pg join public.fichas_tecnicas f on f.id = pg.ficha_id
   where pg.situacao = 'ativa' and pg.data between p_de and p_ate
   group by pg.data, f.id
   order by pg.data, f.nome;
end $$;

-- ---------------------------------------------------------------------
-- GESTÃO DE CUSTOS (só administrador/controladoria): último custo de entrada
-- de cada produto, na unidade de estoque, com a data, o fornecedor e o pedido.
-- (o custo médio ponderado já está em produtos.custo_medio, mantido por _movimentar)
-- ---------------------------------------------------------------------
create or replace function public.custos_produtos()
returns table (produto_id bigint, ultimo_custo numeric, ultima_data timestamptz, ultimo_tipo text,
               ultima_qtd numeric, fornecedor_id bigint, pedido_id bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public._exigir('custos');
  return query
  select distinct on (m.produto_id) m.produto_id, m.custo_unitario::numeric, m.data_hora, m.tipo, m.quantidade::numeric,
         coalesce(r.fornecedor_id, pe.fornecedor_id), pi.pedido_id
    from public.movimentos m
    left join public.recebimentos r on r.id = m.recebimento_id
    left join public.pedido_itens pi on pi.id = m.pedido_item_id
    left join public.pedidos pe on pe.id = pi.pedido_id
   where m.tipo in ('entrada','implantacao') and m.custo_unitario > 0 and m.quantidade > 0
   order by m.produto_id, m.data_hora desc, m.id desc;
end $$;

-- =====================================================================
-- Quem pode executar o quê
-- =====================================================================
-- tira de todos (inclusive do usuário logado) e libera só o necessário
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.meus_papeis(), public.usuario_ativo(), public.pode(text) to authenticated;
grant execute on function
  public.salvar_produto(jsonb), public.salvar_fornecedor(jsonb), public.salvar_ficha(jsonb),
  public.salvar_pedido(jsonb), public.cancelar_pedido(bigint, text),
  public.registrar_recebimento(jsonb), public.dar_ciencia_divergencia(bigint, text), public.registrar_producao(jsonb), public.registrar_saida(jsonb),
  public.registrar_inventario(jsonb), public.corrigir_movimento(bigint, numeric, text, text),
  public.implantar_saldo(jsonb), public.salvar_perfil(jsonb), public.salvar_parametros(jsonb),
  public.estatisticas_estoque(integer), public.importar_cadastros(jsonb),
  public.salvar_programacao(jsonb), public.cancelar_programacao(bigint, text),
  public.finalizar_programacao(bigint, text), public.registrar_acesso(text, text, text),
  public.financeiro_marcar(bigint, boolean, text), public.ajustar_previsao_pagamento(bigint, date, text),
  public.previsao_producao(date, date), public.acesso_amplo(), public.custos_produtos()
to authenticated;
-- funções internas (_movimentar, _fator, etc.) NÃO ficam liberadas para o app
revoke execute on function public._movimentar(bigint, text, numeric, numeric, jsonb) from authenticated;
revoke execute on function public._atualizar_status_pedido(bigint) from authenticated;

-- ===================== incorporado da atualização 001 =====================
-- =====================================================================
-- 001 · CONTAGEM INICIAL (versão 1.3.0)
-- O almoxarifado conta e digita as quantidades (pode salvar aos poucos e
-- corrigir enquanto não for implantado). O administrador confere, informa
-- o custo unitário e implanta o saldo (Configurações › Implantação de saldo).
-- Só acrescenta; pode rodar duas vezes sem estragar.
-- =====================================================================

create table if not exists public.contagem_inicial (
  id                bigint generated always as identity primary key,
  produto_id        bigint not null references public.produtos(id),
  quantidade        numeric(14,4) not null check (quantidade >= 0),   -- na unidade de estoque
  qtd_informada     numeric(14,4) not null,
  unidade_informada text not null,
  observacao        text,
  situacao          text not null default 'pendente' check (situacao in ('pendente','implantada')),
  contado_por       uuid references auth.users(id),
  contado_em        timestamptz not null default now(),
  implantado_por    uuid references auth.users(id),
  implantado_em     timestamptz
);
-- só uma contagem pendente por produto (corrigir = atualizar a mesma linha)
create unique index if not exists contagem_inicial_pendente on public.contagem_inicial (produto_id) where situacao = 'pendente';

-- segurança: só leitura para os papéis da operação; gravação só pelas funções abaixo
alter table public.contagem_inicial enable row level security;
alter table public.contagem_inicial force row level security;
revoke all on public.contagem_inicial from anon, authenticated;
grant select on public.contagem_inicial to authenticated;
drop policy if exists leitura on public.contagem_inicial;
create policy leitura on public.contagem_inicial for select to authenticated using (public.acesso_amplo());
drop trigger if exists sem_exclusao on public.contagem_inicial;
create trigger sem_exclusao before delete on public.contagem_inicial
  for each row execute function public.bloquear_exclusao();

-- permissão nova: quem pode digitar a contagem inicial
create or replace function public.pode(p_acao text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.meus_papeis() && (case p_acao
    when 'cadastro_produto'    then array['admin','comprador']
    when 'cadastro_fornecedor' then array['admin','comprador']
    when 'ficha_tecnica'       then array['admin','engenharia']
    when 'pedido'              then array['admin','comprador']
    when 'recebimento'         then array['admin','almoxarifado','recebimento']
    when 'saida_receita'       then array['admin','pesagem','almoxarifado']
    when 'saida_avulsa'        then array['admin','pesagem','almoxarifado']
    when 'saida_almox'         then array['admin','almoxarifado','recebimento']
    when 'inventario'          then array['admin','almoxarifado','recebimento']
    when 'corrigir'            then array['admin','almoxarifado']
    when 'implantacao'         then array['admin']
    when 'contagem_inicial'    then array['admin','almoxarifado']
    when 'usuarios'            then array['admin']
    when 'parametros'          then array['admin']
    when 'auditoria'           then array['admin','diretoria']
    when 'importacao'          then array['admin']
    when 'programacao'         then array['admin','engenharia']
    when 'financeiro'          then array['admin','financeiro']
    when 'data_pagamento'      then array['admin','comprador','financeiro']
    when 'previsao_producao'   then array['admin','engenharia','diretoria','financeiro','faturamento']
    when 'custos'              then array['admin']
    else array[]::text[] end)::text[], false)
$$;

-- salvar a contagem (vários itens de uma vez; quantidade vazia = não mexe)
create or replace function public.salvar_contagem_inicial(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare itj jsonb; v_f numeric; v_q numeric; v_n int := 0; v_ant public.contagem_inicial;
begin
  perform public._exigir('contagem_inicial');
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    if (itj->>'quantidade') is null or btrim(itj->>'quantidade') = '' then continue; end if;
    if not exists (select 1 from public.produtos where id = (itj->>'produto_id')::bigint) then
      raise exception 'Produto não encontrado.'; end if;
    v_f := public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
    v_q := (itj->>'quantidade')::numeric * v_f;
    if v_q < 0 then raise exception 'Quantidade não pode ser negativa.'; end if;
    select * into v_ant from public.contagem_inicial where produto_id = (itj->>'produto_id')::bigint and situacao = 'pendente';
    if found then
      update public.contagem_inicial set quantidade = v_q, qtd_informada = (itj->>'quantidade')::numeric,
        unidade_informada = itj->>'unidade', observacao = public._texto(itj,'observacao'),
        contado_por = auth.uid(), contado_em = now()
       where id = v_ant.id;
    else
      insert into public.contagem_inicial (produto_id, quantidade, qtd_informada, unidade_informada, observacao, contado_por)
      values ((itj->>'produto_id')::bigint, v_q, (itj->>'quantidade')::numeric, itj->>'unidade', public._texto(itj,'observacao'), auth.uid());
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  return v_n;
end $$;

-- implantar saldo: igual ao anterior e marca a contagem pendente como implantada
create or replace function public.implantar_saldo(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare itj jsonb; v_f numeric; v_q numeric; v_n int := 0;
begin
  perform public._exigir('implantacao');
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    v_f := public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * v_f;
    if v_q < 0 then raise exception 'Quantidade não pode ser negativa.'; end if;
    if v_q = 0 then continue; end if;
    perform public._movimentar((itj->>'produto_id')::bigint, 'implantacao', v_q,
      coalesce((itj->>'custo_unitario')::numeric, 0) / v_f,
      jsonb_build_object('observacao', coalesce(public._texto(p,'observacao'), 'Implantação de saldo'),
                         'qtd_informada', (itj->>'quantidade')::numeric, 'unidade_informada', itj->>'unidade'));
    update public.contagem_inicial set situacao = 'implantada', implantado_por = auth.uid(), implantado_em = now()
     where produto_id = (itj->>'produto_id')::bigint and situacao = 'pendente';
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  return v_n;
end $$;

revoke execute on function public.salvar_contagem_inicial(jsonb) from public, anon;
grant execute on function public.salvar_contagem_inicial(jsonb), public.implantar_saldo(jsonb), public.pode(text) to authenticated;

insert into public.versao_banco (versao, descricao) values ('1.3.0', 'Contagem inicial pelo almoxarifado (saldo inicial em duas etapas)')
on conflict (versao) do nothing;

insert into public.versao_banco (versao, descricao) values ('1.3.3', 'Fornecedor pessoa física/jurídica; CNPJ/CPF sem pontuação e com conferência dos dígitos')
on conflict (versao) do nothing;


-- =====================================================================
-- Sistema de Compras e Estoque PSS
-- Arquivo 04 de 04: PARÂMETROS INICIAIS e PRIMEIRO ADMINISTRADOR
-- =====================================================================

insert into public.parametros (chave, valor, descricao) values
 ('empresa_nome',          'Indústria e Comércio de Pães São Sebastião', 'Nome no cabeçalho do pedido de compra'),
 ('empresa_cnpj',          '',            'CNPJ no cabeçalho do pedido'),
 ('empresa_endereco',      'Franca/SP',   'Endereço no cabeçalho do pedido'),
 ('empresa_telefone',      '',            'Telefone no cabeçalho do pedido'),
 ('pedido_rodape',         'Favor informar o número do pedido na nota fiscal.', 'Texto no rodapé do pedido'),
 ('permitir_saldo_negativo','sim',        'sim = deixa dar saída mesmo sem saldo (fica alerta); nao = bloqueia'),
 ('janela_consumo_dias',   '90',          'Quantos dias para trás usar na média de consumo'),
 ('dias_minimos_calculo',  '30',          'Dias de uso necessários para mostrar o estoque mínimo calculado'),
 ('nivel_servico_z',       '1.65',        'Fator de segurança (1,65 = 95% de chance de não faltar)'),
 ('ciclo_compra_dias',     '30',          'Para quantos dias de consumo a sugestão de compra deve abastecer'),
 ('prazo_entrega_padrao',  '7',           'Prazo de entrega (dias) usado quando não há histórico nem cadastro'),
 ('usar_minimo',           'definido',    'Qual mínimo usar nos alertas: definido, calculado ou maior')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------
-- PRIMEIRO ADMINISTRADOR
-- 1) Crie o seu login no painel: Authentication -> Users -> Add user -> Create new user
--    e-mail: ithalo@estoque.pss   senha: (a sua; NUNCA escreva em arquivo)   marque "Auto Confirm User"
-- 2) Depois rode só a linha abaixo:
-- update public.perfis set papeis = array['admin'], ativo = true, nome = 'Ithalo', funcao = 'Controladoria' where usuario = 'ithalo';
-- 3) Os outros usuários são criados DENTRO do sistema (Usuários e acessos -> Novo usuário).
-- ---------------------------------------------------------------------


-- =====================================================================
-- 003 · VERSÃO 2.0 — ESTOQUE POR LOCAL, TRANSFERÊNCIAS, REQUISIÇÃO,
--       NOVO FLUXO DA PRODUÇÃO (PESAGEM → MISTURA → MACEIRAS) E CUSTOS
-- Rodar UMA vez no Supabase (SQL Editor › New query › colar tudo › Run).
-- Só ACRESCENTA: nenhum cadastro, pedido ou movimento é apagado.
-- Pode rodar duas vezes sem estragar.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PAPEL NOVO (padeiro), CATEGORIAS NOVAS E TIPOS DE MOVIMENTO NOVOS
-- ---------------------------------------------------------------------
alter table public.perfis drop constraint if exists perfis_papeis_check;
alter table public.perfis add constraint perfis_papeis_check check (papeis <@ array['admin','comprador','almoxarifado','recebimento',
  'pesagem','engenharia','diretoria','financeiro','faturamento','padeiro']::text[]);

alter table public.produtos drop constraint if exists produtos_categoria_check;
alter table public.produtos add constraint produtos_categoria_check check (categoria in
  ('materia_prima','embalagem','escritorio','limpeza','outros','intermediario','produto_acabado'));

alter table public.movimentos drop constraint if exists movimentos_tipo_check;
alter table public.movimentos add constraint movimentos_tipo_check check (tipo in ('implantacao','entrada','saida_receita',
  'saida_avulsa','saida_almox','inventario','correcao',
  'transferencia','consumo','entrada_producao','perda','entrada_manual'));

-- ---------------------------------------------------------------------
-- 2. UNIDADES E LOCAIS
-- ---------------------------------------------------------------------
create table if not exists public.unidades (
  id        bigint generated always as identity primary key,
  nome      text not null unique,                 -- ex.: Matriz
  cidade    text,
  ativa     boolean not null default true,
  criado_em timestamptz not null default now()
);

create table if not exists public.locais (
  id         bigint generated always as identity primary key,
  unidade_id bigint not null references public.unidades(id),
  nome       text not null,                       -- ex.: Almoxarifado
  tipo       text not null default 'outro' check (tipo in ('almoxarifado','deposito','pesagem','maceiras','pcp','expedicao','outro')),
  papeis     text[] not null default '{}',        -- quem opera este local (separa, envia, recebe, baixa)
  ordem      integer not null default 0,
  ativo      boolean not null default true,
  criado_em  timestamptz not null default now(),
  unique (unidade_id, nome)
);

-- saldo de cada produto em cada local
--   disponivel = livre para usar · separado = reservado para uma transferência (ainda no local)
--   qtd2 = segunda medida (ex.: nº de bobinas), quando o produto tem
create table if not exists public.estoque_local (
  produto_id     bigint not null references public.produtos(id),
  local_id       bigint not null references public.locais(id),
  disponivel     numeric(14,4) not null default 0,
  separado       numeric(14,4) not null default 0,
  qtd2_disponivel numeric(14,4) not null default 0,
  qtd2_separado   numeric(14,4) not null default 0,
  primary key (produto_id, local_id)
);

-- ---------------------------------------------------------------------
-- 3. PRODUTO: controle e forma de baixa, local padrão, 2ª medida, peso por embalagem
-- ---------------------------------------------------------------------
alter table public.produtos add column if not exists controla_estoque boolean not null default true;
alter table public.produtos add column if not exists baixa_producao   boolean not null default false;
alter table public.produtos add column if not exists baixa_requisicao boolean not null default true;
alter table public.produtos add column if not exists usado_na         text check (usado_na in ('pesagem','maceira'));
alter table public.produtos add column if not exists local_padrao_id  bigint references public.locais(id);
alter table public.produtos add column if not exists unidade2         text;          -- 2ª medida (ex.: bobina)
alter table public.produtos add column if not exists peso_embalagem_g numeric(12,4); -- embalagem controlada em kg
alter table public.produtos add column if not exists ficha_id         bigint;        -- mistura: de qual receita
alter table public.produtos drop constraint if exists produtos_baixa_check;
alter table public.produtos add constraint produtos_baixa_check
  check (not controla_estoque or baixa_producao or baixa_requisicao);

-- ---------------------------------------------------------------------
-- 4. PRODUÇÃO: linhas, maceiras, padeiros (operadores), receita
-- ---------------------------------------------------------------------
create table if not exists public.linhas_producao (
  id        bigint generated always as identity primary key,
  nome      text not null unique,                 -- pão de forma, hot dog, hambúrguer...
  ativo     boolean not null default true,
  criado_em timestamptz not null default now()
);

create table if not exists public.operadores (     -- padeiros (entram no tablet com nome + senha de 6 números)
  id        bigint generated always as identity primary key,
  nome      text not null,
  pin_sal   text,
  pin_hash  text,
  ativo     boolean not null default true,
  criado_em timestamptz not null default now()
);

create table if not exists public.maceiras (
  id            bigint generated always as identity primary key,
  local_id      bigint not null references public.locais(id),
  nome          text not null,
  capacidade_kg numeric(10,2),
  linhas        bigint[] not null default '{}',     -- linhas que costuma bater
  operadores    bigint[] not null default '{}',     -- padeiros habituais (só orientação)
  tempo_min     integer,                            -- tempo próprio da maceira (opcional)
  ordem         integer not null default 0,
  ativa         boolean not null default true,
  criado_em     timestamptz not null default now()
);

alter table public.fichas_tecnicas add column if not exists linha_id bigint references public.linhas_producao(id);
alter table public.fichas_tecnicas add column if not exists tempo_batelada_min integer check (tempo_batelada_min is null or tempo_batelada_min > 0);

alter table public.programacoes add column if not exists maceira_id  bigint references public.maceiras(id);
alter table public.programacoes add column if not exists operador_id bigint references public.operadores(id);
alter table public.programacoes add column if not exists prioridade  integer not null default 0;
alter table public.programacoes add column if not exists origem_id   bigint references public.programacoes(id);  -- dividida de outra

alter table public.producoes add column if not exists local_id bigint references public.locais(id);

-- ---------------------------------------------------------------------
-- 5. TRANSFERÊNCIAS E REQUISIÇÕES
-- ---------------------------------------------------------------------
create table if not exists public.requisicoes (
  id              bigint generated always as identity primary key,
  origem_id       bigint not null references public.locais(id),   -- quem atende (ex.: Almoxarifado)
  destino_id      bigint not null references public.locais(id),   -- quem pediu (ex.: PCP)
  situacao        text not null default 'pendente' check (situacao in ('pendente','parcial','atendida','encerrada','cancelada')),
  observacao      text,
  solicitante_id  uuid references auth.users(id) default auth.uid(),
  criado_em       timestamptz not null default now(),
  encerrada_em    timestamptz,
  encerrada_por   uuid references auth.users(id),
  encerrada_motivo text
);
create table if not exists public.requisicao_itens (
  id             bigint generated always as identity primary key,
  requisicao_id  bigint not null references public.requisicoes(id),
  produto_id     bigint not null references public.produtos(id),
  quantidade     numeric(14,4) not null check (quantidade > 0),   -- unidade de estoque
  qtd2           numeric(14,4),                                    -- se pediu em bobinas (informativo)
  atendido       numeric(14,4) not null default 0                  -- separado/enviado até agora
);
create index if not exists requisicao_itens_req_idx on public.requisicao_itens (requisicao_id);

create table if not exists public.anexos (
  id         bigint generated always as identity primary key,
  nome       text not null,
  tipo       text,
  conteudo   text not null,                           -- base64 (até ~3 MB)
  criado_por uuid references auth.users(id) default auth.uid(),
  criado_em  timestamptz not null default now()
);

create table if not exists public.transferencias (
  id               bigint generated always as identity primary key,
  origem_id        bigint not null references public.locais(id),
  destino_id       bigint not null references public.locais(id),
  situacao         text not null default 'separada' check (situacao in ('separada','enviada','recebida','cancelada')),
  requisicao_id    bigint references public.requisicoes(id),
  anterior_id      bigint references public.transferencias(id),    -- volta de diferença no recebimento
  observacao       text,
  anexo_id         bigint references public.anexos(id),
  separado_por     uuid references auth.users(id),
  separado_em      timestamptz not null default now(),
  enviado_por      uuid references auth.users(id),
  enviado_em       timestamptz,
  recebido_por     uuid references auth.users(id),
  recebido_em      timestamptz,
  recebido_obs     text,
  cancelado_por    uuid references auth.users(id),
  cancelado_em     timestamptz,
  cancelado_motivo text,
  operador_id      bigint references public.operadores(id)          -- padeiro que recebeu (tablet)
);
create index if not exists transferencias_sit_idx on public.transferencias (situacao);
create table if not exists public.transferencia_itens (
  id                 bigint generated always as identity primary key,
  transferencia_id   bigint not null references public.transferencias(id),
  produto_id         bigint not null references public.produtos(id),
  quantidade         numeric(14,4) not null check (quantidade > 0),   -- separada/enviada
  qtd2               numeric(14,4),
  recebido           numeric(14,4),
  qtd2_recebido      numeric(14,4),
  requisicao_item_id bigint references public.requisicao_itens(id),
  programacao_id     bigint references public.programacoes(id)       -- misturas: de qual programação
);
create index if not exists transferencia_itens_t_idx on public.transferencia_itens (transferencia_id);

-- ---------------------------------------------------------------------
-- 6. BATELADAS (cada batida da maceira) E SEU CUSTO
-- ---------------------------------------------------------------------
create table if not exists public.bateladas (
  id                bigint generated always as identity primary key,
  programacao_id    bigint references public.programacoes(id),
  ficha_id          bigint not null references public.fichas_tecnicas(id),
  maceira_id        bigint references public.maceiras(id),
  operador_id       bigint references public.operadores(id),
  usuario_id        uuid references auth.users(id) default auth.uid(),
  iniciada_em       timestamptz not null default now(),
  situacao          text not null default 'em_producao' check (situacao in ('em_producao','finalizada','cancelada')),
  itens             jsonb,          -- farinha/fermento usados [{produto_id, quantidade, padrao, trocou_de}]
  rendimento_padrao numeric(12,3),
  quantidade_produzida numeric(12,3),
  finalizada_em     timestamptz,
  finalizada_por    uuid references auth.users(id),
  cancelada_motivo  text,
  observacao        text
);
create index if not exists bateladas_prog_idx on public.bateladas (programacao_id);
create index if not exists bateladas_ini_idx on public.bateladas (iniciada_em);

-- custo fica numa tabela só para quem vê custos (controladoria e diretoria)
create table if not exists public.batelada_custos (
  batelada_id      bigint primary key references public.bateladas(id),
  custo_mistura    numeric(16,4) not null default 0,
  custo_maceira    numeric(16,4) not null default 0,    -- farinha + fermento usados
  custo_embalagem  numeric(16,4) not null default 0,    -- calculado (não baixa estoque enquanto a embalagem for "por requisição")
  custo_total      numeric(16,4) not null default 0,
  custo_unitario   numeric(16,6),
  custo_padrao     numeric(16,4),                       -- ficha × custo médio do dia (comparação)
  detalhe          jsonb
);

-- ---------------------------------------------------------------------
-- 7. MOVIMENTOS: local, transferência, batelada, 2ª medida
-- ---------------------------------------------------------------------
alter table public.movimentos add column if not exists local_id         bigint references public.locais(id);
alter table public.movimentos add column if not exists qtd_local        numeric(14,4);   -- efeito no saldo físico do local
alter table public.movimentos add column if not exists disp_delta       numeric(14,4);
alter table public.movimentos add column if not exists sep_delta        numeric(14,4);
alter table public.movimentos add column if not exists saldo_local_apos numeric(14,4);
alter table public.movimentos add column if not exists qtd2             numeric(14,4);
alter table public.movimentos add column if not exists transferencia_id bigint references public.transferencias(id);
alter table public.movimentos add column if not exists batelada_id      bigint references public.bateladas(id);
alter table public.movimentos add column if not exists requisicao_id    bigint references public.requisicoes(id);
alter table public.movimentos add column if not exists programacao_id   bigint references public.programacoes(id);
alter table public.movimentos add column if not exists operador_id      bigint references public.operadores(id);
alter table public.movimentos add column if not exists etapa            text;    -- transferência: separacao, envio, recebimento, cancelamento...
create index if not exists movimentos_local_idx on public.movimentos (local_id, data_hora);
create index if not exists movimentos_transf_idx on public.movimentos (transferencia_id);

-- ---------------------------------------------------------------------
-- 8. DADOS INICIAIS: unidade Matriz, locais, parâmetros, local padrão
-- ---------------------------------------------------------------------
insert into public.unidades (nome, cidade) values ('Matriz', 'Franca/SP') on conflict (nome) do nothing;
insert into public.locais (unidade_id, nome, tipo, papeis, ordem)
select u.id, l.nome, l.tipo, l.papeis, l.ordem
  from public.unidades u,
       (values ('Almoxarifado',      'almoxarifado', array['almoxarifado','recebimento'], 1),
               ('Depósito Produção', 'deposito',     array['almoxarifado','recebimento','padeiro'], 2),
               ('Pesagem',           'pesagem',      array['pesagem'], 3),
               ('Produção Maceiras', 'maceiras',     array['padeiro'], 4),
               ('PCP',               'pcp',          array['engenharia'], 5)) as l(nome, tipo, papeis, ordem)
 where u.nome = 'Matriz'
on conflict (unidade_id, nome) do nothing;

insert into public.parametros (chave, valor, descricao) values
  ('producao_tolerancia_min', '10', 'Produção: minutos de tolerância no início do dia, depois da primeira mistura recebida'),
  ('producao_tempo_padrao_min', '20', 'Produção: tempo médio da batelada quando a receita não tem tempo próprio (minutos)'),
  ('producao_prazo_finalizar_h', '12', 'Produção: horas para avisar batelada sem finalizar'),
  ('mistura_parada_h', '4', 'Produção: horas para avisar mistura pesada e não enviada')
on conflict (chave) do nothing;

-- forma de baixa e local padrão dos produtos que já existem (só onde ainda está vazio)
update public.produtos set baixa_producao = true, baixa_requisicao = true
 where categoria = 'materia_prima' and local_padrao_id is null;
update public.produtos set baixa_producao = false, baixa_requisicao = true
 where categoria <> 'materia_prima' and local_padrao_id is null;
update public.produtos set usado_na = case when coalesce(grupo,'') ~* '(farinha|fermento)' or descricao ~* '^(farinha|fermento)' then 'maceira' else 'pesagem' end
 where categoria = 'materia_prima' and usado_na is null;
update public.produtos p set local_padrao_id = (
    select l.id from public.locais l join public.unidades u on u.id = l.unidade_id
     where u.nome = 'Matriz' and l.tipo = case
       when p.categoria = 'materia_prima' and p.usado_na = 'maceira' then 'deposito'
       when p.categoria = 'materia_prima' then 'pesagem'
       else 'almoxarifado' end)
 where p.local_padrao_id is null;
update public.produtos set unidade2 = 'bobina' where unidade2 is null and coalesce(unidade_compra,'') = 'bobina';

-- saldo atual de cada produto vai para o seu local padrão (uma vez só)
insert into public.estoque_local (produto_id, local_id, disponivel)
select p.id, p.local_padrao_id, p.saldo from public.produtos p
 where p.local_padrao_id is not null
   and not exists (select 1 from public.estoque_local e where e.produto_id = p.id)
   and p.saldo <> 0;

-- ---------------------------------------------------------------------
-- 9. FUNÇÕES DE APOIO
-- ---------------------------------------------------------------------
create or replace function public._matriz()
returns bigint language sql stable security definer set search_path = public as $$
  select coalesce((select id from public.unidades where nome = 'Matriz'), (select min(id) from public.unidades))
$$;

create or replace function public._local_tipo(p_tipo text, p_unidade bigint default null)
returns bigint language sql stable security definer set search_path = public as $$
  select id from public.locais where tipo = p_tipo and ativo and unidade_id = coalesce(p_unidade, public._matriz())
  order by ordem, id limit 1
$$;

create or replace function public._local_do_produto(p_produto bigint)
returns bigint language sql stable security definer set search_path = public as $$
  select coalesce((select local_padrao_id from public.produtos where id = p_produto), public._local_tipo('almoxarifado'))
$$;

-- o usuário opera este local? (administrador opera todos)
create or replace function public._opera_local(p_local bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce('admin' = any(public.meus_papeis())
      or exists (select 1 from public.locais l where l.id = p_local and l.papeis && public.meus_papeis()), false)
$$;

create or replace function public._exigir_local(p_local bigint)
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if not public._opera_local(p_local) then
    raise exception 'Você não opera o local %.', coalesce((select nome from public.locais where id = p_local), p_local::text)
      using errcode = '42501';
  end if;
end $$;

create or replace function public._nome_local(p_local bigint)
returns text language sql stable security definer set search_path = public as $$
  select l.nome || case when (select count(*) from public.unidades where ativa) > 1 then ' (' || u.nome || ')' else '' end
    from public.locais l join public.unidades u on u.id = l.unidade_id where l.id = p_local
$$;

-- padeiro: confere a senha de 6 números
create or replace function public._operador_ok(p_operador bigint, p_pin text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.operadores o where o.id = p_operador and o.ativo
                   and o.pin_hash = encode(sha256(convert_to(coalesce(o.pin_sal,'') || coalesce(p_pin,''), 'UTF8')), 'hex'))
$$;

-- ---------------------------------------------------------------------
-- 10. MOVIMENTAR (agora com local): todo movimento de empresa passa aqui
--     extra: local_id (padrão = local do produto), qtd2, transferencia_id, batelada_id, ...
-- ---------------------------------------------------------------------
create or replace function public._movimentar(p_produto bigint, p_tipo text, p_qtd numeric,
                                              p_custo numeric, p_extra jsonb default '{}'::jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  v public.produtos;
  v_custo_mov numeric;
  v_novo_medio numeric;
  v_base numeric;
  v_id bigint;
  v_local bigint;
  v_q2 numeric := (p_extra->>'qtd2')::numeric;
  e public.estoque_local;
begin
  if p_qtd is null or p_qtd = 0 then
    raise exception 'Quantidade zerada não gera movimento.';
  end if;
  select * into v from public.produtos where id = p_produto for update;
  if not found then raise exception 'Produto % não encontrado.', p_produto; end if;
  if not v.controla_estoque then return null; end if;   -- produto sem controle de estoque: não movimenta
  v_local := coalesce((p_extra->>'local_id')::bigint, v.local_padrao_id, public._local_tipo('almoxarifado'));

  insert into public.estoque_local (produto_id, local_id) values (p_produto, v_local) on conflict do nothing;
  select * into e from public.estoque_local where produto_id = p_produto and local_id = v_local for update;

  if coalesce(public._param('permitir_saldo_negativo'), 'sim') = 'nao' and p_qtd < 0
     and (v.saldo + p_qtd < 0 or e.disponivel + p_qtd < 0) then
    raise exception 'Saldo insuficiente de % (%) em %: disponível % %, saída de % %.',
      v.codigo, v.descricao, public._nome_local(v_local), round(e.disponivel, 3), v.unidade_estoque, round(-p_qtd, 3), v.unidade_estoque;
  end if;

  v_novo_medio := v.custo_medio;
  if p_custo is not null and p_custo >= 0 then
    v_custo_mov := p_custo;
    v_base := greatest(v.saldo, 0);
    if v_base + p_qtd > 0 then
      v_novo_medio := (v_base * v.custo_medio + p_qtd * p_custo) / (v_base + p_qtd);
    end if;
    if v_novo_medio < 0 or (v.saldo <= 0 and p_qtd > 0) then
      v_novo_medio := case when p_qtd > 0 then p_custo else v.custo_medio end;
    end if;
  else
    v_custo_mov := v.custo_medio;
  end if;

  update public.produtos
     set saldo = saldo + p_qtd, custo_medio = round(v_novo_medio, 6)
   where id = p_produto;

  -- 2ª medida (bobinas): entra/sai junto; se zerou o kg, zera as bobinas também
  if v_q2 is null and v.unidade2 is not null and p_qtd < 0 and e.qtd2_disponivel > 0 and e.disponivel > 0 then
    v_q2 := -round(e.qtd2_disponivel * least(-p_qtd / e.disponivel, 1), 4);
  end if;
  update public.estoque_local
     set disponivel = disponivel + p_qtd,
         qtd2_disponivel = case when disponivel + p_qtd <= 0.0001 and p_qtd < 0 then 0
                                else greatest(qtd2_disponivel + coalesce(v_q2, 0), 0) end
   where produto_id = p_produto and local_id = v_local;

  insert into public.movimentos (produto_id, tipo, quantidade, qtd_informada, unidade_informada,
      custo_unitario, valor, saldo_apos, motivo, observacao, destino, usuario_id,
      recebimento_id, pedido_item_id, producao_id, inventario_id, corrige_id,
      local_id, qtd_local, disp_delta, sep_delta, saldo_local_apos, qtd2,
      transferencia_id, batelada_id, requisicao_id, programacao_id, operador_id, etapa)
  values (p_produto, p_tipo, p_qtd,
      (p_extra->>'qtd_informada')::numeric, p_extra->>'unidade_informada',
      round(v_custo_mov, 6), round(p_qtd * v_custo_mov, 2), v.saldo + p_qtd,
      public._texto(p_extra, 'motivo'), public._texto(p_extra, 'observacao'),
      public._texto(p_extra, 'destino'), auth.uid(),
      (p_extra->>'recebimento_id')::bigint, (p_extra->>'pedido_item_id')::bigint,
      (p_extra->>'producao_id')::bigint, (p_extra->>'inventario_id')::bigint,
      (p_extra->>'corrige_id')::bigint,
      v_local, p_qtd, p_qtd, 0, e.disponivel + e.separado + p_qtd, v_q2,
      (p_extra->>'transferencia_id')::bigint, (p_extra->>'batelada_id')::bigint,
      (p_extra->>'requisicao_id')::bigint, (p_extra->>'programacao_id')::bigint,
      (p_extra->>'operador_id')::bigint, public._texto(p_extra, 'etapa'))
  returning id into v_id;
  return v_id;
end $$;

-- movimento SÓ do local (transferência): não muda o saldo nem o custo da empresa
create or replace function public._mov_local(p_produto bigint, p_local bigint, p_disp numeric, p_sep numeric,
                                             p_q2disp numeric, p_q2sep numeric, p_extra jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v public.produtos; e public.estoque_local; v_id bigint;
begin
  select * into v from public.produtos where id = p_produto for update;
  if not v.controla_estoque then return null; end if;
  insert into public.estoque_local (produto_id, local_id) values (p_produto, p_local) on conflict do nothing;
  select * into e from public.estoque_local where produto_id = p_produto and local_id = p_local for update;
  if coalesce(public._param('permitir_saldo_negativo'), 'sim') = 'nao' and e.disponivel + p_disp < -0.0001 then
    raise exception 'Saldo insuficiente de % em %: disponível %.', v.descricao, public._nome_local(p_local), round(e.disponivel, 3);
  end if;
  update public.estoque_local set disponivel = disponivel + p_disp, separado = greatest(separado + p_sep, 0),
         qtd2_disponivel = greatest(qtd2_disponivel + coalesce(p_q2disp, 0), 0),
         qtd2_separado = greatest(qtd2_separado + coalesce(p_q2sep, 0), 0)
   where produto_id = p_produto and local_id = p_local;
  insert into public.movimentos (produto_id, tipo, quantidade, custo_unitario, valor, saldo_apos, observacao, motivo, usuario_id,
      local_id, qtd_local, disp_delta, sep_delta, saldo_local_apos, qtd2, transferencia_id, requisicao_id, programacao_id, operador_id, etapa)
  values (p_produto, 'transferencia', 0, round(v.custo_medio, 6), round((p_disp + p_sep) * v.custo_medio, 2), v.saldo,
      public._texto(p_extra,'observacao'), public._texto(p_extra,'motivo'), auth.uid(),
      p_local, p_disp + p_sep, p_disp, p_sep, e.disponivel + e.separado + p_disp + p_sep,
      coalesce(p_q2disp, 0) + coalesce(p_q2sep, 0),
      (p_extra->>'transferencia_id')::bigint, (p_extra->>'requisicao_id')::bigint, (p_extra->>'programacao_id')::bigint,
      (p_extra->>'operador_id')::bigint, public._texto(p_extra,'etapa'))
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------------
-- 11. PERMISSÕES (matriz nova)
-- ---------------------------------------------------------------------
create or replace function public.acesso_amplo()
returns boolean language sql stable security definer set search_path = public as $$
  select public.usuario_ativo() and public.meus_papeis() &&
         array['admin','comprador','almoxarifado','recebimento','pesagem','engenharia','diretoria','padeiro']::text[]
$$;

create or replace function public.pode(p_acao text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.meus_papeis() && (case p_acao
    when 'cadastro_produto'    then array['admin','comprador']
    when 'cadastro_fornecedor' then array['admin','comprador']
    when 'ficha_tecnica'       then array['admin','engenharia']
    when 'pedido'              then array['admin','comprador']
    when 'recebimento'         then array['admin','almoxarifado','recebimento']
    when 'saida_receita'       then array['admin','pesagem','almoxarifado']
    when 'saida_avulsa'        then array['admin','pesagem','almoxarifado','padeiro','engenharia']
    when 'saida_almox'         then array['admin','almoxarifado','recebimento']
    when 'inventario'          then array['admin','almoxarifado','recebimento']
    when 'corrigir'            then array['admin','almoxarifado']
    when 'implantacao'         then array['admin']
    when 'contagem_inicial'    then array['admin','almoxarifado']
    when 'usuarios'            then array['admin']
    when 'parametros'          then array['admin']
    when 'auditoria'           then array['admin','diretoria']
    when 'importacao'          then array['admin']
    when 'programacao'         then array['admin','engenharia']
    when 'financeiro'          then array['admin','financeiro']
    when 'data_pagamento'      then array['admin','comprador','financeiro']
    when 'previsao_producao'   then array['admin','engenharia','diretoria','financeiro','faturamento']
    when 'custos'              then array['admin','diretoria']
    when 'requisicao'          then array['admin','engenharia']
    when 'producao_config'     then array['admin','engenharia']
    when 'batelada'            then array['admin','padeiro','engenharia']
    when 'finalizar_batelada'  then array['admin','engenharia']
    when 'consumo'             then array['admin','engenharia','almoxarifado','padeiro','pesagem']
    when 'locais'              then array['admin']
    else array[]::text[] end)::text[], false)
$$;

-- ---------------------------------------------------------------------
-- 12. CADASTROS: produto (campos novos), unidades, locais, linhas, maceiras, padeiros
-- ---------------------------------------------------------------------
create or replace function public.salvar_produto(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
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
  if v_usado is not null and v_usado not in ('pesagem','maceira') then raise exception 'Usado na: pesagem ou maceira.'; end if;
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
end $$;

create or replace function public.salvar_unidade(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint;
begin
  perform public._exigir('locais');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da unidade.'; end if;
  if exists (select 1 from public.unidades where lower(nome) = lower(btrim(p->>'nome')) and id is distinct from v_id) then
    raise exception 'Já existe uma unidade com este nome.'; end if;
  if v_id is null then
    insert into public.unidades (nome, cidade, ativa) values (btrim(p->>'nome'), public._texto(p,'cidade'), coalesce((p->>'ativa')::boolean, true))
    returning id into v_id;
  else
    update public.unidades set nome = btrim(p->>'nome'), cidade = public._texto(p,'cidade'), ativa = coalesce((p->>'ativa')::boolean, true)
     where id = v_id;
    if not found then raise exception 'Unidade não encontrada.'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.salvar_local(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint;
        v_papeis text[] := coalesce((select array_agg(x) from jsonb_array_elements_text(p->'papeis') x), '{}');
begin
  perform public._exigir('locais');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome do local.'; end if;
  if (p->>'unidade_id') is null or not exists (select 1 from public.unidades where id = (p->>'unidade_id')::bigint) then
    raise exception 'Escolha a unidade do local.'; end if;
  if coalesce(p->>'tipo','outro') not in ('almoxarifado','deposito','pesagem','maceiras','pcp','expedicao','outro') then
    raise exception 'Tipo de local inválido.'; end if;
  if not (v_papeis <@ array['admin','comprador','almoxarifado','recebimento','pesagem','engenharia','diretoria','padeiro']::text[]) then
    raise exception 'Papel inválido no local.'; end if;
  if exists (select 1 from public.locais where unidade_id = (p->>'unidade_id')::bigint and lower(nome) = lower(btrim(p->>'nome'))
             and id is distinct from v_id) then raise exception 'Já existe um local com este nome nesta unidade.'; end if;
  if v_id is null then
    insert into public.locais (unidade_id, nome, tipo, papeis, ordem, ativo)
    values ((p->>'unidade_id')::bigint, btrim(p->>'nome'), coalesce(p->>'tipo','outro'), v_papeis,
            coalesce((p->>'ordem')::int, 0), coalesce((p->>'ativo')::boolean, true))
    returning id into v_id;
  else
    if coalesce((p->>'ativo')::boolean, true) = false and exists (select 1 from public.estoque_local
        where local_id = v_id and (abs(disponivel) > 0.0001 or abs(separado) > 0.0001)) then
      raise exception 'Este local ainda tem estoque: transfira ou ajuste antes de desativar.';
    end if;
    update public.locais set unidade_id = (p->>'unidade_id')::bigint, nome = btrim(p->>'nome'), tipo = coalesce(p->>'tipo','outro'),
           papeis = v_papeis, ordem = coalesce((p->>'ordem')::int, 0), ativo = coalesce((p->>'ativo')::boolean, true)
     where id = v_id;
    if not found then raise exception 'Local não encontrado.'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.salvar_linha(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint;
begin
  perform public._exigir('producao_config');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da linha.'; end if;
  if exists (select 1 from public.linhas_producao where lower(nome) = lower(btrim(p->>'nome')) and id is distinct from v_id) then
    raise exception 'Já existe uma linha com este nome.'; end if;
  if v_id is null then
    insert into public.linhas_producao (nome, ativo) values (btrim(p->>'nome'), coalesce((p->>'ativo')::boolean, true)) returning id into v_id;
  else
    update public.linhas_producao set nome = btrim(p->>'nome'), ativo = coalesce((p->>'ativo')::boolean, true) where id = v_id;
  end if;
  return v_id;
end $$;

create or replace function public.salvar_maceira(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint;
        v_lin bigint[] := coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(p->'linhas') x), '{}');
        v_op bigint[] := coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(p->'operadores') x), '{}');
        v_local bigint := coalesce((p->>'local_id')::bigint, public._local_tipo('maceiras'));
begin
  perform public._exigir('producao_config');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da maceira.'; end if;
  if v_local is null then raise exception 'Cadastre antes o local Produção Maceiras.'; end if;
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
    if not found then raise exception 'Maceira não encontrada.'; end if;
  end if;
  return v_id;
end $$;

-- padeiro: nome e senha de 6 números (a senha nunca volta para a tela)
create or replace function public.salvar_operador(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_pin text := public._texto(p,'pin'); v_sal text;
begin
  perform public._exigir('producao_config');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome do padeiro.'; end if;
  if v_pin is not null and v_pin !~ '^[0-9]{6}$' then raise exception 'A senha do padeiro precisa ter exatamente 6 números.'; end if;
  if v_id is null and v_pin is null then raise exception 'Informe a senha de 6 números do padeiro.'; end if;
  if v_pin is not null then v_sal := md5(random()::text || clock_timestamp()::text); end if;
  if v_id is null then
    insert into public.operadores (nome, pin_sal, pin_hash, ativo)
    values (btrim(p->>'nome'), v_sal, encode(sha256(convert_to(v_sal || v_pin, 'UTF8')), 'hex'), coalesce((p->>'ativo')::boolean, true))
    returning id into v_id;
  else
    update public.operadores set nome = btrim(p->>'nome'), ativo = coalesce((p->>'ativo')::boolean, true),
           pin_sal = coalesce(v_sal, pin_sal),
           pin_hash = case when v_pin is not null then encode(sha256(convert_to(v_sal || v_pin, 'UTF8')), 'hex') else pin_hash end
     where id = v_id;
    if not found then raise exception 'Padeiro não encontrado.'; end if;
  end if;
  return v_id;
end $$;

-- tempos da produção (o PCP ajusta: tolerância, tempo padrão, prazo para finalizar, mistura parada)
create or replace function public.salvar_parametros_producao(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  perform public._exigir('producao_config');
  for k, v in select * from jsonb_each_text(p) loop
    if k not in ('producao_tolerancia_min','producao_tempo_padrao_min','producao_prazo_finalizar_h','mistura_parada_h') then
      raise exception 'Configuração não permitida aqui: %', k; end if;
    if v !~ '^[0-9]+$' or v::int <= 0 or v::int > 1440 then raise exception 'Valor inválido para %: use um número inteiro maior que zero.', k; end if;
    update public.parametros set valor = v where chave = k;
  end loop;
end $$;

create or replace function public.entrar_operador(p_operador bigint, p_pin text)
returns boolean language plpgsql stable security definer set search_path = public as $$
begin
  perform public._exigir('batelada');
  if not public._operador_ok(p_operador, p_pin) then raise exception 'Senha incorreta.'; end if;
  return true;
end $$;

-- ---------------------------------------------------------------------
-- 13. FICHA TÉCNICA: aceita embalagem (só para custo), linha e tempo da batelada
--     embalagem na ficha = quantas embalagens por unidade produzida (ex.: 1 por pão)
-- ---------------------------------------------------------------------
create or replace function public.salvar_ficha(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_old public.fichas_tecnicas; it jsonb; r record;
        v_novos jsonb := '{}'::jsonb; v_desc text[] := '{}'; v_pid bigint; v_q numeric;
        k text; v text; v_pr public.produtos; v_n int := 0; v_cat text;
begin
  perform public._exigir('ficha_tecnica');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da ficha técnica.'; end if;
  if public._texto(p,'rendimento_qtd') is null and public._texto(p,'rendimento') ~ '^\s*[0-9][0-9.]*(,[0-9]+)?\s*\S' then
    p := p || jsonb_build_object(
      'rendimento_qtd', replace(replace(substring(p->>'rendimento' from '^\s*([0-9][0-9.]*(,[0-9]+)?)'), '.', ''), ',', '.'),
      'rendimento_unidade', coalesce(public._texto(p,'rendimento_unidade'), btrim(regexp_replace(p->>'rendimento', '^\s*[0-9][0-9.]*(,[0-9]+)?\s*', ''))));
  end if;
  if public._texto(p,'rendimento_qtd') is not null and (p->>'rendimento_qtd')::numeric <= 0 then
    raise exception 'O rendimento precisa ser maior que zero.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int <= 0 then
    raise exception 'O tempo da batelada precisa ser maior que zero.';
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) = 0 then
    raise exception 'A ficha técnica precisa de pelo menos 1 ingrediente.';
  end if;
  if public._texto(p,'codigo') is not null and exists (select 1 from public.fichas_tecnicas
       where lower(codigo) = lower(btrim(p->>'codigo')) and id is distinct from v_id) then
    raise exception 'Já existe uma ficha técnica com o código %.', p->>'codigo';
  end if;
  for it in select * from jsonb_array_elements(p->'itens') loop
    v_pid := (it->>'produto_id')::bigint;
    select categoria into v_cat from public.produtos where id = v_pid;
    if v_cat is null or v_cat not in ('materia_prima','embalagem') then
      raise exception 'Ficha técnica só aceita matéria-prima e embalagem (produto %).', v_pid;
    end if;
    if coalesce((it->>'quantidade')::numeric, 0) <= 0 then
      raise exception 'Quantidade do ingrediente precisa ser maior que zero.';
    end if;
    v_q := case when v_cat = 'embalagem' then (it->>'quantidade')::numeric      -- por unidade produzida
                else (it->>'quantidade')::numeric * public._fator(v_pid, it->>'unidade') end;
    v_novos := jsonb_set(v_novos, array[v_pid::text], to_jsonb(coalesce((v_novos->>v_pid::text)::numeric, 0) + v_q));
  end loop;
  if not exists (select 1 from jsonb_object_keys(v_novos) k2 join public.produtos pr on pr.id = k2::bigint where pr.categoria = 'materia_prima') then
    raise exception 'A ficha técnica precisa de pelo menos 1 matéria-prima.';
  end if;

  if v_id is null then
    insert into public.fichas_tecnicas (codigo, nome, produto_final, rendimento, rendimento_qtd, rendimento_unidade, observacao, ativo,
        linha_id, tempo_batelada_min, atualizado_em, atualizado_por)
    values (coalesce(btrim(p->>'codigo'), 'R' || lpad((select coalesce(max(id),0)+1 from public.fichas_tecnicas)::text, 3, '0')),
            btrim(p->>'nome'), public._texto(p,'produto_final'), public._texto(p,'rendimento'),
            (public._texto(p,'rendimento_qtd'))::numeric, public._texto(p,'rendimento_unidade'),
            public._texto(p,'observacao'), coalesce((p->>'ativo')::boolean, true),
            (p->>'linha_id')::bigint, (p->>'tempo_batelada_min')::int, now(), auth.uid())
    returning id into v_id;
    select count(*) into v_n from jsonb_object_keys(v_novos);
    v_desc := array[format('Criou a ficha com %s %s', v_n, case when v_n = 1 then 'item' else 'itens' end)];
  else
    select * into v_old from public.fichas_tecnicas where id = v_id for update;
    if not found then raise exception 'Ficha técnica não encontrada.'; end if;
    if public._texto(p,'codigo') is not null and v_old.codigo is distinct from btrim(p->>'codigo') then
      v_desc := v_desc || format('código: "%s" → "%s"', v_old.codigo, btrim(p->>'codigo')); end if;
    if v_old.nome is distinct from btrim(p->>'nome') then
      v_desc := v_desc || format('nome: "%s" → "%s"', v_old.nome, btrim(p->>'nome')); end if;
    if v_old.produto_final is distinct from public._texto(p,'produto_final') then
      v_desc := v_desc || format('produto final: "%s" → "%s"', coalesce(v_old.produto_final,''), coalesce(public._texto(p,'produto_final'),'')); end if;
    if v_old.rendimento_qtd is distinct from (public._texto(p,'rendimento_qtd'))::numeric
       or v_old.rendimento_unidade is distinct from public._texto(p,'rendimento_unidade') then
      v_desc := v_desc || format('rendimento por receita: %s %s → %s %s', coalesce(public._fmt(v_old.rendimento_qtd),'–'), coalesce(v_old.rendimento_unidade,''),
                                 coalesce(public._fmt((public._texto(p,'rendimento_qtd'))::numeric),'–'), coalesce(public._texto(p,'rendimento_unidade'),'')); end if;
    if v_old.tempo_batelada_min is distinct from (p->>'tempo_batelada_min')::int then
      v_desc := v_desc || format('tempo da batelada: %s → %s min', coalesce(v_old.tempo_batelada_min::text,'–'), coalesce(p->>'tempo_batelada_min','–')); end if;
    if v_old.linha_id is distinct from (p->>'linha_id')::bigint then
      v_desc := v_desc || 'mudou a linha de produção'::text; end if;
    if v_old.observacao is distinct from public._texto(p,'observacao') then
      v_desc := v_desc || 'alterou a observação'::text; end if;
    if v_old.ativo is distinct from coalesce((p->>'ativo')::boolean, true) then
      v_desc := v_desc || (case when coalesce((p->>'ativo')::boolean, true) then 'reativou a ficha' else 'desativou a ficha' end); end if;
    update public.fichas_tecnicas set codigo = coalesce(btrim(p->>'codigo'), codigo), nome = btrim(p->>'nome'), produto_final = public._texto(p,'produto_final'),
      rendimento = public._texto(p,'rendimento'), rendimento_qtd = (public._texto(p,'rendimento_qtd'))::numeric,
      rendimento_unidade = public._texto(p,'rendimento_unidade'), observacao = public._texto(p,'observacao'),
      linha_id = (p->>'linha_id')::bigint, tempo_batelada_min = (p->>'tempo_batelada_min')::int,
      ativo = coalesce((p->>'ativo')::boolean, true), atualizado_em = now(), atualizado_por = auth.uid()
    where id = v_id;
    for r in select fi.id, fi.produto_id, fi.quantidade, pr.descricao, pr.unidade_estoque, pr.categoria
               from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = v_id order by fi.id loop
      if not (v_novos ? r.produto_id::text) then
        delete from public.ficha_itens where id = r.id;
        v_desc := v_desc || format('retirou %s (%s %s)', r.descricao, public._fmt(r.quantidade),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, r.quantidade) end);
      elsif abs((v_novos->>r.produto_id::text)::numeric - r.quantidade) > 0.00005 then
        update public.ficha_itens set quantidade = (v_novos->>r.produto_id::text)::numeric where id = r.id;
        v_desc := v_desc || format('%s: %s → %s %s', r.descricao, public._fmt(r.quantidade),
                                   public._fmt((v_novos->>r.produto_id::text)::numeric),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, (v_novos->>r.produto_id::text)::numeric) end);
      end if;
      v_novos := v_novos - r.produto_id::text;
    end loop;
  end if;
  for k, v in select key, value from jsonb_each_text(v_novos) loop
    insert into public.ficha_itens (ficha_id, produto_id, quantidade) values (v_id, k::bigint, v::numeric);
    if v_old.id is not null then
      select * into v_pr from public.produtos where id = k::bigint;
      v_desc := v_desc || format('incluiu %s (%s %s)', v_pr.descricao, public._fmt(v::numeric),
                                 case when v_pr.categoria = 'embalagem' then 'por unidade produzida' else public._un(v_pr.unidade_estoque, v::numeric) end);
    end if;
  end loop;
  if coalesce(array_length(v_desc, 1), 0) > 0 then
    insert into public.fichas_historico (ficha_id, usuario_id, descricao)
    values (v_id, auth.uid(), array_to_string(v_desc, '; '));
  end if;
  perform public._mistura_da_ficha(v_id);
  return v_id;
end $$;

-- produto intermediário "Mistura – receita" (o balde da pesagem): criado sozinho
create or replace function public._mistura_da_ficha(p_ficha bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint; f public.fichas_tecnicas;
begin
  select id into v_id from public.produtos where ficha_id = p_ficha and categoria = 'intermediario';
  select * into f from public.fichas_tecnicas where id = p_ficha;
  if v_id is not null then
    update public.produtos set descricao = 'Mistura – ' || f.nome, ativo = f.ativo
     where id = v_id and (descricao <> 'Mistura – ' || f.nome or ativo <> f.ativo);
    return v_id;
  end if;
  insert into public.produtos (codigo, descricao, categoria, grupo, unidade_estoque, controla_estoque, baixa_producao, baixa_requisicao,
                               local_padrao_id, ficha_id, ativo, observacao)
  values ('MIS-' || f.codigo, 'Mistura – ' || f.nome, 'intermediario', 'Mistura', 'un', true, true, false,
          public._local_tipo('pesagem'), p_ficha, f.ativo, 'Produto intermediário: 1 un = 1 receita pesada (balde). Criado pelo sistema.')
  on conflict (codigo) do nothing
  returning id into v_id;
  if v_id is null then select id into v_id from public.produtos where codigo = 'MIS-' || f.codigo; end if;
  return v_id;
end $$;

-- misturas das fichas que já existem
do $$ declare r record; begin
  for r in select id from public.fichas_tecnicas loop perform public._mistura_da_ficha(r.id); end loop;
end $$;

-- ---------------------------------------------------------------------
-- 14. RECEBIMENTO: local de entrada e 2ª medida (bobinas)
-- ---------------------------------------------------------------------
create or replace function public.registrar_recebimento(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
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

  insert into public.recebimentos (pedido_id, fornecedor_id, nota_fiscal, observacao, usuario_id, comprador_avisado)
  values (v_pedido, coalesce(v_ped.fornecedor_id, (p->>'fornecedor_id')::bigint),
          public._texto(p,'nota_fiscal'), public._texto(p,'observacao'), auth.uid(),
          coalesce((p->>'comprador_avisado')::boolean, false))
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
end $$;

-- ---------------------------------------------------------------------
-- 15. SAÍDAS (avulsa e almoxarifado) com local; avulsa sempre permitida
-- ---------------------------------------------------------------------
create or replace function public.registrar_saida(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare v_tipo text := p->>'tipo'; itj jsonb; v_q numeric; v_n int := 0; v_local bigint := (p->>'local_id')::bigint;
        v_oper bigint := (p->>'operador_id')::bigint;
begin
  if v_tipo not in ('saida_avulsa','saida_almox') then raise exception 'Tipo de saída inválido.'; end if;
  perform public._exigir(v_tipo);
  if v_local is not null then perform public._exigir_local(v_local); end if;
  if v_oper is not null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  if v_tipo = 'saida_avulsa' and public._texto(p,'observacao') is null and public._texto(p,'motivo') is null then
    raise exception 'Na saída avulsa informe o motivo.';
  end if;
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
    if v_q < 0 then raise exception 'Quantidade não pode ser negativa.'; end if;
    if v_q = 0 then continue; end if;
    perform public._movimentar((itj->>'produto_id')::bigint, v_tipo, -v_q, null,
      jsonb_build_object('qtd_informada', (itj->>'quantidade')::numeric, 'unidade_informada', itj->>'unidade',
                         'observacao', coalesce(public._texto(itj,'observacao'), public._texto(p,'observacao')),
                         'destino', public._texto(p,'destino'), 'motivo', public._texto(p,'motivo'),
                         'local_id', coalesce(v_local, (itj->>'local_id')::bigint), 'operador_id', v_oper));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  return v_n;
end $$;

-- ---------------------------------------------------------------------
-- 16. INVENTÁRIO por local (conta o que está fisicamente no local)
-- ---------------------------------------------------------------------
create or replace function public.registrar_inventario(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_inv bigint; itj jsonb; v public.produtos; v_cont numeric; v_dif numeric; v_n int := 0;
        v_local bigint; v_fis numeric;
begin
  perform public._exigir('inventario');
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
    if public._texto(itj,'motivo') = 'outros' and public._texto(itj,'observacao') is null then
      raise exception 'Motivo "outros": escreva a observação do item % (%).', v.codigo, v.descricao;
    end if;
    insert into public.inventario_itens (inventario_id, produto_id, saldo_sistema, contado, diferenca, motivo, observacao)
    values (v_inv, v.id, v_fis, v_cont, v_dif,
            case when v_dif <> 0 then public._texto(itj,'motivo') end, public._texto(itj,'observacao'));
    if v_dif <> 0 then
      perform public._movimentar(v.id, 'inventario', v_dif, null,
        jsonb_build_object('inventario_id', v_inv, 'motivo', public._texto(itj,'motivo'),
                           'observacao', public._texto(itj,'observacao'), 'local_id', v_local,
                           'qtd_informada', (itj->>'contado')::numeric, 'unidade_informada', itj->>'unidade'));
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhum item contado.'; end if;
  return v_inv;
end $$;

-- correção usa o mesmo local do lançamento original
create or replace function public.corrigir_movimento(p_id bigint, p_quantidade_correta numeric,
                                                     p_unidade text, p_motivo text)
returns bigint language plpgsql security definer set search_path = public as $$
declare o public.movimentos; v_prod public.produtos; v_efetiva numeric; v_nova numeric; v_delta numeric;
        v_custo numeric; v_novo bigint; v_proprio boolean;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if nullif(btrim(p_motivo), '') is null then raise exception 'Informe o motivo da correção.'; end if;
  select * into o from public.movimentos where id = p_id;
  if not found then raise exception 'Lançamento não encontrado.'; end if;
  if o.tipo = 'correcao' then raise exception 'Corrija o lançamento original, não a correção.'; end if;
  if o.tipo in ('transferencia','entrada_producao') or o.batelada_id is not null then
    raise exception 'Este lançamento é automático (transferência ou produção): corrija pela própria tela de origem.';
  end if;

  v_proprio := o.usuario_id = auth.uid()
               and (o.data_hora at time zone 'America/Sao_Paulo')::date = public._hoje()
               and o.tipo in ('entrada','saida_receita','saida_avulsa','saida_almox','consumo');
  if o.tipo in ('implantacao','inventario') then
    if not ('admin' = any(public.meus_papeis())) then
      raise exception 'Só o administrador corrige implantação de saldo e inventário.' using errcode = '42501';
    end if;
  elsif not (public.pode('corrigir') or v_proprio) then
    raise exception 'Sem permissão: você só pode corrigir os seus próprios lançamentos do dia.' using errcode = '42501';
  end if;

  if p_quantidade_correta is null or p_quantidade_correta < 0 then
    raise exception 'Informe a quantidade correta (zero se o lançamento não deveria existir).';
  end if;
  select * into v_prod from public.produtos where id = o.produto_id;
  select o.quantidade + coalesce(sum(c.quantidade), 0) into v_efetiva
    from public.movimentos c where c.corrige_id = o.id;
  v_nova := sign(o.quantidade) * p_quantidade_correta * public._fator(o.produto_id, p_unidade);
  v_delta := round(v_nova - v_efetiva, 4);
  if v_delta = 0 then raise exception 'A quantidade informada é igual à atual; nada a corrigir.'; end if;

  v_custo := case when o.quantidade > 0 then o.custo_unitario end;
  v_novo := public._movimentar(o.produto_id, 'correcao', v_delta, v_custo,
    jsonb_build_object('corrige_id', o.id, 'motivo', btrim(p_motivo), 'local_id', o.local_id,
      'observacao', format('Corrige lançamento #%s: de %s para %s %s', o.id,
                           public._fmt(abs(v_efetiva)), public._fmt(abs(v_nova)), public._un(v_prod.unidade_estoque, abs(v_nova)))));

  if o.pedido_item_id is not null then
    update public.pedido_itens set qtd_recebida_base = greatest(qtd_recebida_base + v_delta, 0)
     where id = o.pedido_item_id;
    perform public._atualizar_status_pedido((select pedido_id from public.pedido_itens where id = o.pedido_item_id));
  end if;
  return v_novo;
end $$;

-- ---------------------------------------------------------------------
-- 17. TRANSFERÊNCIAS
--   criar_transferencia(p): {origem_id, destino_id, itens:[{produto_id, quantidade, unidade?, qtd2?, programacao_id?, requisicao_item_id?}],
--                            enviar?: bool, observacao?, requisicao_id?, anexo?: {nome, tipo, conteudo}}
--   separar → sai do disponível e fica "separado" na origem; enviar → sai da origem (em trânsito)
-- ---------------------------------------------------------------------
create or replace function public.criar_transferencia(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_org bigint := (p->>'origem_id')::bigint; v_dst bigint := (p->>'destino_id')::bigint;
        itj jsonb; v_q numeric; v_n int := 0; v_anexo bigint; v_req bigint := (p->>'requisicao_id')::bigint;
        v_oper bigint := (p->>'operador_id')::bigint; v_prod public.produtos;
begin
  perform public._exigir_local(v_org);
  if v_dst is null or not exists (select 1 from public.locais where id = v_dst and ativo) then raise exception 'Escolha o local de destino.'; end if;
  if v_org = v_dst then raise exception 'Origem e destino precisam ser diferentes.'; end if;
  if v_oper is not null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  if p->'anexo' is not null and public._texto(p->'anexo','conteudo') is not null then
    if length(p->'anexo'->>'conteudo') > 4500000 then raise exception 'Anexo muito grande (máximo ~3 MB).'; end if;
    insert into public.anexos (nome, tipo, conteudo) values (coalesce(public._texto(p->'anexo','nome'),'anexo'), public._texto(p->'anexo','tipo'), p->'anexo'->>'conteudo')
    returning id into v_anexo;
  end if;
  insert into public.transferencias (origem_id, destino_id, situacao, requisicao_id, observacao, anexo_id, separado_por, operador_id)
  values (v_org, v_dst, 'separada', v_req, public._texto(p,'observacao'), v_anexo, auth.uid(), v_oper)
  returning id into v_id;
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into v_prod from public.produtos where id = (itj->>'produto_id')::bigint;
    if not found then raise exception 'Produto não encontrado.'; end if;
    if not v_prod.controla_estoque then raise exception '% não controla estoque e não pode ser transferido.', v_prod.descricao; end if;
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator(v_prod.id, coalesce(itj->>'unidade', v_prod.unidade_estoque));
    if v_q < 0 then raise exception 'Quantidade não pode ser negativa.'; end if;
    if v_q = 0 then continue; end if;
    insert into public.transferencia_itens (transferencia_id, produto_id, quantidade, qtd2, requisicao_item_id, programacao_id)
    values (v_id, v_prod.id, v_q, (itj->>'qtd2')::numeric, (itj->>'requisicao_item_id')::bigint, (itj->>'programacao_id')::bigint);
    perform public._mov_local(v_prod.id, v_org, -v_q, v_q, -(itj->>'qtd2')::numeric, (itj->>'qtd2')::numeric,
      jsonb_build_object('transferencia_id', v_id, 'etapa', 'separacao', 'requisicao_id', v_req, 'operador_id', v_oper,
                         'programacao_id', (itj->>'programacao_id')::bigint,
                         'observacao', format('Separado para %s', public._nome_local(v_dst))));
    if (itj->>'requisicao_item_id') is not null then
      update public.requisicao_itens set atendido = atendido + v_q where id = (itj->>'requisicao_item_id')::bigint;
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  if v_req is not null then perform public._situacao_requisicao(v_req); end if;
  if coalesce((p->>'enviar')::boolean, false) then perform public.enviar_transferencia(v_id); end if;
  return v_id;
end $$;

create or replace function public.enviar_transferencia(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare t public.transferencias; it record;
begin
  select * into t from public.transferencias where id = p_id for update;
  if not found then raise exception 'Transferência não encontrada.'; end if;
  perform public._exigir_local(t.origem_id);
  if t.situacao <> 'separada' then raise exception 'Só dá para enviar uma transferência separada (esta está %).', t.situacao; end if;
  for it in select * from public.transferencia_itens where transferencia_id = p_id loop
    perform public._mov_local(it.produto_id, t.origem_id, 0, -it.quantidade, 0, -it.qtd2,
      jsonb_build_object('transferencia_id', p_id, 'etapa', 'envio', 'requisicao_id', t.requisicao_id, 'programacao_id', it.programacao_id,
                         'observacao', format('Enviado para %s', public._nome_local(t.destino_id))));
  end loop;
  update public.transferencias set situacao = 'enviada', enviado_por = auth.uid(), enviado_em = now() where id = p_id;
end $$;

create or replace function public.cancelar_transferencia(p_id bigint, p_motivo text)
returns void language plpgsql security definer set search_path = public as $$
-- enviada → volta para separada · separada → volta para o disponível (cancelada)
declare t public.transferencias; it record;
begin
  select * into t from public.transferencias where id = p_id for update;
  if not found then raise exception 'Transferência não encontrada.'; end if;
  perform public._exigir_local(t.origem_id);
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo do cancelamento.'; end if;
  if t.situacao = 'enviada' then
    for it in select * from public.transferencia_itens where transferencia_id = p_id loop
      perform public._mov_local(it.produto_id, t.origem_id, 0, it.quantidade, 0, it.qtd2,
        jsonb_build_object('transferencia_id', p_id, 'etapa', 'cancelamento_envio', 'motivo', btrim(p_motivo), 'programacao_id', it.programacao_id,
                           'observacao', 'Envio cancelado: voltou para separado'));
    end loop;
    update public.transferencias set situacao = 'separada', enviado_por = null, enviado_em = null,
           observacao = left(concat_ws(' | ', observacao, 'Envio cancelado: ' || btrim(p_motivo)), 2000) where id = p_id;
  elsif t.situacao = 'separada' then
    for it in select * from public.transferencia_itens where transferencia_id = p_id loop
      perform public._mov_local(it.produto_id, t.origem_id, it.quantidade, -it.quantidade, it.qtd2, -it.qtd2,
        jsonb_build_object('transferencia_id', p_id, 'etapa', 'cancelamento_separacao', 'motivo', btrim(p_motivo), 'programacao_id', it.programacao_id,
                           'observacao', 'Separação cancelada: voltou para o disponível'));
      if it.requisicao_item_id is not null then
        update public.requisicao_itens set atendido = greatest(atendido - it.quantidade, 0) where id = it.requisicao_item_id;
      end if;
    end loop;
    update public.transferencias set situacao = 'cancelada', cancelado_por = auth.uid(), cancelado_em = now(), cancelado_motivo = btrim(p_motivo)
     where id = p_id;
    if t.requisicao_id is not null then perform public._situacao_requisicao(t.requisicao_id); end if;
  else
    raise exception 'Esta transferência já está % e não pode ser cancelada.', t.situacao;
  end if;
end $$;

-- receber: p {id, itens?:[{item_id, recebido, qtd2?}], observacao?, operador_id?, pin?}
-- sem itens = recebe tudo. Diferença (chegou menos) volta para a origem como "separado" (nova transferência separada)
create or replace function public.receber_transferencia(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare t public.transferencias; it record; v_rec numeric; v_q2 numeric; v_dif numeric; v_nova bigint; v_tem_dif boolean := false;
        v_oper bigint := (p->>'operador_id')::bigint; v_j jsonb;
begin
  select * into t from public.transferencias where id = (p->>'id')::bigint for update;
  if not found then raise exception 'Transferência não encontrada.'; end if;
  perform public._exigir_local(t.destino_id);
  if v_oper is not null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  if t.situacao <> 'enviada' then raise exception 'Esta transferência está % (só dá para receber o que foi enviado).', t.situacao; end if;
  for it in select * from public.transferencia_itens where transferencia_id = t.id loop
    select x into v_j from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) x where (x->>'item_id')::bigint = it.id;
    v_rec := coalesce((v_j->>'recebido')::numeric, it.quantidade);
    v_q2 := coalesce((v_j->>'qtd2')::numeric, it.qtd2);
    if v_rec < 0 then raise exception 'Quantidade recebida não pode ser negativa.'; end if;
    if v_rec > it.quantidade + 0.0001 then raise exception 'Recebido maior que o enviado: confira (para sobras, use ajuste no destino).'; end if;
    update public.transferencia_itens set recebido = v_rec, qtd2_recebido = v_q2 where id = it.id;
    if v_rec > 0 then
      perform public._mov_local(it.produto_id, t.destino_id, v_rec, 0, v_q2, 0,
        jsonb_build_object('transferencia_id', t.id, 'etapa', 'recebimento', 'requisicao_id', t.requisicao_id, 'operador_id', v_oper,
                           'programacao_id', it.programacao_id,
                           'observacao', format('Recebido de %s', public._nome_local(t.origem_id))));
    end if;
    v_dif := round(it.quantidade - v_rec, 4);
    if v_dif > 0 then
      if not v_tem_dif then
        insert into public.transferencias (origem_id, destino_id, situacao, requisicao_id, anterior_id, observacao, separado_por)
        values (t.origem_id, t.destino_id, 'separada', t.requisicao_id, t.id,
                format('Diferença do recebimento da transferência nº %s: voltou para separado na origem (enviar de novo ou cancelar).', t.id), auth.uid())
        returning id into v_nova;
        v_tem_dif := true;
      end if;
      insert into public.transferencia_itens (transferencia_id, produto_id, quantidade, qtd2, requisicao_item_id, programacao_id)
      values (v_nova, it.produto_id, v_dif, case when it.qtd2 is not null then greatest(it.qtd2 - coalesce(v_q2,0), 0) end,
              it.requisicao_item_id, it.programacao_id);
      perform public._mov_local(it.produto_id, t.origem_id, 0, v_dif, 0, case when it.qtd2 is not null then greatest(it.qtd2 - coalesce(v_q2,0), 0) end,
        jsonb_build_object('transferencia_id', v_nova, 'etapa', 'diferenca_volta', 'programacao_id', it.programacao_id,
                           'observacao', format('Diferença do recebimento nº %s voltou para separado', t.id)));
    end if;
  end loop;
  if v_tem_dif and public._texto(p,'observacao') is null then
    raise exception 'Chegou menos do que foi enviado: escreva uma observação (o que aconteceu).';
  end if;
  update public.transferencias set situacao = 'recebida', recebido_por = auth.uid(), recebido_em = now(),
         recebido_obs = public._texto(p,'observacao'), operador_id = coalesce(v_oper, operador_id)
   where id = t.id;
  return v_nova;
end $$;

-- ---------------------------------------------------------------------
-- 18. REQUISIÇÕES (embalagens agora; outras áreas no futuro)
-- ---------------------------------------------------------------------
create or replace function public._situacao_requisicao(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_tot int; v_ok int; v_alg int; v_sit text;
begin
  select situacao into v_sit from public.requisicoes where id = p_id;
  if v_sit in ('encerrada','cancelada') then return; end if;
  select count(*), count(*) filter (where atendido >= quantidade - 0.0005), count(*) filter (where atendido > 0)
    into v_tot, v_ok, v_alg from public.requisicao_itens where requisicao_id = p_id;
  update public.requisicoes set situacao = case when v_tot > 0 and v_ok = v_tot then 'atendida'
                                                 when v_alg > 0 then 'parcial' else 'pendente' end
   where id = p_id;
end $$;

create or replace function public.criar_requisicao(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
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
    v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator(v_prod.id, coalesce(itj->>'unidade', v_prod.unidade_estoque));
    if v_q <= 0 then continue; end if;
    insert into public.requisicao_itens (requisicao_id, produto_id, quantidade, qtd2)
    values (v_id, v_prod.id, v_q, (itj->>'qtd2')::numeric);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Adicione pelo menos um item com quantidade.'; end if;
  return v_id;
end $$;

create or replace function public.cancelar_requisicao(p_id bigint, p_motivo text)
returns void language plpgsql security definer set search_path = public as $$
declare r public.requisicoes;
begin
  select * into r from public.requisicoes where id = p_id for update;
  if not found then raise exception 'Requisição não encontrada.'; end if;
  if not (public.pode('requisicao') or public._opera_local(r.origem_id)) then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo.'; end if;
  if r.situacao in ('atendida','encerrada','cancelada') then raise exception 'Esta requisição já está %.', r.situacao; end if;
  if exists (select 1 from public.requisicao_itens where requisicao_id = p_id and atendido > 0) then
    -- já teve atendimento: encerra o que falta
    update public.requisicoes set situacao = 'encerrada', encerrada_em = now(), encerrada_por = auth.uid(), encerrada_motivo = btrim(p_motivo) where id = p_id;
  else
    update public.requisicoes set situacao = 'cancelada', encerrada_em = now(), encerrada_por = auth.uid(), encerrada_motivo = btrim(p_motivo) where id = p_id;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 19. CONSUMO NO SETOR (baixa manual: ex.: bobinas no PCP)
--   p {local_id, itens:[{produto_id, quantidade?, unidade?, qtd2?}], observacao?}
--   qtd2 sem quantidade = consumo por bobina: converte pela média das bobinas do local
-- ---------------------------------------------------------------------
create or replace function public.registrar_consumo(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare itj jsonb; v_q numeric; v_q2 numeric; v_n int := 0; v_local bigint := (p->>'local_id')::bigint; e public.estoque_local;
        v_prod public.produtos; v_oper bigint := (p->>'operador_id')::bigint;
begin
  perform public._exigir('consumo');
  if v_local is null then raise exception 'Escolha o local.'; end if;
  perform public._exigir_local(v_local);
  if v_oper is not null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into v_prod from public.produtos where id = (itj->>'produto_id')::bigint;
    if not found then raise exception 'Produto não encontrado.'; end if;
    select * into e from public.estoque_local where produto_id = v_prod.id and local_id = v_local;
    v_q2 := (itj->>'qtd2')::numeric;
    if (itj->>'quantidade') is not null then
      v_q := (itj->>'quantidade')::numeric * public._fator(v_prod.id, coalesce(itj->>'unidade', v_prod.unidade_estoque));
    elsif v_q2 is not null and v_q2 > 0 then
      if coalesce(e.qtd2_disponivel, 0) <= 0 then raise exception 'Não há % de % neste local para converter.', coalesce(v_prod.unidade2,'volumes'), v_prod.descricao; end if;
      v_q := case when v_q2 >= e.qtd2_disponivel - 0.0001 then e.disponivel       -- última(s): leva todo o resto
                  else round(e.disponivel / e.qtd2_disponivel * v_q2, 4) end;
    else
      continue;
    end if;
    if v_q <= 0 then continue; end if;
    perform public._movimentar(v_prod.id, 'consumo', -v_q, null,
      jsonb_build_object('local_id', v_local, 'qtd2', case when v_q2 is not null then -v_q2 end, 'operador_id', v_oper,
                         'qtd_informada', coalesce((itj->>'quantidade')::numeric, v_q2),
                         'unidade_informada', case when (itj->>'quantidade') is not null then coalesce(itj->>'unidade', v_prod.unidade_estoque) else v_prod.unidade2 end,
                         'observacao', coalesce(public._texto(itj,'observacao'), public._texto(p,'observacao'))));
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  return v_n;
end $$;

-- ---------------------------------------------------------------------
-- 20. PESAGEM: baixa só os itens da pesagem e gera a MISTURA
--   p {ficha_id?, programacao_id?, multiplicador, alterada?, itens?, observacao?, enviar?: bool (manda para Produção Maceiras)}
-- ---------------------------------------------------------------------
create or replace function public.registrar_producao(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_prod bigint; v_mult numeric := (p->>'multiplicador')::numeric;
        v_alt boolean := coalesce((p->>'alterada')::boolean, false); it record; itj jsonb; v_q numeric;
        v_itens jsonb := p->'itens'; v_ficha bigint := (p->>'ficha_id')::bigint;
        v_progid bigint := (p->>'programacao_id')::bigint; v_prog public.programacoes;
        v_pes bigint := public._local_tipo('pesagem'); v_mac bigint := public._local_tipo('maceiras');
        v_mis bigint; v_custo numeric := 0; v_pr public.produtos; v_mov bigint;
begin
  perform public._exigir('saida_receita');
  if coalesce(v_mult, 0) <= 0 then raise exception 'Informe quantas receitas foram pesadas.'; end if;
  if v_progid is not null then
    select * into v_prog from public.programacoes where id = v_progid for update;
    if not found or v_prog.situacao <> 'ativa' then raise exception 'Programação não encontrada ou cancelada.'; end if;
    if v_prog.finalizada_em is not null then raise exception 'Esta programação já foi finalizada pela engenharia; lance como pesagem fora da programação.'; end if;
    if v_ficha is null then v_ficha := v_prog.ficha_id; end if;
    if v_ficha <> v_prog.ficha_id then raise exception 'A receita não confere com a programação.'; end if;
    if not v_alt and v_prog.itens_alterados is not null then v_alt := true; v_itens := v_prog.itens_alterados; end if;
  end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Ficha técnica não encontrada ou inativa.';
  end if;
  insert into public.producoes (ficha_id, multiplicador, alterada, observacao, programacao_id, usuario_id, local_id)
  values (v_ficha, v_mult, v_alt, public._texto(p,'observacao'), v_progid, auth.uid(), v_pes)
  returning id into v_prod;

  -- só os itens da PESAGEM (pós); farinha e fermento ficam para a maceira; embalagem não baixa aqui
  if not v_alt then
    for it in select fi.produto_id, fi.quantidade from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
               where fi.ficha_id = v_ficha and pr.categoria = 'materia_prima' and coalesce(pr.usado_na,'pesagem') = 'pesagem'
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
      if coalesce(v_pr.usado_na,'pesagem') <> 'pesagem' or not v_pr.baixa_producao or not v_pr.controla_estoque then continue; end if;
      v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator(v_pr.id, itj->>'unidade') * v_mult;
      if v_q > 0 then
        v_mov := public._movimentar(v_pr.id, 'saida_receita', -v_q, null,
          jsonb_build_object('producao_id', v_prod, 'local_id', v_pes, 'programacao_id', v_progid));
        v_custo := v_custo + coalesce((select -valor from public.movimentos where id = v_mov), 0);
      end if;
    end loop;
  end if;

  -- entra a mistura (1 por receita) na Pesagem, com o custo dos pós
  v_mis := public._mistura_da_ficha(v_ficha);
  perform public._movimentar(v_mis, 'entrada_producao', v_mult, v_custo / v_mult,
    jsonb_build_object('producao_id', v_prod, 'local_id', v_pes, 'programacao_id', v_progid,
                       'observacao', 'Mistura pesada'));

  if coalesce((p->>'enviar')::boolean, false) and v_mac is not null then
    perform public.criar_transferencia(jsonb_build_object('origem_id', v_pes, 'destino_id', v_mac, 'enviar', true,
      'observacao', 'Misturas da pesagem',
      'itens', jsonb_build_array(jsonb_build_object('produto_id', v_mis, 'quantidade', v_mult, 'programacao_id', v_progid))));
  end if;
  return v_prod;
end $$;

-- ---------------------------------------------------------------------
-- 21. PROGRAMAÇÃO: maceira, padeiro sugerido, prioridade, dividir, reordenar
-- ---------------------------------------------------------------------
create or replace function public.salvar_programacao(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint := (p->>'id')::bigint; v_old public.programacoes; v_feito numeric := 0;
        v_qtd numeric := (p->>'quantidade')::numeric; v_data date := (p->>'data')::date;
        v_ficha bigint := (p->>'ficha_id')::bigint; v_itens jsonb := null; itj jsonb;
        v_mac bigint := (p->>'maceira_id')::bigint; v_op bigint := (p->>'operador_id')::bigint; v_pri int := (p->>'prioridade')::int;
begin
  perform public._exigir('programacao');
  if v_data is null then raise exception 'Informe o dia da produção.'; end if;
  if coalesce(v_qtd, 0) <= 0 then raise exception 'Informe quantas receitas programar.'; end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Receita não encontrada ou inativa.';
  end if;
  if v_mac is null and v_id is null then   -- sugestão: primeira maceira da linha da receita
    select m.id into v_mac from public.maceiras m join public.fichas_tecnicas f on f.id = v_ficha
     where m.ativa and f.linha_id = any(m.linhas) order by m.ordem, m.id limit 1;
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) > 0 then
    v_itens := '[]'::jsonb;
    for itj in select * from jsonb_array_elements(p->'itens') loop
      if coalesce((itj->>'quantidade')::numeric, 0) <= 0 then continue; end if;
      if not exists (select 1 from public.produtos where id = (itj->>'produto_id')::bigint and categoria = 'materia_prima') then
        raise exception 'A receita só aceita matéria-prima.';
      end if;
      perform public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
      v_itens := v_itens || jsonb_build_array(jsonb_build_object('produto_id', (itj->>'produto_id')::bigint,
        'quantidade', (itj->>'quantidade')::numeric, 'unidade', itj->>'unidade'));
    end loop;
    if jsonb_array_length(v_itens) = 0 then raise exception 'A receita alterada precisa de pelo menos 1 ingrediente.'; end if;
  end if;

  if v_id is null then
    if v_pri is null then
      select coalesce(max(prioridade), 0) + 1 into v_pri from public.programacoes
       where data = v_data and situacao = 'ativa' and maceira_id is not distinct from v_mac;
    end if;
    insert into public.programacoes (data, ficha_id, quantidade, itens_alterados, observacao, criado_por, atualizado_em, atualizado_por,
                                     maceira_id, operador_id, prioridade)
    values (v_data, v_ficha, v_qtd, v_itens, public._texto(p,'observacao'), auth.uid(), now(), auth.uid(), v_mac, v_op, v_pri)
    returning id into v_id;
    return v_id;
  end if;

  select * into v_old from public.programacoes where id = v_id for update;
  if not found then raise exception 'Programação não encontrada.'; end if;
  if v_old.situacao <> 'ativa' then raise exception 'Esta programação foi cancelada.'; end if;
  if v_old.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
  select coalesce(sum(multiplicador), 0) into v_feito from public.producoes where programacao_id = v_id;
  if v_feito > 0 and (v_data <> v_old.data or v_ficha <> v_old.ficha_id) then
    raise exception 'Já houve pesagem nesta programação: o dia e a receita não podem mudar. Programe o restante em outro dia.';
  end if;
  if v_qtd < v_feito then
    raise exception 'Já foram pesadas % receitas desta programação; a quantidade não pode ficar menor.', public._fmt(v_feito);
  end if;
  update public.programacoes set data = v_data, ficha_id = v_ficha, quantidade = v_qtd, itens_alterados = v_itens,
    observacao = public._texto(p,'observacao'), maceira_id = case when p ? 'maceira_id' then v_mac else maceira_id end,
    operador_id = case when p ? 'operador_id' then v_op else operador_id end, prioridade = coalesce(v_pri, prioridade),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = v_id;
  return v_id;
end $$;

-- quadro do PCP: p [{id, maceira_id, prioridade, operador_id?}]
create or replace function public.reordenar_programacao(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare itj jsonb; v_n int := 0;
begin
  perform public._exigir('programacao');
  for itj in select * from jsonb_array_elements(coalesce(p,'[]'::jsonb)) loop
    update public.programacoes set maceira_id = (itj->>'maceira_id')::bigint, prioridade = coalesce((itj->>'prioridade')::int, prioridade),
           operador_id = case when itj ? 'operador_id' then (itj->>'operador_id')::bigint else operador_id end,
           atualizado_em = now(), atualizado_por = auth.uid()
     where id = (itj->>'id')::bigint and situacao = 'ativa' and finalizada_em is null;
    v_n := v_n + found::int;
  end loop;
  return v_n;
end $$;

-- divide: tira p_qtd receitas da programação e cria outra na maceira escolhida
create or replace function public.dividir_programacao(p_id bigint, p_qtd numeric, p_maceira bigint)
returns bigint language plpgsql security definer set search_path = public as $$
declare v public.programacoes; v_feito numeric; v_novo bigint;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' or v.finalizada_em is not null then raise exception 'Programação não disponível para dividir.'; end if;
  select coalesce(sum(multiplicador), 0) into v_feito from public.producoes where programacao_id = p_id;
  if coalesce(p_qtd, 0) <= 0 or p_qtd > v.quantidade - v_feito + 0.0001 then
    raise exception 'Dá para dividir no máximo % receitas (as ainda não pesadas).', public._fmt(v.quantidade - v_feito);
  end if;
  if p_qtd >= v.quantidade - 0.0001 then raise exception 'Para mudar tudo de maceira, arraste o cartão em vez de dividir.'; end if;
  update public.programacoes set quantidade = quantidade - p_qtd, atualizado_em = now(), atualizado_por = auth.uid() where id = p_id;
  insert into public.programacoes (data, ficha_id, quantidade, itens_alterados, observacao, criado_por, atualizado_em, atualizado_por,
                                   maceira_id, operador_id, prioridade, origem_id)
  values (v.data, v.ficha_id, p_qtd, v.itens_alterados, v.observacao, auth.uid(), now(), auth.uid(), p_maceira, null,
          (select coalesce(max(prioridade),0)+1 from public.programacoes where data = v.data and maceira_id is not distinct from p_maceira and situacao = 'ativa'),
          p_id)
  returning id into v_novo;
  return v_novo;
end $$;

-- finalizar a programação: agora confere as BATELADAS finalizadas (e não só a pesagem)
create or replace function public.finalizar_programacao(p_id bigint, p_obs text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.programacoes; v_feito numeric; v_abertas int;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' then raise exception 'Programação não encontrada ou cancelada.'; end if;
  if v.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
  select count(*) into v_abertas from public.bateladas where programacao_id = p_id and situacao = 'em_producao';
  if v_abertas > 0 then raise exception 'Há % batelada(s) em produção: finalize-as antes de fechar a programação.', v_abertas; end if;
  select greatest(coalesce((select sum(multiplicador) from public.producoes where programacao_id = p_id), 0),
                  coalesce((select count(*) from public.bateladas where programacao_id = p_id and situacao = 'finalizada'), 0))
    into v_feito;
  if v_feito < v.quantidade - 0.0005 and nullif(btrim(coalesce(p_obs,'')), '') is null then
    raise exception 'Foram feitas % de % receitas: explique a diferença na observação.', public._fmt(v_feito), public._fmt(v.quantidade);
  end if;
  update public.programacoes set finalizada_em = now(), finalizada_por = auth.uid(),
    finalizada_obs = nullif(btrim(coalesce(p_obs,'')), ''), atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 22. BATELADAS (maceira)
--   iniciar_batelada(p): {programacao_id?, ficha_id?, maceira_id, operador_id, pin, itens:[{produto_id, quantidade}], observacao?, receber?: bool}
--   Só inicia se houver MISTURA da receita recebida em Produção Maceiras.
--   Baixa: 1 mistura (Produção Maceiras) + farinha/fermento usados (Depósito Produção ou local do produto)
-- ---------------------------------------------------------------------
create or replace function public.iniciar_batelada(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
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
    v_ficha := v_prog.ficha_id;
  end if;
  select * into f from public.fichas_tecnicas where id = v_ficha;
  if not found then raise exception 'Receita não encontrada.'; end if;
  if (p->>'maceira_id') is null or not exists (select 1 from public.maceiras where id = (p->>'maceira_id')::bigint) then
    raise exception 'Escolha a maceira.'; end if;
  v_mis := public._mistura_da_ficha(v_ficha);

  -- "Receber e iniciar": recebe as misturas desta receita que estão a caminho
  if coalesce((p->>'receber')::boolean, false) then
    for t in select distinct tr.id from public.transferencias tr join public.transferencia_itens ti on ti.transferencia_id = tr.id
              where tr.situacao = 'enviada' and tr.destino_id = v_mac and ti.produto_id = v_mis loop
      perform public.receber_transferencia(jsonb_build_object('id', t.id, 'operador_id', v_oper, 'pin', p->>'pin'));
    end loop;
  end if;

  select coalesce(disponivel, 0) into e from public.estoque_local where produto_id = v_mis and local_id = v_mac;
  if coalesce(e, 0) < 0.9999 then
    raise exception 'Ainda não há mistura de % recebida na Produção Maceiras. Receba da pesagem antes de iniciar.', f.nome;
  end if;

  insert into public.bateladas (programacao_id, ficha_id, maceira_id, operador_id, rendimento_padrao, observacao)
  values ((p->>'programacao_id')::bigint, v_ficha, (p->>'maceira_id')::bigint, v_oper, f.rendimento_qtd, public._texto(p,'observacao'))
  returning id into v_b;

  -- 1 mistura sai da Produção Maceiras
  v_mov := public._movimentar(v_mis, 'saida_receita', -1, null,
    jsonb_build_object('batelada_id', v_b, 'local_id', v_mac, 'programacao_id', (p->>'programacao_id')::bigint, 'operador_id', v_oper));
  v_cm := coalesce((select -valor from public.movimentos where id = v_mov), 0);

  -- itens da maceira: os informados (farinha confirmada/trocada, fermento ajustado)
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into v_pr from public.produtos where id = (itj->>'produto_id')::bigint;
    if not found then raise exception 'Produto não encontrado.'; end if;
    if v_pr.categoria <> 'materia_prima' then raise exception 'Na maceira só entra matéria-prima.'; end if;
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
end $$;

-- finalizar (engenheiro): p {itens:[{id, quantidade?}]} — sem quantidade = rendimento padrão da ficha
-- custo: mistura + maceira + EMBALAGEM CALCULADA (qtd produzida × embalagens por unidade × custo de 1 embalagem)
-- embalagem marcada "baixa por produção" passa a BAIXAR (do PCP) — hoje fica só no custo
create or replace function public.finalizar_bateladas(p jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare itj jsonb; b public.bateladas; v_q numeric; v_n int := 0; r record; v_un numeric; v_emb numeric; v_cemb numeric;
        v_det jsonb; v_c public.batelada_custos; v_padrao numeric; v_mov bigint;
begin
  perform public._exigir('finalizar_batelada');
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into b from public.bateladas where id = (itj->>'id')::bigint for update;
    if not found then raise exception 'Batelada % não encontrada.', itj->>'id'; end if;
    if b.situacao <> 'em_producao' then continue; end if;
    v_q := coalesce((itj->>'quantidade')::numeric, b.rendimento_padrao);
    if v_q is null then raise exception 'A receita da batelada nº % não tem rendimento padrão: digite a quantidade produzida.', b.id; end if;
    if v_q < 0 then raise exception 'Quantidade produzida não pode ser negativa.'; end if;
    v_cemb := 0; v_det := '[]'::jsonb;
    for r in select fi.produto_id, fi.quantidade, pr.* from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = b.ficha_id and pr.categoria = 'embalagem' loop
      v_un := v_q * r.quantidade;                                         -- nº de embalagens
      v_emb := case when lower(r.unidade_estoque) = 'kg' then v_un * coalesce(r.peso_embalagem_g, 0) / 1000
                    when lower(r.unidade_estoque) = 'g' then v_un * coalesce(r.peso_embalagem_g, 0)
                    else v_un end;                                         -- na unidade de estoque
      v_cemb := v_cemb + v_emb * r.custo_medio;
      v_det := v_det || jsonb_build_array(jsonb_build_object('produto_id', r.produto_id, 'embalagens', v_un, 'qtd_estoque', v_emb,
                                                             'custo', round(v_emb * r.custo_medio, 4), 'baixou', r.baixa_producao and r.controla_estoque));
      if r.baixa_producao and r.controla_estoque and v_emb > 0 then
        v_mov := public._movimentar(r.produto_id, 'saida_receita', -v_emb, null,
          jsonb_build_object('batelada_id', b.id, 'local_id', coalesce(public._local_tipo('pcp'), r.local_padrao_id), 'programacao_id', b.programacao_id,
                             'observacao', format('Embalagem da batelada nº %s (%s un)', b.id, public._fmt(v_un))));
      end if;
    end loop;
    -- custo padrão da ficha (comparação): ficha × custo médio de hoje
    select coalesce(sum(case when pr.categoria = 'embalagem' then v_q * fi.quantidade *
                              case when lower(pr.unidade_estoque) = 'kg' then coalesce(pr.peso_embalagem_g,0)/1000
                                   when lower(pr.unidade_estoque) = 'g' then coalesce(pr.peso_embalagem_g,0) else 1 end
                             else fi.quantidade end * pr.custo_medio), 0)
      into v_padrao from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id where fi.ficha_id = b.ficha_id;
    select * into v_c from public.batelada_custos where batelada_id = b.id;
    update public.batelada_custos set custo_embalagem = round(v_cemb, 4),
           custo_total = round(coalesce(v_c.custo_mistura,0) + coalesce(v_c.custo_maceira,0) + v_cemb, 4),
           custo_unitario = case when v_q > 0 then round((coalesce(v_c.custo_mistura,0) + coalesce(v_c.custo_maceira,0) + v_cemb) / v_q, 6) end,
           custo_padrao = round(v_padrao, 4),
           detalhe = coalesce(detalhe, '{}'::jsonb) || jsonb_build_object('embalagem', v_det)
     where batelada_id = b.id;
    update public.bateladas set situacao = 'finalizada', quantidade_produzida = v_q, finalizada_em = now(), finalizada_por = auth.uid()
     where id = b.id;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma batelada em produção foi selecionada.'; end if;
  return v_n;
end $$;

-- cancelar uma batelada iniciada por engano: devolve mistura e insumos (correção)
create or replace function public.cancelar_batelada(p_id bigint, p_motivo text)
returns void language plpgsql security definer set search_path = public as $$
declare b public.bateladas; m record;
begin
  perform public._exigir('finalizar_batelada');
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo.'; end if;
  select * into b from public.bateladas where id = p_id for update;
  if not found or b.situacao <> 'em_producao' then raise exception 'Só dá para cancelar batelada em produção.'; end if;
  for m in select * from public.movimentos where batelada_id = p_id and tipo = 'saida_receita' loop
    perform public._movimentar(m.produto_id, 'correcao', -m.quantidade, m.custo_unitario,
      jsonb_build_object('corrige_id', m.id, 'local_id', m.local_id, 'batelada_id', p_id, 'motivo', btrim(p_motivo),
                         'observacao', format('Batelada nº %s cancelada: devolvido', p_id)));
  end loop;
  update public.bateladas set situacao = 'cancelada', cancelada_motivo = btrim(p_motivo), finalizada_em = now(), finalizada_por = auth.uid()
   where id = p_id;
  delete from public.batelada_custos where batelada_id = p_id;
end $$;

-- perda de mistura (não volta a ser matéria-prima)
create or replace function public.registrar_perda(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_local bigint := (p->>'local_id')::bigint; v_oper bigint := (p->>'operador_id')::bigint; v_q numeric := (p->>'quantidade')::numeric;
begin
  if not (public.pode('batelada') or public.pode('saida_receita') or public.pode('programacao')) then
    raise exception 'Sem permissão.' using errcode = '42501'; end if;
  perform public._exigir_local(v_local);
  if v_oper is not null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  if public._texto(p,'motivo') is null then raise exception 'Informe o motivo da perda.'; end if;
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe a quantidade perdida.'; end if;
  return public._movimentar((p->>'produto_id')::bigint, 'perda', -v_q, null,
    jsonb_build_object('local_id', v_local, 'motivo', public._texto(p,'motivo'), 'observacao', public._texto(p,'observacao'),
                       'programacao_id', (p->>'programacao_id')::bigint, 'operador_id', v_oper));
end $$;

-- ---------------------------------------------------------------------
-- 23. FLUXO DA PRODUÇÃO (painel): uma linha por programação, com o funil
-- ---------------------------------------------------------------------
create or replace function public.fluxo_producao(p_de date, p_ate date)
returns table (programacao_id bigint, data date, ficha_id bigint, maceira_id bigint, operador_id bigint, prioridade integer,
               programado numeric, pesado numeric, enviado numeric, recebido numeric, devolvido numeric, perdido numeric,
               iniciado numeric, finalizado numeric, produzido numeric, finalizada boolean,
               a_pesar numeric, na_pesagem numeric, a_caminho numeric, pronto numeric, em_producao numeric,
               primeiro_recebimento timestamptz, ultimo_inicio timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare v_mac bigint := public._local_tipo('maceiras'); v_pes bigint := public._local_tipo('pesagem');
begin
  if not (public.acesso_amplo() or public.pode('previsao_producao')) then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  return query
  with pg as (select * from public.programacoes g where g.situacao = 'ativa' and g.data between p_de and p_ate),
  pes as (select pr.programacao_id, sum(pr.multiplicador) q from public.producoes pr where pr.programacao_id in (select id from pg) group by 1),
  ti as (select ti.programacao_id,
                sum(ti.quantidade) filter (where t.origem_id = v_pes and t.destino_id = v_mac and t.situacao in ('enviada','recebida')) env,
                sum(coalesce(ti.recebido,0)) filter (where t.origem_id = v_pes and t.destino_id = v_mac and t.situacao = 'recebida') rec,
                sum(ti.quantidade) filter (where t.origem_id = v_mac and t.situacao in ('enviada','recebida')) dev,
                min(t.recebido_em) filter (where t.destino_id = v_mac and t.situacao = 'recebida') prim
           from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
          where ti.programacao_id in (select id from pg) group by 1),
  per as (select m.programacao_id, sum(-m.quantidade) q from public.movimentos m
           where m.tipo = 'perda' and m.local_id = v_mac and m.programacao_id in (select id from pg) group by 1),
  bt as (select b.programacao_id, count(*) filter (where b.situacao <> 'cancelada') ini,
                count(*) filter (where b.situacao = 'finalizada') fin,
                sum(b.quantidade_produzida) filter (where b.situacao = 'finalizada') prod,
                max(b.iniciada_em) filter (where b.situacao <> 'cancelada') ult
           from public.bateladas b where b.programacao_id in (select id from pg) group by 1)
  select g.id, g.data, g.ficha_id, g.maceira_id, g.operador_id, g.prioridade,
         g.quantidade, coalesce(pes.q,0), coalesce(ti.env,0), coalesce(ti.rec,0), coalesce(ti.dev,0), coalesce(per.q,0),
         coalesce(bt.ini,0)::numeric, coalesce(bt.fin,0)::numeric, coalesce(bt.prod,0), g.finalizada_em is not null,
         greatest(g.quantidade - coalesce(pes.q,0), 0),
         greatest(coalesce(pes.q,0) - coalesce(ti.env,0), 0),
         greatest(coalesce(ti.env,0) - coalesce(ti.rec,0) - 0, 0),
         greatest(coalesce(ti.rec,0) - coalesce(ti.dev,0) - coalesce(per.q,0) - coalesce(bt.ini,0), 0),
         greatest(coalesce(bt.ini,0) - coalesce(bt.fin,0), 0)::numeric,
         ti.prim, bt.ult
    from pg g left join pes on pes.programacao_id = g.id left join ti on ti.programacao_id = g.id
    left join per on per.programacao_id = g.id left join bt on bt.programacao_id = g.id
   order by g.data, g.maceira_id nulls last, g.prioridade, g.id;
end $$;

-- previsão (faturamento): programado × produzido (pães das bateladas finalizadas)
drop function if exists public.previsao_producao(date, date);
create or replace function public.previsao_producao(p_de date, p_ate date)
returns table (data date, ficha_id bigint, codigo text, nome text, produto_final text,
               receitas numeric, receitas_pesadas numeric, rendimento_qtd numeric, rendimento_unidade text,
               previsto numeric, finalizada boolean, produzido numeric, bateladas_finalizadas numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public._exigir('previsao_producao');
  if p_de is null or p_ate is null or p_ate < p_de then raise exception 'Período inválido.'; end if;
  if p_ate - p_de > 400 then raise exception 'Período máximo: 400 dias.'; end if;
  return query
  select pg.data, f.id, f.codigo, f.nome, f.produto_final,
         sum(pg.quantidade)::numeric,
         coalesce(sum((select sum(pr.multiplicador) from public.producoes pr where pr.programacao_id = pg.id)), 0)::numeric,
         f.rendimento_qtd, f.rendimento_unidade,
         case when f.rendimento_qtd is null then null else round(sum(pg.quantidade) * f.rendimento_qtd, 3) end,
         bool_and(pg.finalizada_em is not null),
         coalesce(sum((select sum(b.quantidade_produzida) from public.bateladas b where b.programacao_id = pg.id and b.situacao = 'finalizada')), 0)::numeric,
         coalesce(sum((select count(*) from public.bateladas b where b.programacao_id = pg.id and b.situacao = 'finalizada')), 0)::numeric
    from public.programacoes pg join public.fichas_tecnicas f on f.id = pg.ficha_id
   where pg.situacao = 'ativa' and pg.data between p_de and p_ate
   group by pg.data, f.id
   order by pg.data, f.nome;
end $$;

-- custos das bateladas (controladoria e diretoria)
create or replace function public.custos_bateladas(p_de date, p_ate date)
returns table (batelada_id bigint, data date, ficha_id bigint, programacao_id bigint, maceira_id bigint, operador_id bigint,
               quantidade_produzida numeric, custo_mistura numeric, custo_maceira numeric, custo_embalagem numeric,
               custo_total numeric, custo_unitario numeric, custo_padrao numeric, detalhe jsonb, itens jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public._exigir('custos');
  return query
  select b.id, (b.iniciada_em at time zone 'America/Sao_Paulo')::date, b.ficha_id, b.programacao_id, b.maceira_id, b.operador_id,
         b.quantidade_produzida, c.custo_mistura, c.custo_maceira, c.custo_embalagem, c.custo_total, c.custo_unitario, c.custo_padrao,
         c.detalhe, b.itens
    from public.bateladas b join public.batelada_custos c on c.batelada_id = b.id
   where b.situacao = 'finalizada' and (b.iniciada_em at time zone 'America/Sao_Paulo')::date between p_de and p_ate
   order by b.iniciada_em;
end $$;

-- consumo agora inclui "consumo" (baixa manual) nas estatísticas de estoque
create or replace function public.estatisticas_estoque(p_janela integer default 90)
returns table (produto_id bigint, dias_historico integer, consumo_total numeric,
               media_dia numeric, desvio_dia numeric, a_receber numeric,
               lt_medio numeric, lt_desvio numeric, lt_qtd integer, ultima_saida timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare v_ini date; v_fim date := public._hoje() - 1; v_dias int;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if not public.acesso_amplo() then return; end if;
  select coalesce(min((data_hora at time zone 'America/Sao_Paulo')::date), public._hoje())
    into v_ini from public.movimentos;
  v_ini := greatest(v_ini, public._hoje() - p_janela);
  v_dias := greatest(v_fim - v_ini + 1, 0);

  return query
  with consumo as (
    select m.produto_id,
           (coalesce(o.data_hora, m.data_hora) at time zone 'America/Sao_Paulo')::date as dia,
           -m.quantidade as q
      from public.movimentos m
      left join public.movimentos o on o.id = m.corrige_id
     where (m.tipo in ('saida_receita','saida_avulsa','saida_almox','consumo')
            or (m.tipo = 'correcao' and o.tipo in ('saida_receita','saida_avulsa','saida_almox','consumo')))
  ),
  dias as (select generate_series(v_ini, v_fim, interval '1 day')::date as dia where v_dias > 0),
  serie as (
    select p.id as produto_id, d.dia, coalesce(sum(c.q), 0) as q
      from public.produtos p cross join dias d
      left join consumo c on c.produto_id = p.id and c.dia = d.dia
     group by p.id, d.dia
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
  select p.id, v_dias, coalesce(e.total, 0), coalesce(e.media, 0), coalesce(e.desvio, 0),
         coalesce(r.q, 0), l.media, l.desvio, coalesce(l.n, 0)::int, u.d
    from public.produtos p
    left join est e on e.produto_id = p.id
    left join receber r on r.produto_id = p.id
    left join ltp l on l.produto_id = p.id
    left join ult u on u.produto_id = p.id;
end $$;

-- anexo de uma transferência (abre a nota fiscal anexada)
create or replace function public.ler_anexo(p_id bigint)
returns table (nome text, tipo text, conteudo text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.acesso_amplo() then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  return query select a.nome, a.tipo, a.conteudo from public.anexos a where a.id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- 24. SEGURANÇA DAS TABELAS NOVAS (leitura para a operação; gravação só pelas funções)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  foreach t in array array['unidades','locais','estoque_local','linhas_producao','operadores','maceiras',
    'requisicoes','requisicao_itens','transferencias','transferencia_itens','bateladas','batelada_custos','anexos']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('drop policy if exists leitura on public.%I', t);
    if t = 'batelada_custos' then
      execute format('grant select on public.%I to authenticated', t);
      execute format('create policy leitura on public.%I for select to authenticated using (public.pode(''custos''))', t);
    elsif t = 'anexos' then
      null;   -- só pela função ler_anexo
    elsif t = 'operadores' then
      -- a senha (sal e hash) nunca é lida pela tela
      execute format('grant select (id, nome, ativo, criado_em) on public.%I to authenticated', t);
      execute format('create policy leitura on public.%I for select to authenticated using (public.acesso_amplo())', t);
    elsif t in ('unidades','locais') then
      execute format('grant select on public.%I to authenticated', t);
      execute format('create policy leitura on public.%I for select to authenticated using (public.usuario_ativo())', t);
    else
      execute format('grant select on public.%I to authenticated', t);
      execute format('create policy leitura on public.%I for select to authenticated using (public.acesso_amplo())', t);
    end if;
  end loop;
end $$;

-- auditoria dos cadastros novos
drop trigger if exists aud on public.unidades;
create trigger aud after insert or update or delete on public.unidades for each row execute function public.auditar();
drop trigger if exists aud on public.locais;
create trigger aud after insert or update or delete on public.locais for each row execute function public.auditar();
drop trigger if exists aud on public.linhas_producao;
create trigger aud after insert or update or delete on public.linhas_producao for each row execute function public.auditar();
drop trigger if exists aud on public.maceiras;
create trigger aud after insert or update or delete on public.maceiras for each row execute function public.auditar();
drop trigger if exists aud on public.operadores;
create trigger aud after insert or update or delete on public.operadores for each row execute function public.auditar('pin_sal','pin_hash');
drop trigger if exists aud on public.requisicoes;
create trigger aud after insert or update or delete on public.requisicoes for each row execute function public.auditar();
drop trigger if exists aud on public.transferencias;
create trigger aud after insert or update or delete on public.transferencias for each row execute function public.auditar();
drop trigger if exists aud on public.bateladas;
create trigger aud after insert or update or delete on public.bateladas for each row execute function public.auditar();

-- nada de apagar movimentação/registro de produção
drop trigger if exists protege on public.transferencia_itens;
create trigger protege before delete on public.transferencia_itens for each row execute function public.bloquear_alteracao();
drop trigger if exists protege on public.bateladas;
create trigger protege before delete on public.bateladas for each row execute function public.bloquear_alteracao();

-- ---------------------------------------------------------------------
-- 25. QUEM EXECUTA O QUÊ
-- ---------------------------------------------------------------------
revoke execute on function public._matriz(), public._local_tipo(text, bigint), public._local_do_produto(bigint),
  public._opera_local(bigint), public._exigir_local(bigint), public._nome_local(bigint), public._operador_ok(bigint, text),
  public._movimentar(bigint, text, numeric, numeric, jsonb),
  public._mov_local(bigint, bigint, numeric, numeric, numeric, numeric, jsonb), public._mistura_da_ficha(bigint),
  public._situacao_requisicao(bigint) from public, anon, authenticated;
grant execute on function
  public.acesso_amplo(), public.pode(text), public.salvar_produto(jsonb), public.salvar_ficha(jsonb),
  public.salvar_unidade(jsonb), public.salvar_local(jsonb), public.salvar_linha(jsonb), public.salvar_maceira(jsonb),
  public.salvar_operador(jsonb), public.entrar_operador(bigint, text), public.salvar_parametros_producao(jsonb),
  public.registrar_recebimento(jsonb), public.registrar_saida(jsonb), public.registrar_inventario(jsonb),
  public.corrigir_movimento(bigint, numeric, text, text),
  public.criar_transferencia(jsonb), public.enviar_transferencia(bigint), public.cancelar_transferencia(bigint, text),
  public.receber_transferencia(jsonb), public.criar_requisicao(jsonb), public.cancelar_requisicao(bigint, text),
  public.registrar_consumo(jsonb), public.registrar_producao(jsonb), public.salvar_programacao(jsonb),
  public.reordenar_programacao(jsonb), public.dividir_programacao(bigint, numeric, bigint), public.finalizar_programacao(bigint, text),
  public.iniciar_batelada(jsonb), public.finalizar_bateladas(jsonb), public.cancelar_batelada(bigint, text),
  public.registrar_perda(jsonb), public.fluxo_producao(date, date), public.previsao_producao(date, date),
  public.custos_bateladas(date, date), public.estatisticas_estoque(integer), public.ler_anexo(bigint)
to authenticated;

-- ---------------------------------------------------------------------
-- 26. TEMPO REAL (as telas abertas se atualizam sozinhas quando algo muda)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['movimentos','estoque_local','transferencias','requisicoes','bateladas','programacoes','producoes']
    loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

insert into public.versao_banco (versao, descricao) values ('2.0.0',
  'Estoque por unidade e local, transferências, requisição, bobinas, novo fluxo da produção (pesagem → mistura → maceiras), bateladas, painel e custos')
on conflict (versao) do nothing;


-- =====================================================================
-- Atualização 005 — versão 2.3.0 do banco
-- Acrescenta o parâmetro "Início do turno" (semáforo das maceiras) e deixa o PCP ajustá-lo.
-- Só acrescenta; não apaga nada. Pode rodar mais de uma vez.
-- =====================================================================
insert into public.parametros (chave, valor, descricao) values
  ('producao_inicio_turno', '04:00', 'Produção: hora em que o turno das maceiras começa. Se houver mistura pronta e nenhuma batelada até essa hora + tolerância, a maceira fica laranja "Ainda não iniciou".')
on conflict (chave) do nothing;

update public.parametros
   set descricao = 'Produção: minutos de tolerância para começar (depois do início do turno ou da chegada de mistura com a maceira parada)'
 where chave = 'producao_tolerancia_min';

create or replace function public.salvar_parametros_producao(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare k text; v text;
begin
  perform public._exigir('producao_config');
  for k, v in select * from jsonb_each_text(p) loop
    if k = 'producao_inicio_turno' then
      if v !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Início do turno inválido: use hora no formato 04:00.'; end if;
    elsif k in ('producao_tolerancia_min','producao_tempo_padrao_min','producao_prazo_finalizar_h','mistura_parada_h') then
      if v !~ '^[0-9]+$' or v::int <= 0 or v::int > 1440 then raise exception 'Valor inválido para %: use um número inteiro maior que zero.', k; end if;
    else
      raise exception 'Configuração não permitida aqui: %', k;
    end if;
    update public.parametros set valor = v where chave = k;
  end loop;
end $$;
grant execute on function public.salvar_parametros_producao(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao) values ('2.3.0', 'Parâmetro início do turno das maceiras (semáforo)')
on conflict (versao) do nothing;


-- =====================================================================
-- SEMENTE DO MODO DEMONSTRAÇÃO (dados fictícios)
-- Usado SÓ no modo demonstração (PGlite, dentro do navegador).
-- NUNCA rodar no Supabase de produção.
-- Cria usuários de exemplo, cadastros e ~3 semanas de histórico,
-- usando as MESMAS funções do sistema (as regras são as reais).
-- =====================================================================

create or replace function public.demo_como(p_usuario text)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', (select user_id::text from public.perfis where usuario = p_usuario), false);
end $$;

-- empurra para o dia p_dia tudo que foi criado depois dos marcadores
create or replace function public.demo_deslocar(p_dia date, m jsonb)
returns void language plpgsql as $$
declare base timestamptz := (p_dia + time '06:10') at time zone 'America/Sao_Paulo';
begin
  perform set_config('session_replication_role', 'replica', false);   -- desliga as travas só para ajustar as datas do exemplo
  update public.movimentos set data_hora = base + ((id - (m->>'mov')::bigint) * interval '50 seconds') where id > (m->>'mov')::bigint;
  update public.producoes set data_hora = base + ((id - (m->>'prod')::bigint) * interval '12 minutes') where id > (m->>'prod')::bigint;
  update public.bateladas set iniciada_em = base + interval '40 minutes' + ((id - (m->>'bat')::bigint) * interval '24 minutes'),
         finalizada_em = case when finalizada_em is not null then (p_dia + time '16:30') at time zone 'America/Sao_Paulo' end
   where id > (m->>'bat')::bigint;
  update public.transferencias set separado_em = base + ((id - (m->>'tr')::bigint) * interval '15 minutes'),
         enviado_em = case when enviado_em is not null then base + ((id - (m->>'tr')::bigint) * interval '15 minutes') + interval '2 minutes' end,
         recebido_em = case when recebido_em is not null then base + ((id - (m->>'tr')::bigint) * interval '15 minutes') + interval '9 minutes' end
   where id > (m->>'tr')::bigint;
  update public.requisicoes set criado_em = base - interval '20 minutes' where id > (m->>'req')::bigint;
  update public.recebimentos set data_hora = base + interval '3 hours' where id > (m->>'rec')::bigint;
  update public.programacoes set criado_em = base - interval '1 day', atualizado_em = base - interval '1 day' where id > (m->>'pg')::bigint;
  perform set_config('session_replication_role', 'origin', false);
end $$;

create or replace function public.demo_marcas()
returns jsonb language sql as $$
  select jsonb_build_object('mov', coalesce((select max(id) from public.movimentos),0), 'prod', coalesce((select max(id) from public.producoes),0),
    'bat', coalesce((select max(id) from public.bateladas),0), 'tr', coalesce((select max(id) from public.transferencias),0),
    'req', coalesce((select max(id) from public.requisicoes),0), 'rec', coalesce((select max(id) from public.recebimentos),0),
    'pg', coalesce((select max(id) from public.programacoes),0))
$$;


-- ------------------------------ usuários ------------------------------
insert into auth.users (email, raw_user_meta_data) values
  ('ithalo@estoque.pss', '{"nome":"Ithalo"}'), ('ivan@estoque.pss', '{"nome":"Ivan"}'),
  ('carlos@estoque.pss', '{"nome":"Carlos"}'), ('assistente@estoque.pss', '{"nome":"Assistente almox."}'),
  ('nayara@estoque.pss', '{"nome":"Nayara"}'), ('sheila@estoque.pss', '{"nome":"Sheila"}'),
  ('juliano@estoque.pss', '{"nome":"Juliano"}'), ('abner@estoque.pss', '{"nome":"Abner"}'),
  ('eduardo@estoque.pss', '{"nome":"Eduardo"}'), ('leonardo@estoque.pss', '{"nome":"Leonardo"}'),
  ('financeiro@estoque.pss', '{"nome":"Financeiro"}'), ('faturamento@estoque.pss', '{"nome":"Faturamento"}'),
  ('maceiras@estoque.pss', '{"nome":"Tablet das maceiras"}');
update public.perfis p set ativo = true, papeis = v.papeis, funcao = v.funcao
  from (values ('ithalo', array['admin'], 'Controladoria'), ('ivan', array['comprador'], 'Comprador'),
               ('carlos', array['almoxarifado'], 'Almoxarifado (responsável)'), ('assistente', array['recebimento'], 'Assistente do almoxarifado'),
               ('nayara', array['pesagem'], 'Pesagem (responsável)'), ('sheila', array['pesagem'], 'Pesagem (auxiliar)'),
               ('juliano', array['engenharia'], 'Engenheiro de produção'), ('abner', array['engenharia'], 'Gestor da fábrica'),
               ('eduardo', array['diretoria'], 'Diretor'), ('leonardo', array['diretoria'], 'Diretor'),
               ('financeiro', array['financeiro'], 'Financeiro'), ('faturamento', array['faturamento'], 'Faturamento'),
               ('maceiras', array['padeiro'], 'Tablet da Produção Maceiras')) as v(u, papeis, funcao)
 where p.usuario = v.u;

do $$
declare f_alfa bigint; f_beta bigint; f_gama bigint; f_delta bigint; f_omega bigint; f_sigma bigint;
  far1 bigint; far2 bigint; fer bigint; acu bigint; sal bigint; mel bigint; enz bigint; gor bigint; lei bigint; oleo bigint;
  bfor bigint; bbis bigint; bham bigint; cxa bigint; can bigint; det bigint;
  lin_forma bigint; lin_bis bigint; lin_ham bigint; lin_hot bigint; lin_leite bigint;
  r_forma bigint; r_bis bigint; r_ham bigint; r_hot bigint;
  o_joao bigint; o_pedro bigint; o_maria bigint; o_henrique bigint; o_alisson bigint; o_rafael bigint;
  m1 bigint; m2 bigint; m3 bigint; m4 bigint; m5 bigint; m6 bigint;
  alm bigint := public._local_tipo('almoxarifado'); dep bigint := public._local_tipo('deposito'); pes bigint := public._local_tipo('pesagem');
  mac bigint := public._local_tipo('maceiras'); pcp bigint := public._local_tipo('pcp');
  ped bigint; it record; d int; dia date; mk jsonb; pg bigint; k int; nb int; b bigint; req bigint; tr bigint; rq record;
  fichas bigint[]; macs bigint[]; ops bigint[]; i int; v_ids bigint[]; x record;
begin
  perform public.demo_como('ithalo');
  update public.parametros set valor = 'Indústria e Comércio de Pães Exemplo (demonstração)' where chave = 'empresa_nome';

  -- fornecedores (fictícios)
  f_alfa  := public.salvar_fornecedor('{"nome":"Moinho Alfa","cidade":"Ponta Grossa","uf":"PR","prazo_entrega_dias":5,"condicao_pagamento":"28 dias"}');
  f_beta  := public.salvar_fornecedor('{"nome":"Moinho Beta","cidade":"Uberlândia","uf":"MG","prazo_entrega_dias":4,"condicao_pagamento":"21 dias"}');
  f_gama  := public.salvar_fornecedor('{"nome":"Fermentos Gama","cidade":"São Paulo","uf":"SP","prazo_entrega_dias":2,"condicao_pagamento":"14 dias"}');
  f_delta := public.salvar_fornecedor('{"nome":"Embalagens Delta","cidade":"Ribeirão Preto","uf":"SP","prazo_entrega_dias":7,"condicao_pagamento":"30 dias"}');
  f_sigma := public.salvar_fornecedor('{"nome":"Distribuidora Sigma","cidade":"Franca","uf":"SP","prazo_entrega_dias":3,"condicao_pagamento":"28 dias"}');
  f_omega := public.salvar_fornecedor('{"nome":"Papelaria Ômega","cidade":"Franca","uf":"SP","tipo_pessoa":"PF","prazo_entrega_dias":1}');

  -- produtos
  far1 := public.salvar_produto(jsonb_build_object('codigo','MP001','descricao','Farinha de trigo tipo 1','categoria','materia_prima','grupo','Farinha','marca','Moinho Alfa','classificacao','A',
          'unidade_estoque','kg','unidade_compra','saco','fator_compra',25,'estoque_minimo',1500,'usado_na','maceira','fornecedor_padrao_id',f_alfa));
  far2 := public.salvar_produto(jsonb_build_object('codigo','MP002','descricao','Farinha de trigo especial','categoria','materia_prima','grupo','Farinha','marca','Moinho Beta','classificacao','B',
          'unidade_estoque','kg','unidade_compra','saco','fator_compra',25,'estoque_minimo',800,'usado_na','maceira','fornecedor_padrao_id',f_beta));
  fer  := public.salvar_produto(jsonb_build_object('codigo','MP003','descricao','Fermento biológico fresco','categoria','materia_prima','grupo','Fermento','marca','Fermentos Gama',
          'unidade_estoque','kg','unidade_compra','caixa','fator_compra',10,'estoque_minimo',60,'usado_na','maceira','fornecedor_padrao_id',f_gama));
  oleo := public.salvar_produto(jsonb_build_object('codigo','MP010','descricao','Óleo de soja (untar formas)','categoria','materia_prima','grupo','Óleo',
          'unidade_estoque','L','unidade_compra','galão','fator_compra',18,'estoque_minimo',30,'usado_na','maceira','baixa_producao',false,'fornecedor_padrao_id',f_sigma));
  acu  := public.salvar_produto(jsonb_build_object('codigo','MP004','descricao','Açúcar refinado','categoria','materia_prima','grupo','Açúcar','unidade_estoque','kg','unidade_compra','saco','fator_compra',50,'estoque_minimo',200,'fornecedor_padrao_id',f_sigma));
  sal  := public.salvar_produto(jsonb_build_object('codigo','MP005','descricao','Sal refinado','categoria','materia_prima','grupo','Sal','unidade_estoque','kg','unidade_compra','fardo','fator_compra',30,'estoque_minimo',60,'fornecedor_padrao_id',f_sigma));
  mel  := public.salvar_produto(jsonb_build_object('codigo','MP006','descricao','Melhorador de farinha','categoria','materia_prima','grupo','Melhorador','unidade_estoque','kg','unidade_compra','caixa','fator_compra',10,'estoque_minimo',20,'fornecedor_padrao_id',f_gama));
  enz  := public.salvar_produto(jsonb_build_object('codigo','MP007','descricao','Enzima panificação','categoria','materia_prima','grupo','Enzima','unidade_estoque','kg','unidade_compra','caixa','fator_compra',5,'estoque_minimo',3,'fornecedor_padrao_id',f_gama));
  gor  := public.salvar_produto(jsonb_build_object('codigo','MP008','descricao','Gordura vegetal','categoria','materia_prima','grupo','Gordura','unidade_estoque','kg','unidade_compra','caixa','fator_compra',20,'estoque_minimo',80,'fornecedor_padrao_id',f_sigma));
  lei  := public.salvar_produto(jsonb_build_object('codigo','MP009','descricao','Leite em pó','categoria','materia_prima','grupo','Leite','unidade_estoque','kg','unidade_compra','saco','fator_compra',25,'estoque_minimo',40,'fornecedor_padrao_id',f_sigma));
  bfor := public.salvar_produto(jsonb_build_object('codigo','EMB001','descricao','Bobina pão de forma','categoria','embalagem','grupo','Bobina','unidade_estoque','kg','unidade_compra','kg',
          'unidade2','bobina','peso_embalagem_g',12,'estoque_minimo',300,'fornecedor_padrao_id',f_delta));
  bbis := public.salvar_produto(jsonb_build_object('codigo','EMB002','descricao','Bobina bisnaguinha','categoria','embalagem','grupo','Bobina','unidade_estoque','kg',
          'unidade2','bobina','peso_embalagem_g',9,'estoque_minimo',200,'fornecedor_padrao_id',f_delta));
  bham := public.salvar_produto(jsonb_build_object('codigo','EMB003','descricao','Bobina hambúrguer/hot dog','categoria','embalagem','grupo','Bobina','unidade_estoque','kg',
          'unidade2','bobina','peso_embalagem_g',10,'estoque_minimo',200,'fornecedor_padrao_id',f_delta));
  cxa  := public.salvar_produto(jsonb_build_object('codigo','EMB004','descricao','Caixa de papelão (expedição)','categoria','embalagem','grupo','Caixa','unidade_estoque','un','unidade_compra','fardo','fator_compra',50,'estoque_minimo',500,'fornecedor_padrao_id',f_delta));
  can  := public.salvar_produto(jsonb_build_object('codigo','ESC001','descricao','Caneta esferográfica azul','categoria','escritorio','unidade_estoque','un','controla_estoque',false,'fornecedor_padrao_id',f_omega));
  det  := public.salvar_produto(jsonb_build_object('codigo','LIM001','descricao','Detergente neutro 5 L','categoria','limpeza','unidade_estoque','un','estoque_minimo',4,'fornecedor_padrao_id',f_sigma));

  -- linhas, padeiros, maceiras
  lin_forma := public.salvar_linha('{"nome":"Pão de forma"}'); lin_bis := public.salvar_linha('{"nome":"Bisnaguinha"}');
  lin_ham := public.salvar_linha('{"nome":"Hambúrguer"}'); lin_hot := public.salvar_linha('{"nome":"Hot dog"}');
  lin_leite := public.salvar_linha('{"nome":"Pão de leite"}');
  o_joao := public.salvar_operador('{"nome":"João","pin":"123456"}'); o_pedro := public.salvar_operador('{"nome":"Pedro","pin":"123456"}');
  o_maria := public.salvar_operador('{"nome":"Maria","pin":"123456"}'); o_henrique := public.salvar_operador('{"nome":"Henrique","pin":"123456"}');
  o_alisson := public.salvar_operador('{"nome":"Alisson","pin":"123456"}'); o_rafael := public.salvar_operador('{"nome":"Rafael","pin":"123456"}');
  m1 := public.salvar_maceira(jsonb_build_object('nome','Maceira 1','capacidade_kg',150,'linhas',jsonb_build_array(lin_forma),'operadores',jsonb_build_array(o_joao,o_pedro)));
  m2 := public.salvar_maceira(jsonb_build_object('nome','Maceira 2','capacidade_kg',200,'linhas',jsonb_build_array(lin_forma),'operadores',jsonb_build_array(o_joao,o_pedro)));
  m3 := public.salvar_maceira(jsonb_build_object('nome','Maceira 3','capacidade_kg',150,'linhas',jsonb_build_array(lin_bis,lin_leite),'operadores',jsonb_build_array(o_maria,o_henrique)));
  m4 := public.salvar_maceira(jsonb_build_object('nome','Maceira 4','capacidade_kg',150,'linhas',jsonb_build_array(lin_ham,lin_hot),'operadores',jsonb_build_array(o_alisson)));
  m5 := public.salvar_maceira(jsonb_build_object('nome','Maceira 5','capacidade_kg',100,'linhas',jsonb_build_array(lin_ham,lin_hot),'operadores',jsonb_build_array(o_alisson,o_rafael)));
  m6 := public.salvar_maceira(jsonb_build_object('nome','Maceira 6','capacidade_kg',200,'linhas',jsonb_build_array(lin_forma,lin_bis),'operadores',jsonb_build_array(o_rafael)));

  -- fichas técnicas (embalagem = 1 por pacote, só para custo)
  perform public.demo_como('juliano');
  r_forma := public.salvar_ficha(jsonb_build_object('codigo','R001','nome','Pão de forma tradicional','produto_final','Pão de forma tradicional 500 g',
     'rendimento_qtd',500,'rendimento_unidade','pacotes','linha_id',lin_forma,'tempo_batelada_min',30,'itens',jsonb_build_array(
     jsonb_build_object('produto_id',far1,'quantidade',100,'unidade','kg'), jsonb_build_object('produto_id',fer,'quantidade',4,'unidade','kg'),
     jsonb_build_object('produto_id',acu,'quantidade',6,'unidade','kg'), jsonb_build_object('produto_id',sal,'quantidade',2,'unidade','kg'),
     jsonb_build_object('produto_id',mel,'quantidade',1,'unidade','kg'), jsonb_build_object('produto_id',gor,'quantidade',4,'unidade','kg'),
     jsonb_build_object('produto_id',bfor,'quantidade',1))));
  r_bis := public.salvar_ficha(jsonb_build_object('codigo','R002','nome','Bisnaguinha','produto_final','Bisnaguinha 300 g',
     'rendimento_qtd',420,'rendimento_unidade','pacotes','linha_id',lin_bis,'tempo_batelada_min',25,'itens',jsonb_build_array(
     jsonb_build_object('produto_id',far2,'quantidade',80,'unidade','kg'), jsonb_build_object('produto_id',fer,'quantidade',3,'unidade','kg'),
     jsonb_build_object('produto_id',acu,'quantidade',9,'unidade','kg'), jsonb_build_object('produto_id',lei,'quantidade',2,'unidade','kg'),
     jsonb_build_object('produto_id',sal,'quantidade',1.2,'unidade','kg'), jsonb_build_object('produto_id',gor,'quantidade',6,'unidade','kg'),
     jsonb_build_object('produto_id',bbis,'quantidade',1))));
  r_ham := public.salvar_ficha(jsonb_build_object('codigo','R003','nome','Pão de hambúrguer','produto_final','Pão de hambúrguer c/ 6',
     'rendimento_qtd',300,'rendimento_unidade','pacotes','linha_id',lin_ham,'tempo_batelada_min',20,'itens',jsonb_build_array(
     jsonb_build_object('produto_id',far1,'quantidade',75,'unidade','kg'), jsonb_build_object('produto_id',fer,'quantidade',3,'unidade','kg'),
     jsonb_build_object('produto_id',acu,'quantidade',5,'unidade','kg'), jsonb_build_object('produto_id',sal,'quantidade',1.5,'unidade','kg'),
     jsonb_build_object('produto_id',mel,'quantidade',0.8,'unidade','kg'), jsonb_build_object('produto_id',enz,'quantidade',0.05,'unidade','kg'),
     jsonb_build_object('produto_id',bham,'quantidade',1))));
  r_hot := public.salvar_ficha(jsonb_build_object('codigo','R004','nome','Pão hot dog','produto_final','Pão hot dog c/ 10',
     'rendimento_qtd',260,'rendimento_unidade','pacotes','linha_id',lin_hot,'tempo_batelada_min',20,'itens',jsonb_build_array(
     jsonb_build_object('produto_id',far1,'quantidade',70,'unidade','kg'), jsonb_build_object('produto_id',fer,'quantidade',2.8,'unidade','kg'),
     jsonb_build_object('produto_id',acu,'quantidade',4,'unidade','kg'), jsonb_build_object('produto_id',sal,'quantidade',1.4,'unidade','kg'),
     jsonb_build_object('produto_id',gor,'quantidade',3,'unidade','kg'), jsonb_build_object('produto_id',bham,'quantidade',1))));

  -- ------------------------- compras iniciais (há 24 dias) -------------------------
  mk := public.demo_marcas();
  perform public.demo_como('ivan');
  for it in select * from (values
      (f_alfa, far1, 200, 'saco', 92.5), (f_beta, far2, 70, 'saco', 98.0), (f_gama, fer, 30, 'caixa', 135.0),
      (f_gama, mel, 8, 'caixa', 210.0), (f_gama, enz, 2, 'caixa', 310.0), (f_sigma, acu, 12, 'saco', 205.0),
      (f_sigma, sal, 8, 'fardo', 48.0), (f_sigma, gor, 14, 'caixa', 178.0), (f_sigma, lei, 8, 'saco', 590.0),
      (f_sigma, oleo, 6, 'galão', 145.0), (f_delta, cxa, 40, 'fardo', 62.0), (f_sigma, det, 10, 'un', 24.9)) as t(forn, prod, q, un, preco) loop
    ped := public.salvar_pedido(jsonb_build_object('fornecedor_id', it.forn, 'data_pedido', current_date - 27, 'previsao_entrega', current_date - 24, 'previsao_pagamento', current_date + 4,
             'itens', jsonb_build_array(jsonb_build_object('produto_id', it.prod, 'quantidade', it.q, 'unidade', it.un, 'preco_unitario', it.preco))));
    perform public.demo_como('carlos');
    perform public.registrar_recebimento(jsonb_build_object('pedido_id', ped, 'nota_fiscal', (1000 + ped)::text, 'itens',
      (select jsonb_agg(jsonb_build_object('pedido_item_id', pi.id, 'produto_id', pi.produto_id, 'quantidade', pi.quantidade, 'unidade', pi.unidade))
         from public.pedido_itens pi where pi.pedido_id = ped)));
    perform public.demo_como('ivan');
  end loop;
  -- bobinas: peso de cada entrega varia (nº de bobinas informado no recebimento)
  for it in select * from (values (bfor, 900, 18, 16.8), (bbis, 600, 13, 17.5), (bham, 700, 15, 16.2)) as t(prod, kg, bob, preco) loop
    ped := public.salvar_pedido(jsonb_build_object('fornecedor_id', f_delta, 'data_pedido', current_date - 27, 'previsao_entrega', current_date - 24, 'previsao_pagamento', current_date + 4,
             'itens', jsonb_build_array(jsonb_build_object('produto_id', it.prod, 'quantidade', it.kg, 'unidade', 'kg', 'preco_unitario', it.preco))));
    perform public.demo_como('assistente');
    perform public.registrar_recebimento(jsonb_build_object('pedido_id', ped, 'nota_fiscal', (2000 + ped)::text, 'itens',
      (select jsonb_agg(jsonb_build_object('pedido_item_id', pi.id, 'produto_id', pi.produto_id, 'quantidade', pi.quantidade, 'unidade', pi.unidade, 'qtd2', it.bob))
         from public.pedido_itens pi where pi.pedido_id = ped)));
    perform public.demo_como('ivan');
  end loop;
  perform public.demo_deslocar(current_date - 24, mk);
  update public.pedidos set criado_em = now() - interval '27 days';

  -- ------------------------- 20 dias de produção -------------------------
  fichas := array[r_forma, r_bis, r_ham, r_hot];
  macs := array[m1, m3, m4, m5];
  ops := array[o_joao, o_maria, o_alisson, o_rafael];
  for d in reverse 20..1 loop
    dia := current_date - d;
    if extract(dow from dia) = 0 then continue; end if;      -- domingo não produz
    mk := public.demo_marcas();
    if d % 5 = 0 then                                         -- reposição a cada 5 dias
      for it in select * from (values (f_alfa, far1, 150, 'saco', 93.0 + d * 0.1), (f_beta, far2, 50, 'saco', 98.5), (f_gama, fer, 20, 'caixa', 136.0),
          (f_sigma, acu, 8, 'saco', 206.0), (f_sigma, sal, 3, 'fardo', 48.5), (f_gama, mel, 3, 'caixa', 212.0), (f_sigma, gor, 10, 'caixa', 179.0),
          (f_sigma, lei, 2, 'saco', 595.0)) as t(forn, prod, q, un, preco) loop
        perform public.demo_como('ivan');
        ped := public.salvar_pedido(jsonb_build_object('fornecedor_id', it.forn, 'data_pedido', dia - 3, 'previsao_entrega', dia, 'previsao_pagamento', dia + 25,
                 'itens', jsonb_build_array(jsonb_build_object('produto_id', it.prod, 'quantidade', it.q, 'unidade', it.un, 'preco_unitario', it.preco))));
        perform public.demo_como('assistente');
        perform public.registrar_recebimento(jsonb_build_object('pedido_id', ped, 'nota_fiscal', (3000 + ped)::text, 'itens',
          (select jsonb_agg(jsonb_build_object('pedido_item_id', pi.id, 'produto_id', pi.produto_id, 'quantidade', pi.quantidade, 'unidade', pi.unidade))
             from public.pedido_itens pi where pi.pedido_id = ped)));
        update public.pedidos set criado_em = dia - 3 where id = ped;
      end loop;
    end if;
    for i in 1..4 loop
      nb := 2 + ((d * (i + 2)) % 3);                          -- 2 a 4 bateladas por receita
      perform public.demo_como('juliano');
      pg := public.salvar_programacao(jsonb_build_object('data', dia, 'ficha_id', fichas[i], 'quantidade', nb, 'maceira_id', macs[i], 'operador_id', ops[i]));
      perform public.demo_como(case when d % 2 = 0 then 'nayara' else 'sheila' end);
      perform public.registrar_producao(jsonb_build_object('programacao_id', pg, 'multiplicador', nb, 'enviar', true));
      perform public.demo_como('maceiras');
      for k in 1..nb loop
        b := public.iniciar_batelada(jsonb_build_object('programacao_id', pg, 'maceira_id', macs[i], 'operador_id', ops[i], 'pin', '123456',
               'receber', k = 1, 'itens', (select jsonb_agg(jsonb_build_object('produto_id', fi.produto_id,
                    'quantidade', case when pr.grupo = 'Fermento' then fi.quantidade * (1 + ((d + k) % 5 - 2) * 0.1) else fi.quantidade end, 'padrao', fi.quantidade))
                 from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
                where fi.ficha_id = fichas[i] and pr.categoria = 'materia_prima' and pr.usado_na = 'maceira')));
      end loop;
      perform public.demo_como('juliano');
      perform public.finalizar_bateladas(jsonb_build_object('itens', (select jsonb_agg(jsonb_build_object('id', bb.id,
          'quantidade', bb.rendimento_padrao + ((bb.id * 7) % 21) - 10)) from public.bateladas bb where bb.programacao_id = pg and bb.situacao = 'em_producao')));
      perform public.finalizar_programacao(pg, null);
    end loop;
    -- saída avulsa (polvilhar máquinas) e consumo de embalagem no PCP
    perform public.demo_como('maceiras');
    perform public.registrar_saida(jsonb_build_object('tipo','saida_avulsa','local_id',dep,'operador_id',o_pedro,'pin','123456','motivo','Polvilhar máquinas',
      'itens', jsonb_build_array(jsonb_build_object('produto_id', far1, 'quantidade', 5 + d % 4, 'unidade', 'kg'))));
    -- requisição de bobinas a cada 4 dias
    if d % 4 = 0 then
      perform public.demo_como('juliano');
      req := public.criar_requisicao(jsonb_build_object('observacao', 'Bobinas para a semana', 'itens', jsonb_build_array(
        jsonb_build_object('produto_id', bfor, 'quantidade', 150), jsonb_build_object('produto_id', bbis, 'quantidade', 90),
        jsonb_build_object('produto_id', bham, 'quantidade', 120))));
      perform public.demo_como('carlos');
      tr := public.criar_transferencia(jsonb_build_object('origem_id', alm, 'destino_id', pcp, 'requisicao_id', req, 'enviar', true,
        'itens', (select jsonb_agg(jsonb_build_object('produto_id', ri.produto_id, 'quantidade', ri.quantidade, 'requisicao_item_id', ri.id,
                    'qtd2', round(ri.quantidade / 50))) from public.requisicao_itens ri where ri.requisicao_id = req)));
      perform public.demo_como('juliano');
      perform public.receber_transferencia(jsonb_build_object('id', tr));
    end if;
    perform public.demo_como('juliano');
    for x in select e.produto_id, e.qtd2_disponivel from public.estoque_local e join public.produtos p on p.id = e.produto_id
              where e.local_id = pcp and p.unidade2 is not null and e.qtd2_disponivel >= 1 loop
      perform public.registrar_consumo(jsonb_build_object('local_id', pcp, 'itens', jsonb_build_array(jsonb_build_object('produto_id', x.produto_id, 'qtd2', 1))));
    end loop;
    perform public.demo_deslocar(dia, mk);
  end loop;

  -- ------------------------- pedidos em aberto (a receber) -------------------------
  perform public.demo_como('ivan');
  ped := public.salvar_pedido(jsonb_build_object('fornecedor_id', f_alfa, 'data_pedido', current_date - 2, 'previsao_entrega', current_date + 2, 'previsao_pagamento', current_date + 30,
    'observacao', 'Entregar no Depósito Produção', 'itens', jsonb_build_array(jsonb_build_object('produto_id', far1, 'quantidade', 80, 'unidade', 'saco', 'preco_unitario', 94))));
  ped := public.salvar_pedido(jsonb_build_object('fornecedor_id', f_delta, 'data_pedido', current_date - 1, 'previsao_entrega', current_date + 5, 'previsao_pagamento', current_date + 35,
    'itens', jsonb_build_array(jsonb_build_object('produto_id', bfor, 'quantidade', 600, 'unidade', 'kg', 'preco_unitario', 17.1))));

  -- ------------------------- HOJE (painel ao vivo) -------------------------
  mk := public.demo_marcas();
  perform public.demo_como('juliano');
  -- uma requisição pendente para o almoxarifado (sininho)
  perform public.criar_requisicao(jsonb_build_object('observacao', 'Entregar para o Juliano na linha 1', 'itens', jsonb_build_array(
    jsonb_build_object('produto_id', bfor, 'quantidade', 100, 'qtd2', 2), jsonb_build_object('produto_id', cxa, 'quantidade', 200))));
  pg := public.salvar_programacao(jsonb_build_object('data', current_date, 'ficha_id', r_forma, 'quantidade', 12, 'maceira_id', m1, 'operador_id', o_joao, 'prioridade', 1));
  perform public.salvar_programacao(jsonb_build_object('data', current_date, 'ficha_id', r_forma, 'quantidade', 8, 'maceira_id', m2, 'operador_id', o_pedro, 'prioridade', 1));
  perform public.salvar_programacao(jsonb_build_object('data', current_date, 'ficha_id', r_bis, 'quantidade', 10, 'maceira_id', m3, 'operador_id', o_maria, 'prioridade', 1));
  perform public.salvar_programacao(jsonb_build_object('data', current_date, 'ficha_id', r_ham, 'quantidade', 6, 'maceira_id', m4, 'operador_id', o_alisson, 'prioridade', 1));
  perform public.salvar_programacao(jsonb_build_object('data', current_date, 'ficha_id', r_hot, 'quantidade', 6, 'maceira_id', m4, 'operador_id', o_alisson, 'prioridade', 2));
  perform public.salvar_programacao(jsonb_build_object('data', current_date + 1, 'ficha_id', r_forma, 'quantidade', 14, 'maceira_id', m1, 'operador_id', o_joao, 'prioridade', 1));
  perform public.salvar_programacao(jsonb_build_object('data', current_date + 1, 'ficha_id', r_bis, 'quantidade', 10, 'maceira_id', m3, 'operador_id', o_maria, 'prioridade', 1));
  -- pesagem já pesou e enviou parte
  perform public.demo_como('nayara');
  for rq in select g.id, g.ficha_id, g.maceira_id, g.quantidade from public.programacoes g where g.data = current_date order by g.id loop
    if rq.maceira_id = m1 then perform public.registrar_producao(jsonb_build_object('programacao_id', rq.id, 'multiplicador', 6, 'enviar', true));
    elsif rq.maceira_id = m2 then perform public.registrar_producao(jsonb_build_object('programacao_id', rq.id, 'multiplicador', 3, 'enviar', true));
    elsif rq.maceira_id = m3 then perform public.registrar_producao(jsonb_build_object('programacao_id', rq.id, 'multiplicador', 4, 'enviar', true));
                                 perform public.registrar_producao(jsonb_build_object('programacao_id', rq.id, 'multiplicador', 2));
    end if;
  end loop;
  -- padeiros começaram
  perform public.demo_como('maceiras');
  for rq in select g.id, g.ficha_id, g.maceira_id, g.operador_id from public.programacoes g where g.data = current_date and g.maceira_id in (m1, m2, m3) order by g.id loop
    for k in 1..(case when rq.maceira_id = m1 then 3 when rq.maceira_id = m2 then 1 else 2 end) loop
      perform public.iniciar_batelada(jsonb_build_object('programacao_id', rq.id, 'maceira_id', rq.maceira_id, 'operador_id', rq.operador_id, 'pin', '123456',
        'receber', k = 1, 'itens', (select jsonb_agg(jsonb_build_object('produto_id', fi.produto_id, 'quantidade', fi.quantidade, 'padrao', fi.quantidade))
          from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
         where fi.ficha_id = rq.ficha_id and pr.categoria = 'materia_prima' and pr.usado_na = 'maceira')));
    end loop;
  end loop;
  perform set_config('session_replication_role', 'replica', false);
  -- horários de hoje: M1 no ritmo (último início há 12 min), M2 atrasada (laranja), M3 muito atrasada (vermelho)
  update public.transferencias set separado_em = now() - interval '3 hours', enviado_em = now() - interval '170 minutes',
         recebido_em = case when recebido_em is not null then now() - interval '160 minutes' end where id > (mk->>'tr')::bigint;
  update public.producoes set data_hora = now() - interval '3 hours' where id > (mk->>'prod')::bigint;
  update public.bateladas b set iniciada_em = now() - case
      when b.maceira_id = m1 then interval '12 minutes' * (1 + (select count(*) from public.bateladas bx where bx.maceira_id = m1 and bx.id > b.id and bx.id > (mk->>'bat')::bigint) * 2.5)
      when b.maceira_id = m2 then interval '50 minutes'
      else interval '65 minutes' + interval '25 minutes' * (select count(*) from public.bateladas bx where bx.maceira_id = m3 and bx.id > b.id and bx.id > (mk->>'bat')::bigint) end
   where b.id > (mk->>'bat')::bigint;
  update public.movimentos m set data_hora = coalesce((select b.iniciada_em from public.bateladas b where b.id = m.batelada_id), now() - interval '3 hours')
   where m.id > (mk->>'mov')::bigint;
  update public.requisicoes set criado_em = now() - interval '35 minutes' where id > (mk->>'req')::bigint;
  perform set_config('session_replication_role', 'origin', false);
end $$;

select set_config('request.jwt.claim.sub', '', false);
drop function public.demo_deslocar(date, jsonb);
drop function public.demo_marcas();
drop function public.demo_como(text);


-- ===== ATUALIZAÇÕES v2.6 e v2.7 (mesmos arquivos aplicados no Supabase) =====
-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.6 · SEGURANÇA + TEMPO REAL
--
-- COMO APLICAR (uma vez só, leva poucos segundos):
--   Supabase › SQL Editor › New query › colar este arquivo inteiro › Run.
--   Pode rodar de novo sem problema. NÃO apaga nem altera nenhum dado: só reforça
--   as regras de acesso. No fim aparece uma CONFERÊNCIA: todas as linhas devem dizer "OK".
--
-- O QUE FAZ:
--  1. Ninguém sem login executa função nenhuma do sistema (antes elas recusavam lá dentro;
--     agora nem chegam a rodar).
--  2. Tabelas só podem ser LIDAS pelo app; gravar, apagar ou esvaziar só pelas funções
--     do sistema (que conferem o papel de quem pede). Sem login: nem leitura.
--  3. Funções com privilégio elevado: caminho de busca travado (public, pg_temp), boa
--     prática do PostgreSQL contra tabelas "falsas".
--  4. Tablet do padeiro (papel só "padeiro"): deixa de ler pedidos de compra, preços,
--     fornecedores, recebimentos, movimentações e o log de auditoria (não usa nenhum deles).
--  5. Anexos (nota fiscal das transferências): só PDF e fotos, conferidos pelo conteúdo
--     real do arquivo, com nome limpo. Bloqueia arquivo disfarçado (ex.: página web maliciosa).
--  6. Tempo real para pedidos, recebimentos e cadastros (mesmo conteúdo do tempo-real-v2.5.sql).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1 e 3. FUNÇÕES
-- ---------------------------------------------------------------------
do $$
declare f record; tinha boolean;
begin
  for f in
    select p.oid, p.oid::regprocedure as assin, p.prosecdef
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.prokind in ('f', 'p')
       and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')   -- não mexe em extensões
  loop
    tinha := has_function_privilege('authenticated', f.oid, 'execute');
    execute format('revoke execute on function %s from public, anon', f.assin);
    -- quem é logado continua exatamente com o que já podia (nem mais, nem menos)
    if tinha and not has_function_privilege('authenticated', f.oid, 'execute') then
      execute format('grant execute on function %s to authenticated', f.assin);
    end if;
    if f.prosecdef then
      execute format('alter function %s set search_path = public, pg_temp', f.assin);
    end if;
  end loop;
end $$;
-- funções criadas no futuro também nascem fechadas para quem não tem login
alter default privileges in schema public revoke execute on functions from public, anon;

-- ---------------------------------------------------------------------
-- 2. TABELAS: app só lê; gravação só pelas funções do sistema
-- ---------------------------------------------------------------------
revoke insert, update, delete, truncate, references, trigger on all tables in schema public from anon, authenticated;
revoke select on all tables in schema public from anon;
revoke all on all sequences in schema public from anon, authenticated;
alter default privileges in schema public revoke insert, update, delete, truncate, references, trigger on tables from anon, authenticated;
alter default privileges in schema public revoke select on tables from anon;
alter default privileges in schema public revoke all on sequences from anon, authenticated;

-- ---------------------------------------------------------------------
-- 4. MENOR ACESSO PARA O TABLET DO PADEIRO
-- ---------------------------------------------------------------------
create or replace function public.so_padeiro()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.usuario_ativo() and public.meus_papeis() <@ array['padeiro']::text[]
$$;
revoke execute on function public.so_padeiro() from public, anon;
grant execute on function public.so_padeiro() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['pedidos', 'pedido_itens', 'recebimentos', 'fornecedores'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop policy if exists leitura on public.%I', t);
      execute format('create policy leitura on public.%I for select to authenticated using ((public.acesso_amplo() and not public.so_padeiro()) or (public.usuario_ativo() and ''financeiro'' = any(public.meus_papeis())))', t);
    end if;
  end loop;
  foreach t in array array['auditoria', 'fichas_historico', 'movimentos'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop policy if exists leitura on public.%I', t);
      execute format('create policy leitura on public.%I for select to authenticated using (public.acesso_amplo() and not public.so_padeiro())', t);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 5. ANEXOS: só PDF e fotos, conferidos pelos bytes do arquivo
-- ---------------------------------------------------------------------
create or replace function public._anexo_valido()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare b bytea; t text; c text;
begin
  c := regexp_replace(coalesce(new.conteudo, ''), '\s', '', 'g');
  if c = '' or length(c) > 4500000 then raise exception 'Anexo vazio ou muito grande (máximo ~3 MB).'; end if;
  begin
    b := decode(substr(c, 1, 24), 'base64');
  exception when others then
    raise exception 'Anexo recusado: arquivo corrompido.';
  end;
  t := case
    when substr(b, 1, 4) = '\x25504446'::bytea then 'application/pdf'                                   -- %PDF
    when substr(b, 1, 3) = '\xffd8ff'::bytea then 'image/jpeg'
    when substr(b, 1, 4) = '\x89504e47'::bytea then 'image/png'
    when substr(b, 1, 4) = '\x52494646'::bytea and substr(b, 9, 4) = '\x57454250'::bytea then 'image/webp' -- RIFF....WEBP
    when substr(b, 5, 4) = '\x66747970'::bytea then 'image/heic'                                        -- ....ftyp
    else null end;
  if t is null then raise exception 'Anexo recusado: envie a nota em PDF ou uma foto (JPG, PNG, WEBP ou HEIC).'; end if;
  new.conteudo := c;
  new.tipo := t;                                                            -- o tipo vem do conteúdo, nunca de quem enviou
  new.nome := left(regexp_replace(coalesce(nullif(btrim(new.nome), ''), 'anexo'), '[^[:alnum:] ._()-]', '_', 'g'), 120);
  return new;
end $$;
revoke execute on function public._anexo_valido() from public, anon, authenticated;
do $$
begin
  if to_regclass('public.anexos') is not null then
    execute 'drop trigger if exists valida on public.anexos';
    execute 'create trigger valida before insert or update on public.anexos for each row execute function public._anexo_valido()';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 6. TEMPO REAL (pedidos, recebimentos e cadastros)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['pedidos','pedido_itens','recebimentos','produtos','fornecedores','fichas_tecnicas','ficha_itens',
                             'parametros','perfis','locais','unidades','maceiras','operadores','linhas_producao']
    loop
      if to_regclass('public.' || t) is not null
         and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Funções que alguém SEM LOGIN pode executar' as verificacao,
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end as resultado
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas que alguém SEM LOGIN pode ler',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and has_table_privilege('anon', c.oid, 'select')
union all
select 'Tabelas que o app consegue gravar direto (sem as funções)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
   and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update')
        or has_table_privilege('authenticated', c.oid, 'delete') or has_table_privilege('authenticated', c.oid, 'truncate'))
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Funções privilegiadas sem caminho de busca travado',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.prosecdef
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
   and not coalesce(array_to_string(p.proconfig, ',') like '%search_path=public, pg_temp%', false);


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.7 · PRODUÇÃO
-- (aplicar DEPOIS da v2.6; pode rodar de novo sem problema; não apaga dados)
--
--  1. Papel "Gestor da produção" (gestor_producao): mesmas permissões de produção da
--     engenharia (programar, mudar masseira/ordem, finalizar e corrigir bateladas).
--  2. Avisos de mudança na programação para o tablet: criados AUTOMATICAMENTE quando a
--     ordem, a masseira, a quantidade muda, entra produção nova ou uma sai (só a do dia).
--     O padeiro confirma com nome + senha ("ciente"). Recado manual do engenheiro também.
--  3. Batelada iniciada "fora da nova ordem": marcada automaticamente (não trava nada).
--  4. Correções de batelada (trocar masseira / trocar padeiro) só por engenharia, gestor
--     da produção ou admin, com motivo obrigatório; nada é apagado (fica antes/depois).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PAPEL "GESTOR DA PRODUÇÃO"
-- ---------------------------------------------------------------------
alter table public.perfis drop constraint if exists perfis_papeis_check;
alter table public.perfis add constraint perfis_papeis_check check (papeis <@ array['admin','comprador','almoxarifado','recebimento',
  'pesagem','engenharia','diretoria','financeiro','faturamento','padeiro','gestor_producao']::text[]);

create or replace function public.acesso_amplo()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public.usuario_ativo() and public.meus_papeis() &&
         array['admin','comprador','almoxarifado','recebimento','pesagem','engenharia','diretoria','padeiro','gestor_producao']::text[]
$$;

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
    else array[]::text[] end)::text[], false)
$$;

-- ---------------------------------------------------------------------
-- 2. AVISOS DE MUDANÇA NA PROGRAMAÇÃO (tablet da produção)
-- ---------------------------------------------------------------------
create table if not exists public.avisos_producao (
  id                 bigint generated always as identity primary key,
  criado_em          timestamptz not null default now(),
  criado_por         uuid references auth.users(id) default auth.uid(),
  maceira_id         bigint references public.maceiras(id),
  programacao_id     bigint references public.programacoes(id),
  tipo               text not null check (tipo in ('ordem','masseira','nova','retirada','quantidade','recado')),
  texto              text not null check (length(texto) between 1 and 500),
  ciente_em          timestamptz,
  ciente_operador_id bigint references public.operadores(id),
  ciente_por         uuid references auth.users(id)
);
create index if not exists avisos_producao_pendentes on public.avisos_producao (maceira_id) where ciente_em is null;
create index if not exists avisos_producao_data on public.avisos_producao (criado_em);
alter table public.avisos_producao enable row level security;
alter table public.avisos_producao force row level security;
revoke all on public.avisos_producao from anon, authenticated;
grant select on public.avisos_producao to authenticated;
drop policy if exists leitura on public.avisos_producao;
create policy leitura on public.avisos_producao for select to authenticated using (public.acesso_amplo());

-- texto curto e simples ("Pão de forma: passou de 2º para 1º.")
create or replace function public._aviso_programacao()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_ficha text; v_mac_old text; v_mac_new text; v_q text;
begin
  if new.data is distinct from public._hoje() then return new; end if;              -- só a produção do dia
  select nome into v_ficha from public.fichas_tecnicas where id = new.ficha_id;
  v_q := trim(to_char(new.quantidade, 'FM999990.##')); v_q := rtrim(v_q, '.');
  if tg_op = 'INSERT' then
    if new.situacao = 'ativa' and new.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (new.maceira_id, new.id, 'nova',
        format('NOVA produção: %s, %s bateladas, em %sº lugar.', v_ficha, v_q, coalesce(new.prioridade::text, '?')));
    end if;
    return new;
  end if;
  if new.finalizada_em is not null and old.finalizada_em is null then return new; end if;   -- finalização não é mudança
  if new.situacao = 'cancelada' and old.situacao is distinct from 'cancelada' then
    if old.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (old.maceira_id, new.id, 'retirada',
        format('CANCELADA: %s não é mais para fazer.', v_ficha));
    end if;
    return new;
  end if;
  if new.situacao <> 'ativa' then return new; end if;
  if new.maceira_id is distinct from old.maceira_id then
    select nome into v_mac_old from public.maceiras where id = old.maceira_id;
    select nome into v_mac_new from public.maceiras where id = new.maceira_id;
    if old.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (old.maceira_id, new.id, 'masseira',
        format('SAIU daqui: %s foi para %s.', v_ficha, coalesce(v_mac_new, 'outra masseira')));
    end if;
    if new.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (new.maceira_id, new.id, 'masseira',
        format('VEIO para cá: %s (%s bateladas), em %sº lugar%s.', v_ficha, v_q, coalesce(new.prioridade::text, '?'),
               case when v_mac_old is not null then ', vindo da ' || v_mac_old else '' end));
    end if;
    return new;
  end if;
  if new.maceira_id is not null and new.prioridade is distinct from old.prioridade then
    insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (new.maceira_id, new.id, 'ordem',
      format('ORDEM mudou: %s passou de %sº para %sº.', v_ficha, coalesce(old.prioridade::text, '?'), coalesce(new.prioridade::text, '?')));
  end if;
  if new.maceira_id is not null and new.quantidade is distinct from old.quantidade then
    insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (new.maceira_id, new.id, 'quantidade',
      format('QUANTIDADE mudou: %s agora são %s bateladas (antes %s).', v_ficha, v_q, rtrim(trim(to_char(old.quantidade, 'FM999990.##')), '.')));
  end if;
  return new;
end $$;
revoke execute on function public._aviso_programacao() from public, anon, authenticated;
drop trigger if exists aviso_tablet on public.programacoes;
create trigger aviso_tablet after insert or update on public.programacoes for each row execute function public._aviso_programacao();

-- recado manual do engenheiro / gestor para a masseira
create or replace function public.enviar_recado_producao(p_maceira bigint, p_texto text)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint; v_t text := nullif(btrim(coalesce(p_texto, '')), '');
begin
  perform public._exigir('programacao');
  if v_t is null then raise exception 'Escreva o recado.'; end if;
  if length(v_t) > 300 then raise exception 'Recado muito longo (máximo 300 letras).'; end if;
  if not exists (select 1 from public.maceiras where id = p_maceira) then raise exception 'Escolha a masseira.'; end if;
  insert into public.avisos_producao (maceira_id, tipo, texto) values (p_maceira, 'recado', 'RECADO: ' || v_t) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.enviar_recado_producao(bigint, text) from public, anon;
grant execute on function public.enviar_recado_producao(bigint, text) to authenticated;

-- o padeiro confirma que viu (nome + senha): fica registrado quem e quando
create or replace function public.confirmar_avisos_producao(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint := (p->>'operador_id')::bigint; v_n int;
begin
  perform public._exigir('batelada');
  if v_oper is null then raise exception 'Escolha o seu nome.'; end if;
  if not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  update public.avisos_producao set ciente_em = now(), ciente_operador_id = v_oper, ciente_por = auth.uid()
   where ciente_em is null and id in (select (x)::bigint from jsonb_array_elements_text(coalesce(p->'ids', '[]'::jsonb)) x);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke execute on function public.confirmar_avisos_producao(jsonb) from public, anon;
grant execute on function public.confirmar_avisos_producao(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3. BATELADA INICIADA FORA DA ORDEM (só marca; não trava)
--    "Na ordem" = a 1ª da fila da masseira (menor prioridade) que ainda tem batelada por
--    iniciar E tem mistura pronta na produção.
-- ---------------------------------------------------------------------
alter table public.bateladas add column if not exists fora_da_ordem boolean not null default false;
create or replace function public._batelada_ordem()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_prog public.programacoes; v_esperada bigint; v_mac bigint := public._local_tipo('maceiras');
begin
  if new.programacao_id is null or new.maceira_id is null then return new; end if;
  select * into v_prog from public.programacoes where id = new.programacao_id;
  if not found then return new; end if;
  select p.id into v_esperada
    from public.programacoes p
   where p.data = v_prog.data and p.maceira_id = new.maceira_id and p.situacao = 'ativa' and p.finalizada_em is null
     and (select count(*) from public.bateladas b where b.programacao_id = p.id and b.situacao <> 'cancelada') < ceil(p.quantidade)
     and exists (select 1 from public.produtos m join public.estoque_local e on e.produto_id = m.id and e.local_id = v_mac
                  where m.ficha_id = p.ficha_id and m.categoria = 'intermediario' and e.disponivel >= 0.9999)
   order by p.prioridade nulls last, p.id
   limit 1;
  new.fora_da_ordem := v_esperada is not null and v_esperada <> new.programacao_id;
  return new;
end $$;
revoke execute on function public._batelada_ordem() from public, anon, authenticated;
drop trigger if exists ordem on public.bateladas;
create trigger ordem before insert on public.bateladas for each row execute function public._batelada_ordem();

-- ---------------------------------------------------------------------
-- 4. CORREÇÕES DE BATELADA (engenharia, gestor da produção, admin)
-- ---------------------------------------------------------------------
create table if not exists public.correcoes_producao (
  id          bigint generated always as identity primary key,
  criado_em   timestamptz not null default now(),
  criado_por  uuid references auth.users(id) default auth.uid(),
  batelada_id bigint not null references public.bateladas(id),
  tipo        text not null check (tipo in ('masseira','padeiro')),
  antes       jsonb,
  depois      jsonb,
  motivo      text not null check (length(motivo) between 3 and 500)
);
create index if not exists correcoes_producao_batelada on public.correcoes_producao (batelada_id);
alter table public.correcoes_producao enable row level security;
alter table public.correcoes_producao force row level security;
revoke all on public.correcoes_producao from anon, authenticated;
grant select on public.correcoes_producao to authenticated;
drop policy if exists leitura on public.correcoes_producao;
create policy leitura on public.correcoes_producao for select to authenticated using (public.acesso_amplo() and not public.so_padeiro());
drop trigger if exists protege on public.correcoes_producao;
create trigger protege before update or delete on public.correcoes_producao for each row execute function public.bloquear_alteracao();

create or replace function public.corrigir_batelada(p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare b public.bateladas; v_mot text := nullif(btrim(coalesce(p->>'motivo', '')), '');
        v_mac bigint := (p->>'maceira_id')::bigint; v_oper bigint := (p->>'operador_id')::bigint;
begin
  perform public._exigir('finalizar_batelada');
  if v_mot is null or length(v_mot) < 3 then raise exception 'Informe o motivo da correção.'; end if;
  select * into b from public.bateladas where id = (p->>'id')::bigint for update;
  if not found then raise exception 'Batelada não encontrada.'; end if;
  if b.situacao = 'cancelada' then raise exception 'Batelada cancelada não pode ser corrigida.'; end if;
  if v_mac is not null and v_mac is distinct from b.maceira_id then
    if not exists (select 1 from public.maceiras where id = v_mac) then raise exception 'Masseira inválida.'; end if;
    insert into public.correcoes_producao (batelada_id, tipo, antes, depois, motivo)
    values (b.id, 'masseira', jsonb_build_object('maceira_id', b.maceira_id), jsonb_build_object('maceira_id', v_mac), v_mot);
    update public.bateladas set maceira_id = v_mac where id = b.id;
  end if;
  if v_oper is not null and v_oper is distinct from b.operador_id then
    if not exists (select 1 from public.operadores where id = v_oper) then raise exception 'Padeiro inválido.'; end if;
    insert into public.correcoes_producao (batelada_id, tipo, antes, depois, motivo)
    values (b.id, 'padeiro', jsonb_build_object('operador_id', b.operador_id), jsonb_build_object('operador_id', v_oper), v_mot);
    update public.bateladas set operador_id = v_oper where id = b.id;
    -- as movimentações de estoque são imutáveis (registro contábil): a correção fica registrada aqui e na batelada
  end if;
end $$;
revoke execute on function public.corrigir_batelada(jsonb) from public, anon;
grant execute on function public.corrigir_batelada(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5. TEMPO REAL (o aviso aparece no tablet na hora)
-- ---------------------------------------------------------------------
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['avisos_producao','correcoes_producao'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

insert into public.versao_banco (versao, descricao)
select '2.7.0', 'Gestor da produção, avisos de mudança no tablet, fora da ordem e correções de batelada'
where not exists (select 1 from public.versao_banco where versao = '2.7.0');

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Papel gestor_producao aceito' as verificacao,
       case when pg_get_constraintdef(oid) like '%gestor_producao%' then 'OK' else 'ATENÇÃO' end as resultado
  from pg_constraint where conname = 'perfis_papeis_check'
union all
select 'Aviso automático ligado na programação', case when exists (select 1 from pg_trigger where tgname = 'aviso_tablet') then 'OK' else 'ATENÇÃO' end
union all
select 'Marcação "fora da ordem" ligada', case when exists (select 1 from pg_trigger where tgname = 'ordem' and tgrelid = 'public.bateladas'::regclass) then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Tabelas que o app consegue gravar direto',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
   and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update')
        or has_table_privilege('authenticated', c.oid, 'delete'));


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.9 · ORDEM DA PESAGEM + AVISOS + "BASE"
-- (aplicar DEPOIS da v2.7; pode rodar de novo sem problema; não apaga dados)
--
--  1. Ordem da PESAGEM (prioridade_pesagem): uma ordem única do dia para a pesagem,
--     separada da ordem de cada masseira. Só admin, engenharia e gestor da produção mudam.
--  2. Botão URGENTE: põe a produção em 1º lugar na pesagem E na masseira dela, de uma vez.
--  3. Avisos melhores: um aviso por mudança (não um por linha), com o que mudou em
--     destaque e a nova ordem. A pesagem também recebe avisos e confirma com o próprio login.
--  4. "Mistura" passa a se chamar "Base" (Base – Pão de forma).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. ORDEM DA PESAGEM
-- ---------------------------------------------------------------------
alter table public.programacoes add column if not exists prioridade_pesagem integer;
alter table public.programacoes drop constraint if exists programacoes_prioridade_pesagem_check;
alter table public.programacoes add constraint programacoes_prioridade_pesagem_check
  check (prioridade_pesagem is null or prioridade_pesagem between 1 and 9999);
create index if not exists programacoes_dia_pesagem on public.programacoes (data, prioridade_pesagem);

-- as que ainda não têm ordem da pesagem: rodadas intercaladas entre as masseiras
-- (1ª de cada masseira, depois a 2ª de cada uma…)
with o as (
  select g.id, row_number() over (partition by g.data order by g.prioridade nulls last, m.ordem nulls last, g.maceira_id nulls last, g.id) n,
         coalesce((select max(x.prioridade_pesagem) from public.programacoes x where x.data = g.data), 0) base
    from public.programacoes g left join public.maceiras m on m.id = g.maceira_id
   where g.prioridade_pesagem is null)
update public.programacoes p set prioridade_pesagem = least(o.base + o.n, 9999) from o where o.id = p.id;

-- produção nova entra no FIM da fila da pesagem
create or replace function public._prioridade_pesagem_padrao()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.prioridade_pesagem is null then
    select least(coalesce(max(prioridade_pesagem), 0) + 1, 9999) into new.prioridade_pesagem
      from public.programacoes where data = new.data;
  end if;
  return new;
end $$;
revoke execute on function public._prioridade_pesagem_padrao() from public, anon, authenticated;
drop trigger if exists prioridade_pesagem on public.programacoes;
create trigger prioridade_pesagem before insert on public.programacoes for each row execute function public._prioridade_pesagem_padrao();

-- ---------------------------------------------------------------------
-- 2. AVISOS: setor (masseira ou pesagem), tipo "urgente" e detalhe (nova ordem)
-- ---------------------------------------------------------------------
alter table public.avisos_producao add column if not exists setor text not null default 'masseira';
alter table public.avisos_producao drop constraint if exists avisos_producao_setor_check;
alter table public.avisos_producao add constraint avisos_producao_setor_check check (setor in ('masseira','pesagem'));
alter table public.avisos_producao add column if not exists detalhe text;
alter table public.avisos_producao drop constraint if exists avisos_producao_detalhe_check;
alter table public.avisos_producao add constraint avisos_producao_detalhe_check check (detalhe is null or length(detalhe) <= 600);
alter table public.avisos_producao drop constraint if exists avisos_producao_tipo_check;
alter table public.avisos_producao add constraint avisos_producao_tipo_check
  check (tipo in ('ordem','masseira','nova','retirada','quantidade','recado','urgente'));
create index if not exists avisos_producao_pend_setor on public.avisos_producao (setor) where ciente_em is null;

-- "Nova ordem: 1º Pão de forma · 2º Bisnaguinha · …" (fila de uma masseira no dia)
create or replace function public._texto_ordem_masseira(p_mac bigint, p_data date)
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select left('Nova ordem: ' || coalesce(string_agg(s.n || 'º ' || s.nome, ' · ' order by s.n), '–'), 600)
    from (select row_number() over (order by g.prioridade nulls last, g.id) n, f.nome
            from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
           where g.maceira_id = p_mac and g.data = p_data and g.situacao = 'ativa' and g.finalizada_em is null
           order by g.prioridade nulls last, g.id limit 8) s
$$;
-- fila da PESAGEM no dia (só o que ainda falta pesar)
create or replace function public._texto_ordem_pesagem(p_data date)
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select left('Ordem da pesagem: ' || coalesce(string_agg(s.n || 'º ' || s.nome, ' · ' order by s.n), '–'), 600)
    from (select row_number() over (order by g.prioridade_pesagem nulls last, g.id) n, f.nome
            from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
           where g.data = p_data and g.situacao = 'ativa' and g.finalizada_em is null
             and coalesce((select sum(pr.multiplicador) from public.producoes pr where pr.programacao_id = g.id), 0) < g.quantidade - 0.0001
           order by g.prioridade_pesagem nulls last, g.id limit 8) s
$$;
revoke execute on function public._texto_ordem_masseira(bigint, date) from public, anon, authenticated;
revoke execute on function public._texto_ordem_pesagem(date) from public, anon, authenticated;

-- aviso automático da programação (mesmo de antes, com 3 mudanças):
--  · mudança de ORDEM feita pelo quadro vira UM aviso por masseira (feito em reordenar_programacao)
--  · a pesagem também fica sabendo de produção nova ou cancelada no dia
--  · nomes das receitas em MAIÚSCULAS (leitura rápida no tablet)
create or replace function public._aviso_programacao()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_ficha text; v_mac_old text; v_mac_new text; v_q text; v_lote boolean := coalesce(current_setting('pss.reordenando', true), '') = '1';
begin
  if new.data is distinct from public._hoje() then return new; end if;              -- só a produção do dia
  select upper(nome) into v_ficha from public.fichas_tecnicas where id = new.ficha_id;
  v_q := trim(to_char(new.quantidade, 'FM999990.##')); v_q := rtrim(v_q, '.');
  if tg_op = 'INSERT' then
    if new.situacao = 'ativa' then
      if new.maceira_id is not null then
        insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe) values (new.maceira_id, new.id, 'nova',
          format('NOVA produção: %s (%s bateladas), em %sº lugar.', v_ficha, v_q, coalesce(new.prioridade::text, '?')),
          public._texto_ordem_masseira(new.maceira_id, new.data));
      end if;
      insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe) values ('pesagem', new.id, 'nova',
        format('NOVA produção para pesar: %s (%s receitas).', v_ficha, v_q), public._texto_ordem_pesagem(new.data));
    end if;
    return new;
  end if;
  if new.finalizada_em is not null and old.finalizada_em is null then return new; end if;   -- finalização não é mudança
  if new.situacao = 'cancelada' and old.situacao is distinct from 'cancelada' then
    if old.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (old.maceira_id, new.id, 'retirada',
        format('CANCELADA: %s não é mais para fazer.', v_ficha));
    end if;
    insert into public.avisos_producao (setor, programacao_id, tipo, texto) values ('pesagem', new.id, 'retirada',
      format('CANCELADA: %s não é mais para pesar.', v_ficha));
    return new;
  end if;
  if new.situacao <> 'ativa' then return new; end if;
  if new.maceira_id is distinct from old.maceira_id then
    select nome into v_mac_old from public.maceiras where id = old.maceira_id;
    select nome into v_mac_new from public.maceiras where id = new.maceira_id;
    if old.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (old.maceira_id, new.id, 'masseira',
        format('SAIU daqui: %s foi para %s.', v_ficha, coalesce(v_mac_new, 'outra masseira')));
    end if;
    if new.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (new.maceira_id, new.id, 'masseira',
        format('VEIO para cá: %s (%s bateladas), em %sº lugar%s.', v_ficha, v_q, coalesce(new.prioridade::text, '?'),
               case when v_mac_old is not null then ', vindo da ' || v_mac_old else '' end));
    end if;
    return new;
  end if;
  if not v_lote and new.maceira_id is not null and new.prioridade is distinct from old.prioridade then
    insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe) values (new.maceira_id, new.id, 'ordem',
      case when new.prioridade = 1 then format('%s passou para o 1º lugar: PRIORIDADE MÁXIMA.', v_ficha)
           else format('%s passou de %sº para %sº lugar.', v_ficha, coalesce(old.prioridade::text, '?'), coalesce(new.prioridade::text, '?')) end,
      public._texto_ordem_masseira(new.maceira_id, new.data));
  end if;
  if new.maceira_id is not null and new.quantidade is distinct from old.quantidade then
    insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (new.maceira_id, new.id, 'quantidade',
      format('QUANTIDADE mudou: %s agora são %s bateladas (antes %s).', v_ficha, v_q, rtrim(trim(to_char(old.quantidade, 'FM999990.##')), '.')));
  end if;
  return new;
end $$;
revoke execute on function public._aviso_programacao() from public, anon, authenticated;

-- Um aviso por fila que mudou. Quem "mudou de verdade" = a única que subiu (ou a única que desceu);
-- as outras só andaram uma casa por consequência.
-- p_antes: {"<id>": {"m": masseira antes, "p": posição antes}}; p_setor: 'masseira' ou 'pesagem'
create or replace function public._avisar_nova_ordem(p_antes jsonb, p_setor text)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_hoje date := public._hoje(); r record; v_n int := 0; v_txt text; v_prim bigint;
begin
  for r in
    select g.maceira_id mac from public.programacoes g
     where p_setor = 'masseira' and g.id in (select k::bigint from jsonb_object_keys(p_antes) k)
       and g.data = v_hoje and g.maceira_id is not null and g.situacao = 'ativa'
    union
    select null::bigint where p_setor = 'pesagem'
  loop
    with mud as (
      select g.id, upper(f.nome) nome,
             case when p_setor = 'pesagem' then g.prioridade_pesagem else g.prioridade end nova,
             (p_antes -> g.id::text ->> 'p')::int velha
        from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
       where g.id in (select k::bigint from jsonb_object_keys(p_antes) k) and g.data = v_hoje and g.situacao = 'ativa'
         and (p_setor = 'pesagem' or (g.maceira_id = r.mac and (p_antes -> g.id::text ->> 'm')::bigint is not distinct from r.mac))),
    m2 as (select * from mud where nova is distinct from velha and velha is not null),
    esc as (
      select * from m2 where nova < velha and (select count(*) from m2 where nova < velha) = 1
      union all
      select * from m2 where nova > velha and (select count(*) from m2 where nova < velha) <> 1 and (select count(*) from m2 where nova > velha) = 1
      union all
      select * from m2 where nova < velha and (select count(*) from m2 where nova < velha) > 1 and (select count(*) from m2 where nova > velha) <> 1)
    select left(string_agg(case when nova = 1 then nome || ' passou para o 1º lugar: PRIORIDADE MÁXIMA.'
                                else nome || ' passou de ' || velha || 'º para ' || nova || 'º lugar.' end, ' ' order by nova), 500),
           min(id)
      into v_txt, v_prim from esc;
    if v_txt is not null then
      if p_setor = 'pesagem' then
        insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe)
        values ('pesagem', v_prim, 'ordem', v_txt, public._texto_ordem_pesagem(v_hoje));
      else
        insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe)
        values (r.mac, v_prim, 'ordem', v_txt, public._texto_ordem_masseira(r.mac, v_hoje));
      end if;
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;
revoke execute on function public._avisar_nova_ordem(jsonb, text) from public, anon, authenticated;

-- quadro das masseiras: mesma função de antes + UM aviso por masseira
create or replace function public.reordenar_programacao(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare itj jsonb; v_n int := 0; v_antes jsonb;
begin
  perform public._exigir('programacao');
  if jsonb_typeof(coalesce(p, 'null'::jsonb)) <> 'array' then raise exception 'Lista inválida.'; end if;
  if jsonb_array_length(p) > 500 then raise exception 'Lista grande demais.'; end if;
  select coalesce(jsonb_object_agg(g.id::text, jsonb_build_object('m', g.maceira_id, 'p', g.prioridade)), '{}'::jsonb) into v_antes
    from public.programacoes g where g.id in (select (x->>'id')::bigint from jsonb_array_elements(p) x);
  perform set_config('pss.reordenando', '1', true);
  for itj in select * from jsonb_array_elements(p) loop
    if (itj->>'prioridade') is not null and (itj->>'prioridade')::int not between 1 and 9999 then raise exception 'Posição inválida.'; end if;
    update public.programacoes set maceira_id = (itj->>'maceira_id')::bigint, prioridade = coalesce((itj->>'prioridade')::int, prioridade),
           operador_id = case when itj ? 'operador_id' then (itj->>'operador_id')::bigint else operador_id end,
           atualizado_em = now(), atualizado_por = auth.uid()
     where id = (itj->>'id')::bigint and situacao = 'ativa' and finalizada_em is null;
    v_n := v_n + found::int;
  end loop;
  perform set_config('pss.reordenando', '', true);
  perform public._avisar_nova_ordem(v_antes, 'masseira');
  return v_n;
end $$;
revoke execute on function public.reordenar_programacao(jsonb) from public, anon;
grant execute on function public.reordenar_programacao(jsonb) to authenticated;

-- ordem da pesagem: recebe os ids na ordem desejada ([id1, id2, …] → 1º, 2º, …)
create or replace function public.reordenar_pesagem(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n int := 0; v_antes jsonb; r record;
begin
  perform public._exigir('programacao');
  if jsonb_typeof(coalesce(p, 'null'::jsonb)) <> 'array' then raise exception 'Lista inválida.'; end if;
  if jsonb_array_length(p) > 500 then raise exception 'Lista grande demais.'; end if;
  if exists (select 1 from jsonb_array_elements(p) x where jsonb_typeof(x) <> 'number') then raise exception 'Lista inválida.'; end if;
  select coalesce(jsonb_object_agg(g.id::text, jsonb_build_object('p', g.prioridade_pesagem)), '{}'::jsonb) into v_antes
    from public.programacoes g where g.id in (select (x #>> '{}')::bigint from jsonb_array_elements(p) x);
  for r in select (x #>> '{}')::bigint id, min(o) pos from jsonb_array_elements(p) with ordinality t(x, o) group by 1 order by 2 loop
    v_n := v_n + 1;
    update public.programacoes set prioridade_pesagem = v_n, atualizado_em = now(), atualizado_por = auth.uid()
     where id = r.id and situacao = 'ativa' and finalizada_em is null and prioridade_pesagem is distinct from v_n;
  end loop;
  perform public._avisar_nova_ordem(v_antes, 'pesagem');
  return v_n;
end $$;
revoke execute on function public.reordenar_pesagem(jsonb) from public, anon;
grant execute on function public.reordenar_pesagem(jsonb) to authenticated;

-- URGENTE: 1º lugar na pesagem E na masseira dela, com aviso para os dois setores
create or replace function public.programacao_urgente(p_id bigint)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare v public.programacoes; v_nome text;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' or v.finalizada_em is not null then raise exception 'Esta produção não está aberta.'; end if;
  select upper(nome) into v_nome from public.fichas_tecnicas where id = v.ficha_id;
  perform set_config('pss.reordenando', '1', true);
  with o as (select g.id, row_number() over (order by case when g.id = p_id then 0 else 1 end, g.prioridade_pesagem nulls last, g.id) n
               from public.programacoes g where g.data = v.data and g.situacao = 'ativa' and g.finalizada_em is null)
  update public.programacoes g set prioridade_pesagem = least(o.n, 9999), atualizado_em = now(), atualizado_por = auth.uid()
    from o where o.id = g.id and g.prioridade_pesagem is distinct from least(o.n, 9999);
  if v.maceira_id is not null then
    with o as (select g.id, row_number() over (order by case when g.id = p_id then 0 else 1 end, g.prioridade nulls last, g.id) n
                 from public.programacoes g where g.data = v.data and g.maceira_id = v.maceira_id and g.situacao = 'ativa' and g.finalizada_em is null)
    update public.programacoes g set prioridade = least(o.n, 9999), atualizado_em = now(), atualizado_por = auth.uid()
      from o where o.id = g.id and g.prioridade is distinct from least(o.n, 9999);
  end if;
  perform set_config('pss.reordenando', '', true);
  if v.data = public._hoje() then
    if v.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe) values (v.maceira_id, p_id, 'urgente',
        format('URGENTE: %s passou para o 1º lugar. PRIORIDADE MÁXIMA.', v_nome), public._texto_ordem_masseira(v.maceira_id, v.data));
    end if;
    insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe) values ('pesagem', p_id, 'urgente',
      format('URGENTE: pese %s primeiro. PRIORIDADE MÁXIMA.', v_nome), public._texto_ordem_pesagem(v.data));
  end if;
  return true;
end $$;
revoke execute on function public.programacao_urgente(bigint) from public, anon;
grant execute on function public.programacao_urgente(bigint) to authenticated;

-- o padeiro confirma só os avisos da MASSEIRA (nome + senha)
create or replace function public.confirmar_avisos_producao(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint := (p->>'operador_id')::bigint; v_n int;
begin
  perform public._exigir('batelada');
  if v_oper is null then raise exception 'Escolha o seu nome.'; end if;
  if not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  update public.avisos_producao set ciente_em = now(), ciente_operador_id = v_oper, ciente_por = auth.uid()
   where ciente_em is null and setor = 'masseira'
     and id in (select (x)::bigint from jsonb_array_elements_text(coalesce(p->'ids', '[]'::jsonb)) x);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke execute on function public.confirmar_avisos_producao(jsonb) from public, anon;
grant execute on function public.confirmar_avisos_producao(jsonb) to authenticated;

-- a pesagem confirma os avisos dela com o próprio login (fica registrado quem e quando)
create or replace function public.confirmar_avisos_pesagem(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n int;
begin
  perform public._exigir('saida_receita');
  if jsonb_typeof(coalesce(p->'ids', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'ids') > 500 then raise exception 'Lista inválida.'; end if;
  update public.avisos_producao set ciente_em = now(), ciente_por = auth.uid()
   where ciente_em is null and setor = 'pesagem'
     and id in (select (x)::bigint from jsonb_array_elements_text(p->'ids') x);
  get diagnostics v_n = row_count;
  return v_n;
end $$;
revoke execute on function public.confirmar_avisos_pesagem(jsonb) from public, anon;
grant execute on function public.confirmar_avisos_pesagem(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3. "MISTURA" PASSA A SE CHAMAR "BASE"
-- ---------------------------------------------------------------------
create or replace function public._mistura_da_ficha(p_ficha bigint)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint; f public.fichas_tecnicas;
begin
  select id into v_id from public.produtos where ficha_id = p_ficha and categoria = 'intermediario';
  select * into f from public.fichas_tecnicas where id = p_ficha;
  if v_id is not null then
    update public.produtos set descricao = 'Base – ' || f.nome, grupo = 'Base', ativo = f.ativo
     where id = v_id and (descricao <> 'Base – ' || f.nome or grupo is distinct from 'Base' or ativo <> f.ativo);
    return v_id;
  end if;
  insert into public.produtos (codigo, descricao, categoria, grupo, unidade_estoque, controla_estoque, baixa_producao, baixa_requisicao,
                               local_padrao_id, ficha_id, ativo, observacao)
  values ('MIS-' || f.codigo, 'Base – ' || f.nome, 'intermediario', 'Base', 'un', true, true, false,
          public._local_tipo('pesagem'), p_ficha, f.ativo, 'Produto intermediário: 1 un = 1 base pesada (balde). Criado pelo sistema.')
  on conflict (codigo) do nothing
  returning id into v_id;
  if v_id is null then select id into v_id from public.produtos where codigo = 'MIS-' || f.codigo; end if;
  return v_id;
end $$;
revoke execute on function public._mistura_da_ficha(bigint) from public, anon, authenticated;

update public.produtos p set descricao = 'Base – ' || f.nome, grupo = 'Base',
       observacao = replace(coalesce(p.observacao, ''), '1 receita pesada', '1 base pesada')
  from public.fichas_tecnicas f
 where p.ficha_id = f.id and p.categoria = 'intermediario' and (p.descricao <> 'Base – ' || f.nome or p.grupo is distinct from 'Base');

update public.parametros set descricao = replace(replace(descricao, 'mistura', 'base'), 'Mistura', 'Base')
 where descricao ilike '%mistura%';

-- iniciar batelada: igual à anterior; só a mensagem fala em "base"
create or replace function public.iniciar_batelada(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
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
    v_ficha := v_prog.ficha_id;
  end if;
  select * into f from public.fichas_tecnicas where id = v_ficha;
  if not found then raise exception 'Receita não encontrada.'; end if;
  if (p->>'maceira_id') is null or not exists (select 1 from public.maceiras where id = (p->>'maceira_id')::bigint) then
    raise exception 'Escolha a maceira.'; end if;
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
    if v_pr.categoria <> 'materia_prima' then raise exception 'Na maceira só entra matéria-prima.'; end if;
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
end $$;
revoke execute on function public.iniciar_batelada(jsonb) from public, anon;
grant execute on function public.iniciar_batelada(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.9.0', 'Ordem da pesagem, botão urgente, avisos melhores (pesagem também), mistura passa a se chamar base'
where not exists (select 1 from public.versao_banco where versao = '2.9.0');

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Ordem da pesagem preenchida' as verificacao,
       case when count(*) filter (where prioridade_pesagem is null) = 0 then 'OK' else 'ATENÇÃO: ' || count(*) filter (where prioridade_pesagem is null) || ' sem ordem' end as resultado
  from public.programacoes
union all
select 'Produção nova entra no fim da pesagem', case when exists (select 1 from pg_trigger where tgname = 'prioridade_pesagem') then 'OK' else 'ATENÇÃO' end
union all
select 'Avisos com setor (masseira/pesagem)', case when exists (select 1 from information_schema.columns where table_name = 'avisos_producao' and column_name = 'setor') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções novas só para quem tem login',
       case when count(*) = 3 then 'OK' else 'ATENÇÃO' end
  from pg_proc p where p.proname in ('reordenar_pesagem','programacao_urgente','confirmar_avisos_pesagem')
   and not has_function_privilege('anon', p.oid, 'execute') and has_function_privilege('authenticated', p.oid, 'execute')
union all
select '"Mistura" virou "Base" nos produtos',
       case when count(*) = 0 then 'OK' else 'ATENÇÃO: ' || count(*) end
  from public.produtos where categoria = 'intermediario' and descricao like 'Mistura –%'
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Tabelas que o app consegue gravar direto',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
   and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update')
        or has_table_privilege('authenticated', c.oid, 'delete'))
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.9.0') then 'OK (2.9.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.10 · PADEIRO FINALIZA + TEMPO E TOLERÂNCIA
-- (aplicar DEPOIS da v2.9; pode rodar de novo sem problema; não apaga dados)
--
--  1. Tempo e TOLERÂNCIA por receita (ex.: 30 min + 10 de tolerância). Receita sem tolerância
--     usa o padrão de Parâmetros da produção (producao_tolerancia_batelada_min = 10).
--     Até o tempo: no prazo · até tempo + tolerância: atenção · depois: atrasada.
--  2. O PADEIRO finaliza a batelada (nome + senha, um toque). Não digita quantidade:
--     fica registrado o rendimento médio da receita (o definido pelo engenheiro).
--     Fica registrado qual padeiro finalizou (finalizada_operador_id), além de data e hora.
--  3. A engenharia continua podendo finalizar (bateladas esquecidas), como antes.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. TEMPO E TOLERÂNCIA POR RECEITA
-- ---------------------------------------------------------------------
alter table public.fichas_tecnicas add column if not exists tolerancia_batelada_min integer;
alter table public.fichas_tecnicas drop constraint if exists fichas_tecnicas_tolerancia_batelada_min_check;
alter table public.fichas_tecnicas add constraint fichas_tecnicas_tolerancia_batelada_min_check
  check (tolerancia_batelada_min is null or tolerancia_batelada_min between 0 and 600);

insert into public.parametros (chave, valor, descricao) values
  ('producao_tolerancia_batelada_min', '10', 'Produção: tolerância padrão da batelada (minutos além do tempo da receita antes de ficar atrasada)')
on conflict (chave) do nothing;

create or replace function public.salvar_parametros_producao(p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare k text; v text;
begin
  perform public._exigir('producao_config');
  for k, v in select * from jsonb_each_text(p) loop
    if k = 'producao_inicio_turno' then
      if v !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'Início do turno inválido: use hora no formato 04:00.'; end if;
    elsif k in ('producao_tolerancia_min','producao_tempo_padrao_min','producao_prazo_finalizar_h','mistura_parada_h') then
      if v !~ '^[0-9]+$' or v::int <= 0 or v::int > 1440 then raise exception 'Valor inválido para %: use um número inteiro maior que zero.', k; end if;
    elsif k = 'producao_tolerancia_batelada_min' then
      if v !~ '^[0-9]+$' or v::int > 600 then raise exception 'Tolerância inválida: use um número de 0 a 600 minutos.'; end if;
    else
      raise exception 'Configuração não permitida aqui: %', k;
    end if;
    update public.parametros set valor = v where chave = k;
  end loop;
end $$;
revoke execute on function public.salvar_parametros_producao(jsonb) from public, anon;
grant execute on function public.salvar_parametros_producao(jsonb) to authenticated;

-- salvar ficha técnica: igual à anterior + tolerância (com histórico)
create or replace function public.salvar_ficha(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p->>'id')::bigint; v_old public.fichas_tecnicas; it jsonb; r record;
        v_novos jsonb := '{}'::jsonb; v_desc text[] := '{}'; v_pid bigint; v_q numeric;
        k text; v text; v_pr public.produtos; v_n int := 0; v_cat text;
begin
  perform public._exigir('ficha_tecnica');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da ficha técnica.'; end if;
  if public._texto(p,'rendimento_qtd') is null and public._texto(p,'rendimento') ~ '^\s*[0-9][0-9.]*(,[0-9]+)?\s*\S' then
    p := p || jsonb_build_object(
      'rendimento_qtd', replace(replace(substring(p->>'rendimento' from '^\s*([0-9][0-9.]*(,[0-9]+)?)'), '.', ''), ',', '.'),
      'rendimento_unidade', coalesce(public._texto(p,'rendimento_unidade'), btrim(regexp_replace(p->>'rendimento', '^\s*[0-9][0-9.]*(,[0-9]+)?\s*', ''))));
  end if;
  if public._texto(p,'rendimento_qtd') is not null and (p->>'rendimento_qtd')::numeric <= 0 then
    raise exception 'O rendimento precisa ser maior que zero.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int <= 0 then
    raise exception 'O tempo da batelada precisa ser maior que zero.';
  end if;
  if (p->>'tolerancia_batelada_min') is not null and (p->>'tolerancia_batelada_min')::int not between 0 and 600 then
    raise exception 'A tolerância precisa ser de 0 a 600 minutos.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int > 1440 then
    raise exception 'O tempo da batelada pode ser no máximo 1440 minutos.';
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) = 0 then
    raise exception 'A ficha técnica precisa de pelo menos 1 ingrediente.';
  end if;
  if public._texto(p,'codigo') is not null and exists (select 1 from public.fichas_tecnicas
       where lower(codigo) = lower(btrim(p->>'codigo')) and id is distinct from v_id) then
    raise exception 'Já existe uma ficha técnica com o código %.', p->>'codigo';
  end if;
  for it in select * from jsonb_array_elements(p->'itens') loop
    v_pid := (it->>'produto_id')::bigint;
    select categoria into v_cat from public.produtos where id = v_pid;
    if v_cat is null or v_cat not in ('materia_prima','embalagem') then
      raise exception 'Ficha técnica só aceita matéria-prima e embalagem (produto %).', v_pid;
    end if;
    if coalesce((it->>'quantidade')::numeric, 0) <= 0 then
      raise exception 'Quantidade do ingrediente precisa ser maior que zero.';
    end if;
    v_q := case when v_cat = 'embalagem' then (it->>'quantidade')::numeric      -- por unidade produzida
                else (it->>'quantidade')::numeric * public._fator(v_pid, it->>'unidade') end;
    v_novos := jsonb_set(v_novos, array[v_pid::text], to_jsonb(coalesce((v_novos->>v_pid::text)::numeric, 0) + v_q));
  end loop;
  if not exists (select 1 from jsonb_object_keys(v_novos) k2 join public.produtos pr on pr.id = k2::bigint where pr.categoria = 'materia_prima') then
    raise exception 'A ficha técnica precisa de pelo menos 1 matéria-prima.';
  end if;

  if v_id is null then
    insert into public.fichas_tecnicas (codigo, nome, produto_final, rendimento, rendimento_qtd, rendimento_unidade, observacao, ativo,
        linha_id, tempo_batelada_min, tolerancia_batelada_min, atualizado_em, atualizado_por)
    values (coalesce(btrim(p->>'codigo'), 'R' || lpad((select coalesce(max(id),0)+1 from public.fichas_tecnicas)::text, 3, '0')),
            btrim(p->>'nome'), public._texto(p,'produto_final'), public._texto(p,'rendimento'),
            (public._texto(p,'rendimento_qtd'))::numeric, public._texto(p,'rendimento_unidade'),
            public._texto(p,'observacao'), coalesce((p->>'ativo')::boolean, true),
            (p->>'linha_id')::bigint, (p->>'tempo_batelada_min')::int, (p->>'tolerancia_batelada_min')::int, now(), auth.uid())
    returning id into v_id;
    select count(*) into v_n from jsonb_object_keys(v_novos);
    v_desc := array[format('Criou a ficha com %s %s', v_n, case when v_n = 1 then 'item' else 'itens' end)];
  else
    select * into v_old from public.fichas_tecnicas where id = v_id for update;
    if not found then raise exception 'Ficha técnica não encontrada.'; end if;
    if public._texto(p,'codigo') is not null and v_old.codigo is distinct from btrim(p->>'codigo') then
      v_desc := v_desc || format('código: "%s" → "%s"', v_old.codigo, btrim(p->>'codigo')); end if;
    if v_old.nome is distinct from btrim(p->>'nome') then
      v_desc := v_desc || format('nome: "%s" → "%s"', v_old.nome, btrim(p->>'nome')); end if;
    if v_old.produto_final is distinct from public._texto(p,'produto_final') then
      v_desc := v_desc || format('produto final: "%s" → "%s"', coalesce(v_old.produto_final,''), coalesce(public._texto(p,'produto_final'),'')); end if;
    if v_old.rendimento_qtd is distinct from (public._texto(p,'rendimento_qtd'))::numeric
       or v_old.rendimento_unidade is distinct from public._texto(p,'rendimento_unidade') then
      v_desc := v_desc || format('rendimento por receita: %s %s → %s %s', coalesce(public._fmt(v_old.rendimento_qtd),'–'), coalesce(v_old.rendimento_unidade,''),
                                 coalesce(public._fmt((public._texto(p,'rendimento_qtd'))::numeric),'–'), coalesce(public._texto(p,'rendimento_unidade'),'')); end if;
    if v_old.tempo_batelada_min is distinct from (p->>'tempo_batelada_min')::int then
      v_desc := v_desc || format('tempo da batelada: %s → %s min', coalesce(v_old.tempo_batelada_min::text,'–'), coalesce(p->>'tempo_batelada_min','–')); end if;
    if v_old.tolerancia_batelada_min is distinct from (p->>'tolerancia_batelada_min')::int then
      v_desc := v_desc || format('tolerância da batelada: %s → %s min', coalesce(v_old.tolerancia_batelada_min::text,'–'), coalesce(p->>'tolerancia_batelada_min','–')); end if;
    if v_old.linha_id is distinct from (p->>'linha_id')::bigint then
      v_desc := v_desc || 'mudou a linha de produção'::text; end if;
    if v_old.observacao is distinct from public._texto(p,'observacao') then
      v_desc := v_desc || 'alterou a observação'::text; end if;
    if v_old.ativo is distinct from coalesce((p->>'ativo')::boolean, true) then
      v_desc := v_desc || (case when coalesce((p->>'ativo')::boolean, true) then 'reativou a ficha' else 'desativou a ficha' end); end if;
    update public.fichas_tecnicas set codigo = coalesce(btrim(p->>'codigo'), codigo), nome = btrim(p->>'nome'), produto_final = public._texto(p,'produto_final'),
      rendimento = public._texto(p,'rendimento'), rendimento_qtd = (public._texto(p,'rendimento_qtd'))::numeric,
      rendimento_unidade = public._texto(p,'rendimento_unidade'), observacao = public._texto(p,'observacao'),
      linha_id = (p->>'linha_id')::bigint, tempo_batelada_min = (p->>'tempo_batelada_min')::int, tolerancia_batelada_min = (p->>'tolerancia_batelada_min')::int,
      ativo = coalesce((p->>'ativo')::boolean, true), atualizado_em = now(), atualizado_por = auth.uid()
    where id = v_id;
    for r in select fi.id, fi.produto_id, fi.quantidade, pr.descricao, pr.unidade_estoque, pr.categoria
               from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = v_id order by fi.id loop
      if not (v_novos ? r.produto_id::text) then
        delete from public.ficha_itens where id = r.id;
        v_desc := v_desc || format('retirou %s (%s %s)', r.descricao, public._fmt(r.quantidade),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, r.quantidade) end);
      elsif abs((v_novos->>r.produto_id::text)::numeric - r.quantidade) > 0.00005 then
        update public.ficha_itens set quantidade = (v_novos->>r.produto_id::text)::numeric where id = r.id;
        v_desc := v_desc || format('%s: %s → %s %s', r.descricao, public._fmt(r.quantidade),
                                   public._fmt((v_novos->>r.produto_id::text)::numeric),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, (v_novos->>r.produto_id::text)::numeric) end);
      end if;
      v_novos := v_novos - r.produto_id::text;
    end loop;
  end if;
  for k, v in select key, value from jsonb_each_text(v_novos) loop
    insert into public.ficha_itens (ficha_id, produto_id, quantidade) values (v_id, k::bigint, v::numeric);
    if v_old.id is not null then
      select * into v_pr from public.produtos where id = k::bigint;
      v_desc := v_desc || format('incluiu %s (%s %s)', v_pr.descricao, public._fmt(v::numeric),
                                 case when v_pr.categoria = 'embalagem' then 'por unidade produzida' else public._un(v_pr.unidade_estoque, v::numeric) end);
    end if;
  end loop;
  if coalesce(array_length(v_desc, 1), 0) > 0 then
    insert into public.fichas_historico (ficha_id, usuario_id, descricao)
    values (v_id, auth.uid(), array_to_string(v_desc, '; '));
  end if;
  perform public._mistura_da_ficha(v_id);
  return v_id;
end $$;
revoke execute on function public.salvar_ficha(jsonb) from public, anon;
grant execute on function public.salvar_ficha(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 2. QUEM FINALIZOU (padeiro) + FINALIZAR PELO PADEIRO
-- ---------------------------------------------------------------------
alter table public.bateladas add column if not exists finalizada_operador_id bigint references public.operadores(id);

-- núcleo (o mesmo cálculo de antes: embalagem, custos, rendimento). Só é chamado pelas duas abaixo.
create or replace function public._finalizar_bateladas(p jsonb, p_oper bigint)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare itj jsonb; b public.bateladas; v_q numeric; v_n int := 0; r record; v_un numeric; v_emb numeric; v_cemb numeric;
        v_det jsonb; v_c public.batelada_custos; v_padrao numeric; v_mov bigint;
begin
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into b from public.bateladas where id = (itj->>'id')::bigint for update;
    if not found then raise exception 'Batelada % não encontrada.', itj->>'id'; end if;
    if b.situacao <> 'em_producao' then continue; end if;
    v_q := coalesce((itj->>'quantidade')::numeric, b.rendimento_padrao);
    if v_q is null then raise exception 'A receita da batelada nº % não tem rendimento padrão: digite a quantidade produzida.', b.id; end if;
    if v_q < 0 then raise exception 'Quantidade produzida não pode ser negativa.'; end if;
    v_cemb := 0; v_det := '[]'::jsonb;
    for r in select fi.produto_id, fi.quantidade, pr.* from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = b.ficha_id and pr.categoria = 'embalagem' loop
      v_un := v_q * r.quantidade;                                         -- nº de embalagens
      v_emb := case when lower(r.unidade_estoque) = 'kg' then v_un * coalesce(r.peso_embalagem_g, 0) / 1000
                    when lower(r.unidade_estoque) = 'g' then v_un * coalesce(r.peso_embalagem_g, 0)
                    else v_un end;                                         -- na unidade de estoque
      v_cemb := v_cemb + v_emb * r.custo_medio;
      v_det := v_det || jsonb_build_array(jsonb_build_object('produto_id', r.produto_id, 'embalagens', v_un, 'qtd_estoque', v_emb,
                                                             'custo', round(v_emb * r.custo_medio, 4), 'baixou', r.baixa_producao and r.controla_estoque));
      if r.baixa_producao and r.controla_estoque and v_emb > 0 then
        v_mov := public._movimentar(r.produto_id, 'saida_receita', -v_emb, null,
          jsonb_build_object('batelada_id', b.id, 'local_id', coalesce(public._local_tipo('pcp'), r.local_padrao_id), 'programacao_id', b.programacao_id,
                             'observacao', format('Embalagem da batelada nº %s (%s un)', b.id, public._fmt(v_un))));
      end if;
    end loop;
    -- custo padrão da ficha (comparação): ficha × custo médio de hoje
    select coalesce(sum(case when pr.categoria = 'embalagem' then v_q * fi.quantidade *
                              case when lower(pr.unidade_estoque) = 'kg' then coalesce(pr.peso_embalagem_g,0)/1000
                                   when lower(pr.unidade_estoque) = 'g' then coalesce(pr.peso_embalagem_g,0) else 1 end
                             else fi.quantidade end * pr.custo_medio), 0)
      into v_padrao from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id where fi.ficha_id = b.ficha_id;
    select * into v_c from public.batelada_custos where batelada_id = b.id;
    update public.batelada_custos set custo_embalagem = round(v_cemb, 4),
           custo_total = round(coalesce(v_c.custo_mistura,0) + coalesce(v_c.custo_maceira,0) + v_cemb, 4),
           custo_unitario = case when v_q > 0 then round((coalesce(v_c.custo_mistura,0) + coalesce(v_c.custo_maceira,0) + v_cemb) / v_q, 6) end,
           custo_padrao = round(v_padrao, 4),
           detalhe = coalesce(detalhe, '{}'::jsonb) || jsonb_build_object('embalagem', v_det)
     where batelada_id = b.id;
    update public.bateladas set situacao = 'finalizada', quantidade_produzida = v_q, finalizada_em = now(), finalizada_por = auth.uid(), finalizada_operador_id = p_oper
     where id = b.id;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma batelada em produção foi selecionada.'; end if;
  return v_n;
end $$;
revoke execute on function public._finalizar_bateladas(jsonb, bigint) from public, anon, authenticated;

-- engenharia / gestor / admin (tela Finalizar bateladas): como antes
create or replace function public.finalizar_bateladas(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform public._exigir('finalizar_batelada');
  if jsonb_array_length(coalesce(p->'itens', '[]'::jsonb)) > 200 then raise exception 'Lista grande demais.'; end if;
  return public._finalizar_bateladas(p, null);
end $$;
revoke execute on function public.finalizar_bateladas(jsonb) from public, anon;
grant execute on function public.finalizar_bateladas(jsonb) to authenticated;

-- PADEIRO: um toque + nome e senha. Sem quantidade: vale o rendimento médio da receita.
create or replace function public.finalizar_batelada_padeiro(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint := (p->>'operador_id')::bigint; b public.bateladas; v_rend numeric;
begin
  perform public._exigir('batelada');
  if v_oper is null then raise exception 'Escolha o seu nome.'; end if;
  if not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  select * into b from public.bateladas where id = (p->>'id')::bigint for update;
  if not found then raise exception 'Batelada não encontrada.'; end if;
  if b.situacao = 'finalizada' then return 0; end if;                          -- toque repetido: não faz nada
  if b.situacao <> 'em_producao' then raise exception 'Esta batelada foi cancelada.'; end if;
  v_rend := coalesce(b.rendimento_padrao, (select rendimento_qtd from public.fichas_tecnicas where id = b.ficha_id));
  if v_rend is null then
    raise exception 'Esta receita ainda não tem o rendimento médio cadastrado. Avise o engenheiro (Fichas técnicas).';
  end if;
  return public._finalizar_bateladas(jsonb_build_object('itens', jsonb_build_array(jsonb_build_object('id', b.id, 'quantidade', v_rend))), v_oper);
end $$;
revoke execute on function public.finalizar_batelada_padeiro(jsonb) from public, anon;
grant execute on function public.finalizar_batelada_padeiro(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.10.0', 'Padeiro finaliza a batelada (rendimento médio), tempo e tolerância por receita'
where not exists (select 1 from public.versao_banco where versao = '2.10.0');

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Tolerância na receita' as verificacao,
       case when exists (select 1 from information_schema.columns where table_name = 'fichas_tecnicas' and column_name = 'tolerancia_batelada_min') then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Tolerância padrão nos parâmetros', case when exists (select 1 from public.parametros where chave = 'producao_tolerancia_batelada_min') then 'OK' else 'ATENÇÃO' end
union all
select 'Padeiro que finalizou fica registrado', case when exists (select 1 from information_schema.columns where table_name = 'bateladas' and column_name = 'finalizada_operador_id') then 'OK' else 'ATENÇÃO' end
union all
select 'Núcleo de finalização fechado (só uso interno)',
       case when not has_function_privilege('authenticated', 'public._finalizar_bateladas(jsonb, bigint)', 'execute')
             and not has_function_privilege('anon', 'public._finalizar_bateladas(jsonb, bigint)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Tabelas que o app consegue gravar direto',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
   and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update')
        or has_table_privilege('authenticated', c.oid, 'delete'))
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.10.0') then 'OK (2.10.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.11 · PRÉ-CADASTRO NO RECEBIMENTO
-- (aplicar DEPOIS da v2.10; pode rodar de novo sem problema; não apaga dados)
--
--  1. Recebimento SEM pedido: quem recebe pode fazer o PRÉ-CADASTRO de um fornecedor
--     (só a razão social) e de um produto (nome curto + unidade + tipo), na hora.
--  2. O pré-cadastro fica marcado até o COMPRADOR abrir e salvar o cadastro
--     (aí sai do sininho dele). Fica registrado quem pré-cadastrou e quem revisou.
--  3. Recebimento sem pedido exige fornecedor e número da nota fiscal (vale no banco).
--  4. Sininho por responsável: cada pessoa marca o que já viu (tabela sininho_vistos, só dela).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. MARCAS DE PRÉ-CADASTRO
-- ---------------------------------------------------------------------
alter table public.produtos     add column if not exists pre_cadastro     boolean not null default false;
alter table public.produtos     add column if not exists pre_cadastro_por uuid references auth.users(id);
alter table public.produtos     add column if not exists pre_cadastro_em  timestamptz;
alter table public.produtos     add column if not exists revisado_por     uuid references auth.users(id);
alter table public.produtos     add column if not exists revisado_em      timestamptz;
alter table public.fornecedores add column if not exists pre_cadastro     boolean not null default false;
alter table public.fornecedores add column if not exists pre_cadastro_por uuid references auth.users(id);
alter table public.fornecedores add column if not exists pre_cadastro_em  timestamptz;
alter table public.fornecedores add column if not exists revisado_por     uuid references auth.users(id);
alter table public.fornecedores add column if not exists revisado_em      timestamptz;
create index if not exists produtos_pre_cadastro on public.produtos (id) where pre_cadastro;
create index if not exists fornecedores_pre_cadastro on public.fornecedores (id) where pre_cadastro;

-- ---------------------------------------------------------------------
-- 2. PRÉ-CADASTRAR (quem recebe mercadoria: admin, almoxarifado, recebimento)
-- ---------------------------------------------------------------------
create or replace function public.pre_cadastrar_fornecedor(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_nome text := btrim(regexp_replace(coalesce(p->>'nome', ''), '\s+', ' ', 'g')); v_id bigint;
begin
  perform public._exigir('recebimento');
  if length(v_nome) < 3 or length(v_nome) > 150 then raise exception 'Escreva a razão social do fornecedor (de 3 a 150 letras).'; end if;
  -- já existe com esse nome? usa o mesmo (não duplica)
  select id into v_id from public.fornecedores
   where lower(nome) = lower(v_nome) or lower(coalesce(razao_social, '')) = lower(v_nome) order by ativo desc, id limit 1;
  if v_id is not null then
    update public.fornecedores set ativo = true where id = v_id and not ativo;
    return v_id;
  end if;
  insert into public.fornecedores (nome, razao_social, observacao, ativo, pre_cadastro, pre_cadastro_por, pre_cadastro_em)
  values (v_nome, v_nome, 'Pré-cadastro feito no recebimento. O comprador precisa completar (CNPJ, contato, condição de pagamento).',
          true, true, auth.uid(), now())
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.pre_cadastrar_fornecedor(jsonb) from public, anon;
grant execute on function public.pre_cadastrar_fornecedor(jsonb) to authenticated;

create or replace function public.pre_cadastrar_produto(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_desc text := btrim(regexp_replace(coalesce(p->>'descricao', ''), '\s+', ' ', 'g'));
        v_un text := btrim(coalesce(p->>'unidade', '')); v_cat text := coalesce(nullif(btrim(p->>'categoria'), ''), 'outros');
        v_id bigint; v_cod text; v_n bigint;
begin
  perform public._exigir('recebimento');
  if length(v_desc) < 3 or length(v_desc) > 80 then raise exception 'Escreva um nome curto para o produto (de 3 a 80 letras). Ex.: Caneta azul.'; end if;
  if v_un not in ('kg','g','L','mL','un','m','cx','pct','rolo','par') then raise exception 'Escolha a unidade (kg, g, L, mL, un, m, cx, pct, rolo ou par).'; end if;
  if v_cat not in ('materia_prima','embalagem','escritorio','limpeza','outros') then raise exception 'Tipo de produto inválido.'; end if;
  -- já existe um produto ativo com esse nome? usa o mesmo (não duplica)
  select id into v_id from public.produtos where lower(descricao) = lower(v_desc) and ativo order by id limit 1;
  if v_id is not null then return v_id; end if;
  select coalesce(max(id), 0) + 1 into v_n from public.produtos;
  loop
    v_cod := 'PRE-' || lpad(v_n::text, 5, '0');
    exit when not exists (select 1 from public.produtos where codigo = v_cod);
    v_n := v_n + 1;
  end loop;
  insert into public.produtos (codigo, descricao, categoria, unidade_estoque, controla_estoque, baixa_producao, baixa_requisicao, observacao, ativo,
                               pre_cadastro, pre_cadastro_por, pre_cadastro_em)
  values (v_cod, v_desc, v_cat, v_un, true, false, true,
          'Pré-cadastro feito no recebimento. O comprador precisa completar (grupo, unidade de compra, mínimo, fornecedor).', true,
          true, auth.uid(), now())
  returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.pre_cadastrar_produto(jsonb) from public, anon;
grant execute on function public.pre_cadastrar_produto(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 3. O COMPRADOR SALVOU O CADASTRO → deixa de ser pré-cadastro
--    (movimento de estoque — saldo/custo — não conta como revisão)
-- ---------------------------------------------------------------------
create or replace function public._revisar_pre_produto()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if old.pre_cadastro and new.pre_cadastro and public.pode('cadastro_produto')
     and new.saldo is not distinct from old.saldo and new.custo_medio is not distinct from old.custo_medio then
    new.pre_cadastro := false; new.revisado_por := auth.uid(); new.revisado_em := now();
  end if;
  return new;
end $$;
revoke execute on function public._revisar_pre_produto() from public, anon, authenticated;
drop trigger if exists revisar_pre_cadastro on public.produtos;
create trigger revisar_pre_cadastro before update on public.produtos for each row execute function public._revisar_pre_produto();

create or replace function public._revisar_pre_fornecedor()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if old.pre_cadastro and new.pre_cadastro and public.pode('cadastro_fornecedor') then
    new.pre_cadastro := false; new.revisado_por := auth.uid(); new.revisado_em := now();
  end if;
  return new;
end $$;
revoke execute on function public._revisar_pre_fornecedor() from public, anon, authenticated;
drop trigger if exists revisar_pre_cadastro on public.fornecedores;
create trigger revisar_pre_cadastro before update on public.fornecedores for each row execute function public._revisar_pre_fornecedor();

-- ---------------------------------------------------------------------
-- 4. RECEBIMENTO SEM PEDIDO: fornecedor e nota fiscal obrigatórios
-- ---------------------------------------------------------------------
create or replace function public._recebimento_sem_pedido_ok()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.pedido_id is null then
    if new.fornecedor_id is null then raise exception 'Escolha o fornecedor (se não estiver cadastrado, toque no + para o pré-cadastro).'; end if;
    if nullif(btrim(coalesce(new.nota_fiscal, '')), '') is null then raise exception 'Informe o número da nota fiscal.'; end if;
  end if;
  if new.nota_fiscal is not null and length(new.nota_fiscal) > 60 then raise exception 'Número da nota fiscal muito longo.'; end if;
  return new;
end $$;
revoke execute on function public._recebimento_sem_pedido_ok() from public, anon, authenticated;
drop trigger if exists sem_pedido_ok on public.recebimentos;
create trigger sem_pedido_ok before insert on public.recebimentos for each row execute function public._recebimento_sem_pedido_ok();

-- ---------------------------------------------------------------------
-- 5. SININHO: o que cada pessoa já viu (avisos só informativos, ex.: "mercadoria recebida")
--    Cada um lê e grava só os próprios registros.
-- ---------------------------------------------------------------------
create table if not exists public.sininho_vistos (
  id         bigint generated always as identity unique,
  usuario_id uuid not null default auth.uid() references auth.users(id),
  chave      text not null check (chave ~ '^[a-z_]{2,20}:[0-9]{1,18}$'),
  visto_em   timestamptz not null default now(),
  primary key (usuario_id, chave)
);
alter table public.sininho_vistos enable row level security;
alter table public.sininho_vistos force row level security;
revoke all on public.sininho_vistos from anon, authenticated;
grant select on public.sininho_vistos to authenticated;
drop policy if exists proprio on public.sininho_vistos;
create policy proprio on public.sininho_vistos for select to authenticated using (usuario_id = auth.uid());

create or replace function public.marcar_vistos(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n int;
begin
  if auth.uid() is null or not public.usuario_ativo() then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p, 'null'::jsonb)) <> 'array' or jsonb_array_length(p) > 300 then raise exception 'Lista inválida.'; end if;
  insert into public.sininho_vistos (usuario_id, chave)
  select auth.uid(), x from jsonb_array_elements_text(p) x where x ~ '^[a-z_]{2,20}:[0-9]{1,18}$'
  on conflict do nothing;
  get diagnostics v_n = row_count;
  delete from public.sininho_vistos where usuario_id = auth.uid() and visto_em < now() - interval '120 days';   -- não acumula
  return v_n;
end $$;
revoke execute on function public.marcar_vistos(jsonb) from public, anon;
grant execute on function public.marcar_vistos(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.11.0', 'Pré-cadastro no recebimento sem pedido (comprador revisa) e sininho por responsável'
where not exists (select 1 from public.versao_banco where versao = '2.11.0');

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Pré-cadastro em produtos e fornecedores' as verificacao,
       case when (select count(*) from information_schema.columns where table_name in ('produtos','fornecedores') and column_name = 'pre_cadastro') = 2
            then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Revisão do comprador ligada', case when (select count(*) from pg_trigger where tgname = 'revisar_pre_cadastro') = 2 then 'OK' else 'ATENÇÃO' end
union all
select 'Sem pedido exige fornecedor e nota', case when exists (select 1 from pg_trigger where tgname = 'sem_pedido_ok') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções novas só para quem tem login',
       case when count(*) = 3 then 'OK' else 'ATENÇÃO' end
  from pg_proc p where p.proname in ('pre_cadastrar_fornecedor','pre_cadastrar_produto','marcar_vistos')
   and not has_function_privilege('anon', p.oid, 'execute') and has_function_privilege('authenticated', p.oid, 'execute')
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Tabelas que o app consegue gravar direto',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
   and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update')
        or has_table_privilege('authenticated', c.oid, 'delete'))
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.11.0') then 'OK (2.11.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.13 · PREFERÊNCIAS DE CADA PESSOA
-- (aplicar DEPOIS da v2.11; pode rodar de novo sem problema; não apaga dados)
--
--  Guarda as escolhas de cada pessoa nas telas (ex.: quais colunas aparecem em cada
--  relatório). Cada um lê e grava SÓ as próprias preferências; nada de dados da empresa.
-- =====================================================================

create table if not exists public.preferencias_usuario (
  id            bigint generated always as identity unique,
  usuario_id    uuid not null default auth.uid() references auth.users(id),
  chave         text not null check (chave ~ '^[a-z0-9_.-]{2,60}$'),
  valor         jsonb not null check (pg_column_size(valor) <= 8000),
  atualizado_em timestamptz not null default now(),
  primary key (usuario_id, chave)
);
alter table public.preferencias_usuario enable row level security;
alter table public.preferencias_usuario force row level security;
revoke all on public.preferencias_usuario from anon, authenticated;
grant select on public.preferencias_usuario to authenticated;
drop policy if exists proprio on public.preferencias_usuario;
create policy proprio on public.preferencias_usuario for select to authenticated using (usuario_id = auth.uid());

-- grava (ou apaga, com valor nulo = "voltar ao padrão") uma preferência da própria pessoa
create or replace function public.salvar_preferencia(p_chave text, p_valor jsonb)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if auth.uid() is null or not public.usuario_ativo() then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  if p_chave is null or p_chave !~ '^[a-z0-9_.-]{2,60}$' then raise exception 'Preferência inválida.'; end if;
  if p_valor is null then
    delete from public.preferencias_usuario where usuario_id = auth.uid() and chave = p_chave;
    return true;
  end if;
  if pg_column_size(p_valor) > 8000 then raise exception 'Preferência grande demais.'; end if;
  if (select count(*) from public.preferencias_usuario where usuario_id = auth.uid()) >= 200
     and not exists (select 1 from public.preferencias_usuario where usuario_id = auth.uid() and chave = p_chave) then
    raise exception 'Preferências demais para este usuário.';
  end if;
  insert into public.preferencias_usuario (usuario_id, chave, valor, atualizado_em)
  values (auth.uid(), p_chave, p_valor, now())
  on conflict (usuario_id, chave) do update set valor = excluded.valor, atualizado_em = now();
  return true;
end $$;
revoke execute on function public.salvar_preferencia(text, jsonb) from public, anon;
grant execute on function public.salvar_preferencia(text, jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.13.0', 'Preferências de cada pessoa (colunas visíveis nos relatórios)'
where not exists (select 1 from public.versao_banco where versao = '2.13.0');

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Tabela de preferências protegida (RLS)' as verificacao,
       case when (select relrowsecurity from pg_class where oid = 'public.preferencias_usuario'::regclass) then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Função nova só para quem tem login',
       case when not has_function_privilege('anon', 'public.salvar_preferencia(text, jsonb)', 'execute')
             and has_function_privilege('authenticated', 'public.salvar_preferencia(text, jsonb)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Tabelas que o app consegue gravar direto',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r'
   and (has_table_privilege('authenticated', c.oid, 'insert') or has_table_privilege('authenticated', c.oid, 'update')
        or has_table_privilege('authenticated', c.oid, 'delete'))
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.13.0') then 'OK (2.13.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.16 · PADRÃO DOS NOMES NOS CADASTROS
-- (aplicar DEPOIS da v2.13; pode rodar de novo sem problema; não apaga dados)
--
--  Todo nome de cadastro fica com a PRIMEIRA LETRA MAIÚSCULA e o resto minúsculo
--  (ex.: "FARINHA DE SOJA" → "Farinha de soja"); espaços repetidos viram um só.
--  Só a RAZÃO SOCIAL (e a UF) ficam TODAS MAIÚSCULAS.
--  Vale para qualquer origem: tela, importação de planilha, pré-cadastro no recebimento.
--  Os nomes que já existem são arrumados agora; cada troca fica na auditoria (com o nome antigo).
-- =====================================================================

-- primeira letra maiúscula, resto minúsculo, sem espaços sobrando.
-- Siglas conhecidas continuam maiúsculas (ex.: PCP, PSS, PVC, UHT, BOPP).
create or replace function public.nome_padrao(t text)
returns text language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  s text; sg text;
begin
  if t is null then return null; end if;
  s := btrim(regexp_replace(t, '\s+', ' ', 'g'));
  if s = '' then return ''; end if;
  s := upper(left(s, 1)) || lower(substr(s, 2));
  foreach sg in array array['PCP', 'PSS', 'PVC', 'UHT', 'BOPP', 'PEAD', 'PEBD', 'CNPJ', 'CPF', 'LTDA', 'EPI'] loop
    s := regexp_replace(s, '\m' || sg || '\M', sg, 'gi');
  end loop;
  return s;
end $$;
-- tudo maiúsculo (razão social, UF)
create or replace function public.nome_maiusculo(t text)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case when t is null then null else upper(btrim(regexp_replace(t, '\s+', ' ', 'g'))) end
$$;
revoke execute on function public.nome_padrao(text) from public, anon, authenticated;
revoke execute on function public.nome_maiusculo(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- gatilhos: arrumam o nome ANTES de gravar (inserir ou alterar)
-- ---------------------------------------------------------------------
create or replace function public._padrao_produto()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.descricao := public.nome_padrao(new.descricao);
  new.grupo := public.nome_padrao(new.grupo);
  new.marca := public.nome_padrao(new.marca);
  return new;
end $$;

create or replace function public._padrao_fornecedor()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_padrao(new.nome);
  new.razao_social := public.nome_maiusculo(new.razao_social);
  new.contato := public.nome_padrao(new.contato);
  new.endereco := public.nome_padrao(new.endereco);
  new.bairro := public.nome_padrao(new.bairro);
  new.cidade := public.nome_padrao(new.cidade);
  new.uf := public.nome_maiusculo(new.uf);
  return new;
end $$;

create or replace function public._padrao_perfil()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_padrao(new.nome);
  new.funcao := public.nome_padrao(new.funcao);
  return new;
end $$;

create or replace function public._padrao_ficha()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_padrao(new.nome);
  new.produto_final := public.nome_padrao(new.produto_final);
  return new;
end $$;

create or replace function public._padrao_unidade()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_padrao(new.nome);
  new.cidade := public.nome_padrao(new.cidade);
  return new;
end $$;

-- operadores (padeiros), locais, linhas de produção e masseiras: só o nome
create or replace function public._padrao_so_nome()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_padrao(new.nome);
  return new;
end $$;

revoke execute on function public._padrao_produto() from public, anon, authenticated;
revoke execute on function public._padrao_fornecedor() from public, anon, authenticated;
revoke execute on function public._padrao_perfil() from public, anon, authenticated;
revoke execute on function public._padrao_ficha() from public, anon, authenticated;
revoke execute on function public._padrao_unidade() from public, anon, authenticated;
revoke execute on function public._padrao_so_nome() from public, anon, authenticated;

drop trigger if exists padronizar_nomes on public.produtos;
create trigger padronizar_nomes before insert or update on public.produtos for each row execute function public._padrao_produto();
drop trigger if exists padronizar_nomes on public.fornecedores;
create trigger padronizar_nomes before insert or update on public.fornecedores for each row execute function public._padrao_fornecedor();
drop trigger if exists padronizar_nomes on public.perfis;
create trigger padronizar_nomes before insert or update on public.perfis for each row execute function public._padrao_perfil();
drop trigger if exists padronizar_nomes on public.fichas_tecnicas;
create trigger padronizar_nomes before insert or update on public.fichas_tecnicas for each row execute function public._padrao_ficha();
drop trigger if exists padronizar_nomes on public.unidades;
create trigger padronizar_nomes before insert or update on public.unidades for each row execute function public._padrao_unidade();
drop trigger if exists padronizar_nomes on public.operadores;
create trigger padronizar_nomes before insert or update on public.operadores for each row execute function public._padrao_so_nome();
drop trigger if exists padronizar_nomes on public.locais;
create trigger padronizar_nomes before insert or update on public.locais for each row execute function public._padrao_so_nome();
drop trigger if exists padronizar_nomes on public.linhas_producao;
create trigger padronizar_nomes before insert or update on public.linhas_producao for each row execute function public._padrao_so_nome();
drop trigger if exists padronizar_nomes on public.maceiras;
create trigger padronizar_nomes before insert or update on public.maceiras for each row execute function public._padrao_so_nome();

-- ---------------------------------------------------------------------
-- arruma os nomes que já existem (só as linhas que mudam; o gatilho faz o trabalho)
-- ---------------------------------------------------------------------
update public.produtos set descricao = descricao
 where descricao is distinct from public.nome_padrao(descricao) or grupo is distinct from public.nome_padrao(grupo)
    or marca is distinct from public.nome_padrao(marca);
update public.fornecedores set nome = nome
 where nome is distinct from public.nome_padrao(nome) or razao_social is distinct from public.nome_maiusculo(razao_social)
    or contato is distinct from public.nome_padrao(contato) or endereco is distinct from public.nome_padrao(endereco)
    or bairro is distinct from public.nome_padrao(bairro) or cidade is distinct from public.nome_padrao(cidade)
    or uf is distinct from public.nome_maiusculo(uf);
update public.perfis set nome = nome
 where nome is distinct from public.nome_padrao(nome) or funcao is distinct from public.nome_padrao(funcao);
update public.fichas_tecnicas set nome = nome
 where nome is distinct from public.nome_padrao(nome) or produto_final is distinct from public.nome_padrao(produto_final);
update public.unidades set nome = nome
 where nome is distinct from public.nome_padrao(nome) or cidade is distinct from public.nome_padrao(cidade);
update public.operadores set nome = nome where nome is distinct from public.nome_padrao(nome);
update public.locais set nome = nome where nome is distinct from public.nome_padrao(nome);
update public.linhas_producao set nome = nome where nome is distinct from public.nome_padrao(nome);
update public.maceiras set nome = nome where nome is distinct from public.nome_padrao(nome);

insert into public.versao_banco (versao, descricao)
values ('2.16.0', 'Padrão dos nomes nos cadastros (1ª letra maiúscula; razão social toda maiúscula)')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Nomes fora do padrão (todos os cadastros)' as verificacao,
       case when n = 0 then 'OK (nenhum)' else 'ATENÇÃO: ' || n end as resultado
  from (select (select count(*) from public.produtos where descricao is distinct from public.nome_padrao(descricao) or grupo is distinct from public.nome_padrao(grupo) or marca is distinct from public.nome_padrao(marca))
             + (select count(*) from public.fornecedores where nome is distinct from public.nome_padrao(nome) or razao_social is distinct from public.nome_maiusculo(razao_social) or cidade is distinct from public.nome_padrao(cidade))
             + (select count(*) from public.perfis where nome is distinct from public.nome_padrao(nome) or funcao is distinct from public.nome_padrao(funcao))
             + (select count(*) from public.fichas_tecnicas where nome is distinct from public.nome_padrao(nome))
             + (select count(*) from public.operadores where nome is distinct from public.nome_padrao(nome))
             + (select count(*) from public.locais where nome is distinct from public.nome_padrao(nome))
             + (select count(*) from public.maceiras where nome is distinct from public.nome_padrao(nome)) as n) x
union all
select 'Gatilhos de padrão nos 9 cadastros',
       case when count(*) = 9 then 'OK (9)' else 'ATENÇÃO: ' || count(*) end
  from pg_trigger where tgname = 'padronizar_nomes' and not tgisinternal
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.16.0') then 'OK (2.16.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.17 · CIDADES E PESSOAS COM CADA PALAVRA MAIÚSCULA
-- (aplicar DEPOIS da v2.16; pode rodar de novo sem problema; não apaga dados)
--
--  Cidades, bairros, endereços, nomes de pessoas (usuários, padeiros, contato) e nome fantasia do
--  fornecedor: PRIMEIRA LETRA DE CADA PALAVRA maiúscula; palavras de ligação (de, da, do, das, dos, e,
--  com, para, em) ficam minúsculas, menos quando começam o nome.
--    ex.: "RIBEIRÃO PRETO" → "Ribeirão Preto" · "maria da silva" → "Maria da Silva"
--  Produtos, funções, locais, fichas etc. continuam com só a 1ª letra maiúscula (v2.16).
--  Razão social e UF continuam TODAS MAIÚSCULAS. Cada troca fica na auditoria.
-- =====================================================================

create or replace function public.nome_titulo(t text)
returns text language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare
  partes text[]; p text; i int; r text := ''; sg text;
  ligacao constant text[] := array['de', 'da', 'do', 'das', 'dos', 'e', 'com', 'para', 'em', 'na', 'no', 'nas', 'nos', 'a', 'o', 'c/', 'p/'];
begin
  if t is null then return null; end if;
  t := btrim(regexp_replace(t, '\s+', ' ', 'g'));
  if t = '' then return ''; end if;
  partes := string_to_array(lower(t), ' ');
  for i in 1 .. array_length(partes, 1) loop
    p := partes[i];
    if i > 1 and p = any (ligacao) then
      r := r || ' ' || p;
    else
      r := r || case when i > 1 then ' ' else '' end || upper(left(p, 1)) || substr(p, 2);
    end if;
  end loop;
  foreach sg in array array['PCP', 'PSS', 'PVC', 'UHT', 'BOPP', 'PEAD', 'PEBD', 'CNPJ', 'CPF', 'LTDA', 'EPI'] loop
    r := regexp_replace(r, '\m' || sg || '\M', sg, 'gi');
  end loop;
  return r;
end $$;
revoke execute on function public.nome_titulo(text) from public, anon, authenticated;

create or replace function public._padrao_fornecedor()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_titulo(new.nome);
  new.razao_social := public.nome_maiusculo(new.razao_social);
  new.contato := public.nome_titulo(new.contato);
  new.endereco := public.nome_titulo(new.endereco);
  new.bairro := public.nome_titulo(new.bairro);
  new.cidade := public.nome_titulo(new.cidade);
  new.uf := public.nome_maiusculo(new.uf);
  return new;
end $$;

create or replace function public._padrao_perfil()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_titulo(new.nome);        -- pessoa
  new.funcao := public.nome_padrao(new.funcao);     -- função: só a 1ª letra
  return new;
end $$;

create or replace function public._padrao_unidade()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_padrao(new.nome);
  new.cidade := public.nome_titulo(new.cidade);
  return new;
end $$;

-- padeiros/operadores: nome de pessoa
create or replace function public._padrao_pessoa()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_titulo(new.nome);
  return new;
end $$;
revoke execute on function public._padrao_fornecedor() from public, anon, authenticated;
revoke execute on function public._padrao_perfil() from public, anon, authenticated;
revoke execute on function public._padrao_unidade() from public, anon, authenticated;
revoke execute on function public._padrao_pessoa() from public, anon, authenticated;

drop trigger if exists padronizar_nomes on public.operadores;
create trigger padronizar_nomes before insert or update on public.operadores for each row execute function public._padrao_pessoa();

-- arruma os que já existem (só as linhas que mudam)
update public.fornecedores set nome = nome
 where nome is distinct from public.nome_titulo(nome) or contato is distinct from public.nome_titulo(contato)
    or endereco is distinct from public.nome_titulo(endereco) or bairro is distinct from public.nome_titulo(bairro)
    or cidade is distinct from public.nome_titulo(cidade);
update public.perfis set nome = nome where nome is distinct from public.nome_titulo(nome);
update public.unidades set cidade = cidade where cidade is distinct from public.nome_titulo(cidade);
update public.operadores set nome = nome where nome is distinct from public.nome_titulo(nome);

insert into public.versao_banco (versao, descricao)
values ('2.17.0', 'Cidades, endereços e nomes de pessoas/fornecedores com cada palavra maiúscula')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Cidades e nomes de pessoas fora do padrão' as verificacao,
       case when n = 0 then 'OK (nenhum)' else 'ATENÇÃO: ' || n end as resultado
  from (select (select count(*) from public.fornecedores where nome is distinct from public.nome_titulo(nome) or cidade is distinct from public.nome_titulo(cidade))
             + (select count(*) from public.perfis where nome is distinct from public.nome_titulo(nome) or funcao is distinct from public.nome_padrao(funcao))
             + (select count(*) from public.operadores where nome is distinct from public.nome_titulo(nome))
             + (select count(*) from public.produtos where descricao is distinct from public.nome_padrao(descricao)) as n) x
union all
select 'Teste: ribeirão preto / maria da silva',
       case when public.nome_titulo('RIBEIRÃO PRETO') = 'Ribeirão Preto' and public.nome_titulo('maria DA silva') = 'Maria da Silva'
                 and public.nome_titulo('são pedro do turvo') = 'São Pedro do Turvo' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.17.0') then 'OK (2.17.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.18 · PRAZO PARA CORRIGIR LANÇAMENTOS
-- (aplicar DEPOIS da v2.17; pode rodar de novo sem problema; não apaga dados)
--
--  Correção de lançamento (Kardex / Saídas):
--   · ADMINISTRADOR: a qualquer momento (como antes).
--   · Almoxarifado e quem fez o lançamento: só no MESMO DIA (até 23h59, horário de Brasília).
--   · Depois do prazo: aviso "Prazo para correção encerrado" e o acerto é feito por INVENTÁRIO.
-- =====================================================================

create or replace function public.corrigir_movimento(p_id bigint, p_quantidade_correta numeric,
                                                     p_unidade text, p_motivo text)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare o public.movimentos; v_prod public.produtos; v_efetiva numeric; v_nova numeric; v_delta numeric;
        v_custo numeric; v_novo bigint; v_proprio boolean; v_mesmo_dia boolean;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if nullif(btrim(p_motivo), '') is null then raise exception 'Informe o motivo da correção.'; end if;
  select * into o from public.movimentos where id = p_id;
  if not found then raise exception 'Lançamento não encontrado.'; end if;
  if o.tipo = 'correcao' then raise exception 'Corrija o lançamento original, não a correção.'; end if;
  if o.tipo in ('transferencia','entrada_producao') or o.batelada_id is not null then
    raise exception 'Este lançamento é automático (transferência ou produção): corrija pela própria tela de origem.';
  end if;

  -- REGRA DE PRAZO (v2.18): só o ADMINISTRADOR corrige a qualquer momento. Os demais (almoxarifado e quem lançou)
  -- só no MESMO DIA do lançamento (horário de Brasília): é para erro de digitação com a nota na mão.
  -- Depois disso, a diferença se acerta por INVENTÁRIO (contagem), nunca por correção.
  v_mesmo_dia := (o.data_hora at time zone 'America/Sao_Paulo')::date = public._hoje();
  v_proprio := o.usuario_id = auth.uid()
               and o.tipo in ('entrada','saida_receita','saida_avulsa','saida_almox','consumo');
  if o.tipo in ('implantacao','inventario') then
    if not ('admin' = any(public.meus_papeis())) then
      raise exception 'Só o administrador corrige implantação de saldo e inventário.' using errcode = '42501';
    end if;
  elsif not ('admin' = any(public.meus_papeis())) then
    if not (public.pode('corrigir') or v_proprio) then
      raise exception 'Sem permissão: você só pode corrigir os seus próprios lançamentos do dia.' using errcode = '42501';
    end if;
    if not v_mesmo_dia then
      raise exception 'Prazo para correção encerrado. Este lançamento é de % e só podia ser corrigido no mesmo dia. Para acertar o estoque agora, faça um acerto de inventário (Estoque › Inventário). Dúvidas? Fale com o administrador do sistema.',
        to_char(o.data_hora at time zone 'America/Sao_Paulo', 'DD/MM/YYYY') using errcode = '42501';
    end if;
  end if;

  if p_quantidade_correta is null or p_quantidade_correta < 0 then
    raise exception 'Informe a quantidade correta (zero se o lançamento não deveria existir).';
  end if;
  select * into v_prod from public.produtos where id = o.produto_id;
  select o.quantidade + coalesce(sum(c.quantidade), 0) into v_efetiva
    from public.movimentos c where c.corrige_id = o.id;
  v_nova := sign(o.quantidade) * p_quantidade_correta * public._fator(o.produto_id, p_unidade);
  v_delta := round(v_nova - v_efetiva, 4);
  if v_delta = 0 then raise exception 'A quantidade informada é igual à atual; nada a corrigir.'; end if;

  v_custo := case when o.quantidade > 0 then o.custo_unitario end;
  v_novo := public._movimentar(o.produto_id, 'correcao', v_delta, v_custo,
    jsonb_build_object('corrige_id', o.id, 'motivo', btrim(p_motivo), 'local_id', o.local_id,
      'observacao', format('Corrige lançamento #%s: de %s para %s %s', o.id,
                           public._fmt(abs(v_efetiva)), public._fmt(abs(v_nova)), public._un(v_prod.unidade_estoque, abs(v_nova)))));

  if o.pedido_item_id is not null then
    update public.pedido_itens set qtd_recebida_base = greatest(qtd_recebida_base + v_delta, 0)
     where id = o.pedido_item_id;
    perform public._atualizar_status_pedido((select pedido_id from public.pedido_itens where id = o.pedido_item_id));
  end if;
  return v_novo;
end $$;
revoke execute on function public.corrigir_movimento(bigint, numeric, text, text) from public, anon;
grant execute on function public.corrigir_movimento(bigint, numeric, text, text) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.18.0', 'Prazo para corrigir lançamentos: só no mesmo dia (administrador a qualquer momento)')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Correção com prazo do mesmo dia' as verificacao,
       case when position('Prazo para correção encerrado' in pg_get_functiondef('public.corrigir_movimento(bigint, numeric, text, text)'::regprocedure)) > 0
            then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Correção só para quem tem login',
       case when not has_function_privilege('anon', 'public.corrigir_movimento(bigint, numeric, text, text)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.18.0') then 'OK (2.18.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.19 · PRAZO DE 1 HORA PARA CORRIGIR CONSUMO
-- (aplicar DEPOIS da v2.18; pode rodar de novo sem problema; não apaga dados)
--
--  · Consumo (no setor e pela receita da pesagem): correção só até 1 HORA depois do lançamento.
--  · Entradas, saídas avulsas e do almoxarifado: só no MESMO DIA (como na v2.18).
--  · Administrador: a qualquer momento.
--  · Transferência: nunca se corrige. Antes de recebida, cancela-se na tela Transferências (volta para a
--    origem); depois de recebida e conferida, não muda mais (mensagem explica isso).
-- =====================================================================

create or replace function public.corrigir_movimento(p_id bigint, p_quantidade_correta numeric,
                                                     p_unidade text, p_motivo text)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare o public.movimentos; v_prod public.produtos; v_efetiva numeric; v_nova numeric; v_delta numeric;
        v_custo numeric; v_novo bigint; v_proprio boolean; v_mesmo_dia boolean;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if nullif(btrim(p_motivo), '') is null then raise exception 'Informe o motivo da correção.'; end if;
  select * into o from public.movimentos where id = p_id;
  if not found then raise exception 'Lançamento não encontrado.'; end if;
  if o.tipo = 'correcao' then raise exception 'Corrija o lançamento original, não a correção.'; end if;
  if o.tipo in ('transferencia','entrada_producao') or o.batelada_id is not null then
    if o.tipo = 'transferencia' then
      raise exception 'Transferência não se corrige. Se o destino ainda não recebeu, cancele na tela Transferências (a mercadoria volta para a origem). Depois de recebida e conferida pelo destino, ela não pode mais ser alterada: diferenças se acertam por inventário.';
    end if;
    raise exception 'Este lançamento é automático da produção: corrija pela própria tela de origem.';
  end if;

  -- REGRA DE PRAZO (v2.18/v2.19): só o ADMINISTRADOR corrige a qualquer momento. Os demais (almoxarifado e quem lançou):
  -- CONSUMO até 1 hora depois do lançamento; os outros só no MESMO DIA (horário de Brasília).
  -- Depois disso, a diferença se acerta por INVENTÁRIO (contagem), nunca por correção.
  v_mesmo_dia := (o.data_hora at time zone 'America/Sao_Paulo')::date = public._hoje();
  v_proprio := o.usuario_id = auth.uid()
               and o.tipo in ('entrada','saida_receita','saida_avulsa','saida_almox','consumo');
  if o.tipo in ('implantacao','inventario') then
    if not ('admin' = any(public.meus_papeis())) then
      raise exception 'Só o administrador corrige implantação de saldo e inventário.' using errcode = '42501';
    end if;
  elsif not ('admin' = any(public.meus_papeis())) then
    if not (public.pode('corrigir') or v_proprio) then
      raise exception 'Sem permissão: você só pode corrigir os seus próprios lançamentos do dia.' using errcode = '42501';
    end if;
    -- consumo (no setor e pela receita da pesagem): só até 1 HORA depois do lançamento
    if o.tipo in ('consumo','saida_receita') and now() - o.data_hora > interval '1 hour' then
      raise exception 'Prazo para correção encerrado. Consumo só pode ser corrigido em até 1 hora depois do lançamento (este foi em %). Para acertar o estoque agora, faça um acerto de inventário (Estoque › Inventário). Dúvidas? Fale com o administrador do sistema.',
        to_char(o.data_hora at time zone 'America/Sao_Paulo', 'DD/MM/YYYY "às" HH24:MI') using errcode = '42501';
    end if;
    if not v_mesmo_dia then
      raise exception 'Prazo para correção encerrado. Este lançamento é de % e só podia ser corrigido no mesmo dia. Para acertar o estoque agora, faça um acerto de inventário (Estoque › Inventário). Dúvidas? Fale com o administrador do sistema.',
        to_char(o.data_hora at time zone 'America/Sao_Paulo', 'DD/MM/YYYY') using errcode = '42501';
    end if;
  end if;

  if p_quantidade_correta is null or p_quantidade_correta < 0 then
    raise exception 'Informe a quantidade correta (zero se o lançamento não deveria existir).';
  end if;
  select * into v_prod from public.produtos where id = o.produto_id;
  select o.quantidade + coalesce(sum(c.quantidade), 0) into v_efetiva
    from public.movimentos c where c.corrige_id = o.id;
  v_nova := sign(o.quantidade) * p_quantidade_correta * public._fator(o.produto_id, p_unidade);
  v_delta := round(v_nova - v_efetiva, 4);
  if v_delta = 0 then raise exception 'A quantidade informada é igual à atual; nada a corrigir.'; end if;

  v_custo := case when o.quantidade > 0 then o.custo_unitario end;
  v_novo := public._movimentar(o.produto_id, 'correcao', v_delta, v_custo,
    jsonb_build_object('corrige_id', o.id, 'motivo', btrim(p_motivo), 'local_id', o.local_id,
      'observacao', format('Corrige lançamento #%s: de %s para %s %s', o.id,
                           public._fmt(abs(v_efetiva)), public._fmt(abs(v_nova)), public._un(v_prod.unidade_estoque, abs(v_nova)))));

  if o.pedido_item_id is not null then
    update public.pedido_itens set qtd_recebida_base = greatest(qtd_recebida_base + v_delta, 0)
     where id = o.pedido_item_id;
    perform public._atualizar_status_pedido((select pedido_id from public.pedido_itens where id = o.pedido_item_id));
  end if;
  return v_novo;
end $$;

revoke execute on function public.corrigir_movimento(bigint, numeric, text, text) from public, anon;
grant execute on function public.corrigir_movimento(bigint, numeric, text, text) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.19.0', 'Prazo de 1 hora para corrigir consumo; mensagem clara para transferência')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Consumo com prazo de 1 hora' as verificacao,
       case when position('em até 1 hora' in pg_get_functiondef('public.corrigir_movimento(bigint, numeric, text, text)'::regprocedure)) > 0
            then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Transferência recebida não cancela',
       case when position('não pode ser cancelada' in pg_get_functiondef('public.cancelar_transferencia(bigint, text)'::regprocedure)) > 0
            then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.19.0') then 'OK (2.19.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.20 · MÓDULO MANUTENÇÃO DE VEÍCULOS (FROTA)
-- (aplicar DEPOIS da v2.19; pode rodar de novo sem problema; não apaga dados)
--
--  · Papel novo "frota" (Manutenção de veículos). Por enquanto: administrador + quem tiver esse papel.
--  · Cadastro de veículos, tipos de manutenção (etiquetas), correção de placas digitadas erradas.
--  · Uma nota pode ser DIVIDIDA entre veículos (parte de cada um, com as próprias etiquetas).
--  · Despesas de manutenção vindas do contas a pagar (CSV hoje; banco da empresa depois), com
--    importação INCREMENTAL: o apontamento (etiquetas, observação, km) fica na NOTA e nunca se perde.
--  · Sem dados da empresa neste arquivo: placas e despesas entram pelo próprio sistema.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PAPEL "frota" e PERMISSÃO
-- ---------------------------------------------------------------------
alter table public.perfis drop constraint if exists perfis_papeis_check;
alter table public.perfis add constraint perfis_papeis_check check (papeis <@ array['admin','comprador','almoxarifado','recebimento',
  'pesagem','engenharia','diretoria','financeiro','faturamento','padeiro','gestor_producao','frota']::text[]);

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
    else array[]::text[] end)::text[], false)
$$;

-- ---------------------------------------------------------------------
-- 2. TABELAS PRÓPRIAS DO MÓDULO
-- ---------------------------------------------------------------------
-- placa só com letras e números, maiúscula (ex.: "bsz-2g54" → "BSZ2G54")
create or replace function public.frota_placa(t text)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select upper(regexp_replace(coalesce(t, ''), '[^A-Za-z0-9]', '', 'g'))
$$;
revoke execute on function public.frota_placa(text) from public, anon, authenticated;

create table if not exists public.frota_veiculos (
  id               bigint generated always as identity primary key,
  placa            text not null unique check (placa ~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$'),
  marca            text check (length(marca) <= 60),
  modelo           text check (length(modelo) <= 80),
  categoria        text not null default 'Caminhão' check (length(categoria) between 1 and 40),
  ano_fabricacao   int check (ano_fabricacao between 1950 and 2100),
  ano_modelo       int check (ano_modelo between 1950 and 2101),
  situacao         text not null default 'ativo' check (situacao in ('ativo','parado','vendido')),
  uso              text not null default 'empresa' check (uso in ('empresa','particular')),
  responsavel      text check (length(responsavel) <= 80),
  combustivel      text check (length(combustivel) <= 30),
  pneus_qtd        int check (pneus_qtd between 0 and 40),
  pneus_medida     text check (length(pneus_medida) <= 40),
  consumo_km_l     numeric(6,2) check (consumo_km_l > 0 and consumo_km_l < 100),
  hodometro_atual  numeric(10,0) check (hodometro_atual >= 0),
  hodometro_em     date,
  preventiva_km    int check (preventiva_km > 0),
  preventiva_dias  int check (preventiva_dias > 0),
  licenciamento_venc date,
  seguro_venc      date,
  renavam          text check (length(renavam) <= 20),
  chassi           text check (length(chassi) <= 30),
  valor_aquisicao  numeric(14,2) check (valor_aquisicao >= 0),
  observacao       text check (length(observacao) <= 1000),
  criado_em        timestamptz not null default now(),
  criado_por       uuid default auth.uid()
);

-- etiquetas (tipos de manutenção)
create table if not exists public.frota_tags (
  id     bigint generated always as identity primary key,
  nome   text not null check (length(btrim(nome)) between 2 and 40),
  ativo  boolean not null default true,
  ordem  int not null default 100
);
create unique index if not exists frota_tags_nome on public.frota_tags (lower(nome));

-- placa digitada errada no financeiro → veículo certo (vale para sempre)
create table if not exists public.frota_placa_apelidos (
  placa       text primary key check (placa ~ '^[A-Z0-9]{3,10}$'),
  veiculo_id  bigint not null references public.frota_veiculos(id),
  criado_em   timestamptz not null default now(),
  criado_por  uuid default auth.uid()
);

-- cada importação (CSV hoje; consulta ao banco da empresa depois)
create table if not exists public.frota_importacoes (
  id            bigint generated always as identity primary key,
  criado_em     timestamptz not null default now(),
  criado_por    uuid default auth.uid(),
  origem        text not null default 'csv' check (origem in ('csv','banco')),
  arquivo       text check (length(arquivo) <= 200),
  desde         date not null,
  linhas        int not null default 0,
  novas         int not null default 0,
  alteradas     int not null default 0,
  removidas     int not null default 0
);

-- SERVIÇO = uma nota de um fornecedor para um veículo. É AQUI que ficam as etiquetas e observações,
-- separadas das linhas do financeiro: nova importação, pagamento ou parcela nunca apagam o apontamento.
create table if not exists public.frota_servicos (
  id                 bigint generated always as identity primary key,
  fornecedor_codigo  text not null check (length(fornecedor_codigo) <= 30),
  titulo             text not null check (length(titulo) <= 40),
  placa_arquivo      text not null default '' check (length(placa_arquivo) <= 12),
  veiculo_id         bigint references public.frota_veiculos(id),        -- achado pela placa (automático)
  veiculo_manual_id  bigint references public.frota_veiculos(id),        -- escolhido à mão (vale mais)
  tags               bigint[] not null default '{}',
  observacao         text check (length(observacao) <= 1000),
  hodometro          numeric(10,0) check (hodometro >= 0),
  apontado_por       uuid,
  apontado_em        timestamptz,
  ativo              boolean not null default true,                         -- falso = nota sumiu do financeiro
  criado_em          timestamptz not null default now(),
  unique (fornecedor_codigo, titulo, placa_arquivo)
);

-- LINHAS do contas a pagar (uma por parcela e conta). Substituídas a cada importação do ano.
create table if not exists public.frota_lancamentos (
  id                bigint generated always as identity primary key,
  chave             text not null unique,
  servico_id        bigint not null references public.frota_servicos(id),
  fornecedor_codigo text, fornecedor_nome text, cnpj text,
  titulo            text, parcela text,
  emissao           date, entrada date not null, vencimento date, pagamento date,
  valor_titulo      numeric(14,2), juros numeric(14,2), desconto numeric(14,2), valor_pago numeric(14,2),
  centro_custo      text, conta text not null, valor numeric(14,2) not null,
  observacao        text, status text, placa_original text, tipo_documento text,
  assinatura        text not null,
  importacao_id     bigint references public.frota_importacoes(id),
  removido_em       timestamptz,
  atualizado_em     timestamptz not null default now()
);
create index if not exists frota_lanc_servico on public.frota_lancamentos (servico_id);

-- DIVISÃO de uma nota entre veículos (ex.: o mecânico fez 2 caminhões e mandou uma nota só).
-- A parte de cada veículo extra fica aqui; o que sobra da nota continua no veículo da placa original.
-- Ligada ao SERVIÇO: nova importação não apaga.
create table if not exists public.frota_rateios (
  id          bigint generated always as identity primary key,
  servico_id  bigint not null references public.frota_servicos(id),
  veiculo_id  bigint not null references public.frota_veiculos(id),
  valor       numeric(14,2) not null check (valor > 0),
  tags        bigint[] not null check (cardinality(tags) > 0),
  observacao  text check (length(observacao) <= 1000),
  criado_em   timestamptz not null default now(),
  criado_por  uuid default auth.uid()
);
create index if not exists frota_rateios_servico on public.frota_rateios (servico_id);
create index if not exists frota_lanc_entrada on public.frota_lancamentos (entrada);

-- segurança: só quem tem acesso à frota lê; ninguém grava direto (só pelas funções abaixo)
do $$
declare t text;
begin
  foreach t in array array['frota_veiculos','frota_tags','frota_placa_apelidos','frota_importacoes','frota_servicos','frota_lancamentos','frota_rateios'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists le_frota on public.%I', t);
    execute format('create policy le_frota on public.%I for select to authenticated using (public.pode(''frota''))', t);
  end loop;
end $$;

-- auditoria (o que as pessoas alteram); as linhas do financeiro têm o registro de cada importação
drop trigger if exists aud on public.frota_veiculos;
create trigger aud after insert or update or delete on public.frota_veiculos for each row execute function public.auditar();
drop trigger if exists aud on public.frota_tags;
create trigger aud after insert or update or delete on public.frota_tags for each row execute function public.auditar();
drop trigger if exists aud on public.frota_placa_apelidos;
create trigger aud after insert or update or delete on public.frota_placa_apelidos for each row execute function public.auditar();
drop trigger if exists aud on public.frota_rateios;
create trigger aud after insert or update or delete on public.frota_rateios for each row execute function public.auditar();
drop trigger if exists aud on public.frota_servicos;
create trigger aud after insert or update or delete on public.frota_servicos for each row execute function public.auditar();
-- nada se apaga: veículo e serviço só mudam de situação
drop trigger if exists sem_exclusao on public.frota_veiculos;
create trigger sem_exclusao before delete on public.frota_veiculos for each row execute function public.bloquear_exclusao();
drop trigger if exists sem_exclusao on public.frota_servicos;
create trigger sem_exclusao before delete on public.frota_servicos for each row execute function public.bloquear_exclusao();

-- etiquetas iniciais
insert into public.frota_tags (nome, ordem)
select x.nome, x.ordem from (values ('Motor', 1), ('Elétrica', 2), ('Freios', 3), ('Suspensão', 4), ('Câmbio e embreagem', 5),
  ('Pneus', 6), ('Arrefecimento (radiador)', 7), ('Injeção e combustível', 8), ('Óleo e filtros (revisão)', 9), ('Direção', 10),
  ('Carroceria e baú', 11), ('Funilaria e pintura', 12), ('Ar-condicionado', 13), ('Escapamento', 14), ('Outros', 99)) as x(nome, ordem)
where not exists (select 1 from public.frota_tags t where lower(t.nome) = lower(x.nome));

-- ---------------------------------------------------------------------
-- 3. QUAL VEÍCULO É DE CADA NOTA: escolhido à mão > placa do cadastro > placa corrigida (apelido)
--    placa vazia ou 9999999 = despesa geral da frota
-- ---------------------------------------------------------------------
create or replace function public._frota_resolver()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.frota_servicos s
     set veiculo_id = r.vid
    from (select s2.id, coalesce((select v.id from public.frota_veiculos v where v.placa = s2.placa_arquivo),
                                (select a.veiculo_id from public.frota_placa_apelidos a where a.placa = s2.placa_arquivo)) as vid
            from public.frota_servicos s2) r
   where r.id = s.id and s.veiculo_id is distinct from r.vid;
end $$;
revoke execute on function public._frota_resolver() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4. CADASTROS (veículo, etiqueta, correção de placa)
-- ---------------------------------------------------------------------
create or replace function public.frota_salvar_veiculo(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := nullif(p->>'id', '')::bigint; v_placa text := public.frota_placa(p->>'placa');
        n numeric;
begin
  perform public._exigir('frota');
  if v_placa !~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$' then
    raise exception 'Placa inválida: "%". Use 3 letras e 4 caracteres (ex.: ABC1234 ou ABC1D23).', coalesce(p->>'placa', '');
  end if;
  if exists (select 1 from public.frota_veiculos where placa = v_placa and id is distinct from v_id) then
    raise exception 'Já existe um veículo com a placa %.', v_placa;
  end if;
  if exists (select 1 from public.frota_placa_apelidos where placa = v_placa) then
    delete from public.frota_placa_apelidos where placa = v_placa;   -- a placa passou a existir de verdade
  end if;
  if v_id is null then
    insert into public.frota_veiculos (placa, categoria) values (v_placa, coalesce(public._texto(p, 'categoria'), 'Caminhão')) returning id into v_id;
  elsif not exists (select 1 from public.frota_veiculos where id = v_id) then
    raise exception 'Veículo não encontrado.';
  end if;
  update public.frota_veiculos set
    placa = v_placa,
    marca = public.nome_titulo(public._texto(p, 'marca')),
    modelo = public.nome_maiusculo(public._texto(p, 'modelo')),
    categoria = coalesce(public._texto(p, 'categoria'), categoria),
    ano_fabricacao = nullif(p->>'ano_fabricacao', '')::int, ano_modelo = nullif(p->>'ano_modelo', '')::int,
    situacao = coalesce(nullif(p->>'situacao', ''), situacao), uso = coalesce(nullif(p->>'uso', ''), uso),
    responsavel = public.nome_titulo(public._texto(p, 'responsavel')), combustivel = public.nome_padrao(public._texto(p, 'combustivel')),
    pneus_qtd = nullif(p->>'pneus_qtd', '')::int, pneus_medida = public.nome_maiusculo(public._texto(p, 'pneus_medida')),
    consumo_km_l = nullif(p->>'consumo_km_l', '')::numeric,
    hodometro_atual = nullif(p->>'hodometro_atual', '')::numeric, hodometro_em = nullif(p->>'hodometro_em', '')::date,
    preventiva_km = nullif(p->>'preventiva_km', '')::int, preventiva_dias = nullif(p->>'preventiva_dias', '')::int,
    licenciamento_venc = nullif(p->>'licenciamento_venc', '')::date, seguro_venc = nullif(p->>'seguro_venc', '')::date,
    renavam = public.frota_placa(public._texto(p, 'renavam')), chassi = public.frota_placa(public._texto(p, 'chassi')),
    valor_aquisicao = nullif(p->>'valor_aquisicao', '')::numeric, observacao = public._texto(p, 'observacao')
  where id = v_id;
  perform public._frota_resolver();
  return v_id;
end $$;

create or replace function public.frota_salvar_tag(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := nullif(p->>'id', '')::bigint; v_nome text := btrim(coalesce(p->>'nome', ''));
begin
  perform public._exigir('frota');
  if length(v_nome) < 2 or length(v_nome) > 40 then raise exception 'Nome do tipo de manutenção: de 2 a 40 letras.'; end if;
  v_nome := upper(left(v_nome, 1)) || substr(v_nome, 2);
  if exists (select 1 from public.frota_tags where lower(nome) = lower(v_nome) and id is distinct from v_id) then
    raise exception 'Já existe o tipo "%".', v_nome;
  end if;
  if v_id is null then
    insert into public.frota_tags (nome, ordem) values (v_nome, coalesce(nullif(p->>'ordem', '')::int, 50)) returning id into v_id;
  else
    update public.frota_tags set nome = v_nome, ativo = coalesce((p->>'ativo')::boolean, ativo), ordem = coalesce(nullif(p->>'ordem', '')::int, ordem)
     where id = v_id;
    if not found then raise exception 'Tipo não encontrado.'; end if;
  end if;
  return v_id;
end $$;

-- "BSZ2654 é a BSZ2G54": vale para esta e para as próximas notas com a placa errada
create or replace function public.frota_corrigir_placa(p_placa text, p_veiculo_id bigint)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_placa text := public.frota_placa(p_placa);
begin
  perform public._exigir('frota');
  if v_placa in ('', '9999999') or length(v_placa) > 10 then raise exception 'Placa inválida.'; end if;
  if exists (select 1 from public.frota_veiculos where placa = v_placa) then
    raise exception 'A placa % já está cadastrada: não precisa corrigir.', v_placa;
  end if;
  if not exists (select 1 from public.frota_veiculos where id = p_veiculo_id) then raise exception 'Escolha o veículo certo.'; end if;
  insert into public.frota_placa_apelidos (placa, veiculo_id) values (v_placa, p_veiculo_id)
  on conflict (placa) do update set veiculo_id = excluded.veiculo_id, criado_em = now(), criado_por = auth.uid();
  perform public._frota_resolver();
end $$;

-- ---------------------------------------------------------------------
-- 5. APONTAR: etiquetas (pelo menos 1), observação, km e, se precisar, o veículo certo da nota
-- ---------------------------------------------------------------------
create or replace function public.frota_apontar(p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p->>'servico_id')::bigint; v_tags bigint[]; v_veic bigint := nullif(p->>'veiculo_id', '')::bigint;
        v_total numeric; v_soma numeric := 0; pt jsonb; v_ptags bigint[]; v_pveic bigint; v_pval numeric;
begin
  perform public._exigir('frota');
  if not exists (select 1 from public.frota_servicos where id = v_id) then raise exception 'Nota não encontrada.'; end if;
  select coalesce(array_agg(distinct x::bigint), '{}') into v_tags from jsonb_array_elements_text(coalesce(p->'tags', '[]'::jsonb)) x;
  if cardinality(v_tags) = 0 then raise exception 'Marque pelo menos um tipo de manutenção.'; end if;
  if exists (select 1 from unnest(v_tags) t where not exists (select 1 from public.frota_tags g where g.id = t and g.ativo)) then
    raise exception 'Tipo de manutenção inválido ou desativado.';
  end if;
  if v_veic is not null and not exists (select 1 from public.frota_veiculos where id = v_veic) then raise exception 'Veículo não encontrado.'; end if;
  -- DIVISÃO entre veículos (p.partes): substitui as partes anteriores desta nota
  if p ? 'partes' then
    if jsonb_typeof(p->'partes') <> 'array' or jsonb_array_length(p->'partes') > 20 then raise exception 'Divisão inválida (máximo 20 veículos).'; end if;
    select coalesce(sum(valor), 0) into v_total from public.frota_lancamentos where servico_id = v_id and removido_em is null;
    delete from public.frota_rateios where servico_id = v_id;
    for pt in select * from jsonb_array_elements(p->'partes') loop
      v_pveic := nullif(pt->>'veiculo_id', '')::bigint; v_pval := round(nullif(pt->>'valor', '')::numeric, 2);
      if v_pveic is null or not exists (select 1 from public.frota_veiculos where id = v_pveic) then raise exception 'Escolha o veículo de cada parte da divisão.'; end if;
      if v_pval is null or v_pval <= 0 then raise exception 'Informe o valor de cada parte da divisão.'; end if;
      select coalesce(array_agg(distinct x::bigint), '{}') into v_ptags from jsonb_array_elements_text(coalesce(pt->'tags', '[]'::jsonb)) x;
      if cardinality(v_ptags) = 0 then raise exception 'Marque o tipo de manutenção de cada veículo da divisão.'; end if;
      if exists (select 1 from unnest(v_ptags) t where not exists (select 1 from public.frota_tags g where g.id = t and g.ativo)) then
        raise exception 'Tipo de manutenção inválido ou desativado.';
      end if;
      v_soma := v_soma + v_pval;
      insert into public.frota_rateios (servico_id, veiculo_id, valor, tags, observacao) values (v_id, v_pveic, v_pval, v_ptags, public._texto(pt, 'observacao'));
    end loop;
    if v_soma > v_total then raise exception 'A divisão (R$ %) passa do valor da nota (R$ %).', translate(to_char(v_soma, 'FM999G999G990D00'), ',.', '.,'), translate(to_char(v_total, 'FM999G999G990D00'), ',.', '.,'); end if;
  end if;
  update public.frota_servicos set tags = v_tags, observacao = public._texto(p, 'observacao'),
         hodometro = nullif(p->>'hodometro', '')::numeric,
         veiculo_manual_id = case when p ? 'veiculo_id' then v_veic else veiculo_manual_id end,
         apontado_por = auth.uid(), apontado_em = now()
   where id = v_id;
  -- km informado mais recente atualiza o hodômetro do veículo
  if nullif(p->>'hodometro', '') is not null then
    update public.frota_veiculos v set hodometro_atual = (p->>'hodometro')::numeric, hodometro_em = current_date
      from public.frota_servicos s
     where s.id = v_id and v.id = coalesce(s.veiculo_manual_id, s.veiculo_id)
       and (v.hodometro_atual is null or v.hodometro_atual <= (p->>'hodometro')::numeric);
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 6. IMPORTAÇÃO INCREMENTAL (CSV hoje; consulta ao banco da empresa depois: mesma porta de entrada)
--    p = { arquivo, origem, simular, linhas: [{fornecedor_codigo, fornecedor_nome, cnpj, titulo, parcela, emissao,
--          entrada, vencimento, pagamento, valor_titulo, juros, desconto, valor_pago, centro_custo, conta, valor,
--          observacao, status, placa, tipo_documento}] }
--    O arquivo traz o ANO inteiro: o que está nele é a verdade do financeiro a partir de 1º de janeiro desse ano.
--      · linha nova → entra · linha diferente → atualiza · linha que sumiu → sai dos totais (removido_em)
--    Etiquetas/observações ficam no SERVIÇO (nota × veículo) e nunca são apagadas.
-- ---------------------------------------------------------------------
create or replace function public.frota_importar(p jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_desde date; v_novas int; v_alt int; v_rem int; v_imp bigint; v_n int; v_placas jsonb; v_serv_novos int;
begin
  perform public._exigir('importacao');   -- importar despesas: só o ADMINISTRADOR
  if jsonb_typeof(p->'linhas') <> 'array' then raise exception 'Arquivo sem linhas.'; end if;
  if jsonb_array_length(p->'linhas') > 50000 then raise exception 'Arquivo grande demais (máximo 50.000 linhas de manutenção).'; end if;

  create temp table if not exists _frota_imp (
    seq int, fornecedor_codigo text, fornecedor_nome text, cnpj text, titulo text, parcela text,
    emissao date, entrada date, vencimento date, pagamento date, valor_titulo numeric, juros numeric, desconto numeric, valor_pago numeric,
    centro_custo text, conta text, valor numeric, observacao text, status text, placa_original text, placa text, tipo_documento text,
    chave text, assinatura text) on commit drop;
  truncate _frota_imp;
  insert into _frota_imp (seq, fornecedor_codigo, fornecedor_nome, cnpj, titulo, parcela, emissao, entrada, vencimento, pagamento,
                          valor_titulo, juros, desconto, valor_pago, centro_custo, conta, valor, observacao, status, placa_original, placa, tipo_documento)
  select x.ord, left(btrim(x.l->>'fornecedor_codigo'), 30), left(btrim(x.l->>'fornecedor_nome'), 120), left(btrim(x.l->>'cnpj'), 20),
         left(btrim(x.l->>'titulo'), 40), left(btrim(coalesce(x.l->>'parcela', '')), 10),
         nullif(x.l->>'emissao', '')::date, nullif(x.l->>'entrada', '')::date, nullif(x.l->>'vencimento', '')::date, nullif(x.l->>'pagamento', '')::date,
         nullif(x.l->>'valor_titulo', '')::numeric, nullif(x.l->>'juros', '')::numeric, nullif(x.l->>'desconto', '')::numeric, nullif(x.l->>'valor_pago', '')::numeric,
         left(btrim(x.l->>'centro_custo'), 80), left(btrim(x.l->>'conta'), 80), round(nullif(x.l->>'valor', '')::numeric, 2),
         left(btrim(x.l->>'observacao'), 500), left(btrim(x.l->>'status'), 5), left(btrim(coalesce(x.l->>'placa', '')), 20),
         left(public.frota_placa(x.l->>'placa'), 12), left(btrim(x.l->>'tipo_documento'), 40)
    from jsonb_array_elements(p->'linhas') with ordinality as x(l, ord);
  delete from _frota_imp where entrada is null or coalesce(fornecedor_codigo, '') = '' or coalesce(titulo, '') = '' or valor is null or coalesce(conta, '') = '';
  select count(*) into v_n from _frota_imp;
  if v_n = 0 then raise exception 'Nenhuma linha de manutenção de veículos no arquivo (contas: manutenção corretiva, preventiva e pneus).'; end if;
  if (select min(entrada) from _frota_imp) < date '2020-01-01' then raise exception 'Data de entrada muito antiga no arquivo: confira o arquivo.'; end if;

  -- chave de cada linha: fornecedor + título + parcela + conta + placa (+ nº de ordem se repetir no arquivo)
  update _frota_imp i set chave = k.chave
    from (select seq, concat_ws('|', fornecedor_codigo, titulo, parcela, conta, placa,
                 row_number() over (partition by fornecedor_codigo, titulo, parcela, conta, placa order by seq)) as chave from _frota_imp) k
   where k.seq = i.seq;
  update _frota_imp set assinatura = md5(concat_ws('|', fornecedor_nome, cnpj, emissao, entrada, vencimento, pagamento, valor_titulo, juros, desconto,
                                                   valor_pago, centro_custo, valor, observacao, status, placa_original, tipo_documento))
   where true;   -- o Supabase recusa UPDATE sem WHERE (proteção contra alterar a tabela inteira sem querer)
  v_desde := date_trunc('year', (select min(entrada) from _frota_imp))::date;

  select count(*) into v_novas from _frota_imp i where not exists (select 1 from public.frota_lancamentos l where l.chave = i.chave);
  select count(*) into v_alt from _frota_imp i join public.frota_lancamentos l on l.chave = i.chave
   where l.assinatura <> i.assinatura or l.removido_em is not null;
  select count(*) into v_rem from public.frota_lancamentos l
   where l.entrada >= v_desde and l.removido_em is null and not exists (select 1 from _frota_imp i where i.chave = l.chave);
  select count(distinct (fornecedor_codigo, titulo, placa)) into v_serv_novos from _frota_imp i
   where not exists (select 1 from public.frota_servicos s where s.fornecedor_codigo = i.fornecedor_codigo and s.titulo = i.titulo and s.placa_arquivo = i.placa);
  -- placas que ninguém reconhece (nem cadastro nem correção)
  select coalesce(jsonb_agg(jsonb_build_object('placa', placa, 'linhas', n, 'valor', v) order by v desc), '[]') into v_placas
    from (select placa, count(*) n, sum(valor) v from _frota_imp i
           where placa not in ('', '9999999')
             and not exists (select 1 from public.frota_veiculos f where f.placa = i.placa)
             and not exists (select 1 from public.frota_placa_apelidos a where a.placa = i.placa)
           group by placa) z;

  if coalesce((p->>'simular')::boolean, false) then
    return jsonb_build_object('simulado', true, 'desde', v_desde, 'linhas', v_n, 'novas', v_novas, 'alteradas', v_alt, 'removidas', v_rem,
      'notas_novas', v_serv_novos, 'placas_desconhecidas', v_placas, 'valor_total', (select sum(valor) from _frota_imp),
      'ate', (select max(entrada) from _frota_imp));
  end if;

  insert into public.frota_importacoes (origem, arquivo, desde, linhas, novas, alteradas, removidas)
  values (coalesce(nullif(p->>'origem', ''), 'csv'), left(p->>'arquivo', 200), v_desde, v_n, v_novas, v_alt, v_rem) returning id into v_imp;

  insert into public.frota_servicos (fornecedor_codigo, titulo, placa_arquivo)
  select distinct fornecedor_codigo, titulo, placa from _frota_imp
  on conflict (fornecedor_codigo, titulo, placa_arquivo) do nothing;

  insert into public.frota_lancamentos as l (chave, servico_id, fornecedor_codigo, fornecedor_nome, cnpj, titulo, parcela, emissao, entrada, vencimento,
         pagamento, valor_titulo, juros, desconto, valor_pago, centro_custo, conta, valor, observacao, status, placa_original, tipo_documento,
         assinatura, importacao_id, removido_em, atualizado_em)
  select i.chave, s.id, i.fornecedor_codigo, i.fornecedor_nome, i.cnpj, i.titulo, i.parcela, i.emissao, i.entrada, i.vencimento,
         i.pagamento, i.valor_titulo, i.juros, i.desconto, i.valor_pago, i.centro_custo, i.conta, i.valor, i.observacao, i.status, i.placa_original,
         i.tipo_documento, i.assinatura, v_imp, null, now()
    from _frota_imp i join public.frota_servicos s on s.fornecedor_codigo = i.fornecedor_codigo and s.titulo = i.titulo and s.placa_arquivo = i.placa
  on conflict (chave) do update set servico_id = excluded.servico_id, fornecedor_nome = excluded.fornecedor_nome, cnpj = excluded.cnpj,
         emissao = excluded.emissao, entrada = excluded.entrada, vencimento = excluded.vencimento, pagamento = excluded.pagamento,
         valor_titulo = excluded.valor_titulo, juros = excluded.juros, desconto = excluded.desconto, valor_pago = excluded.valor_pago,
         centro_custo = excluded.centro_custo, valor = excluded.valor, observacao = excluded.observacao, status = excluded.status,
         placa_original = excluded.placa_original, tipo_documento = excluded.tipo_documento, assinatura = excluded.assinatura,
         importacao_id = excluded.importacao_id, removido_em = null, atualizado_em = now()
   where l.assinatura is distinct from excluded.assinatura or l.removido_em is not null;

  update public.frota_lancamentos l set removido_em = now(), importacao_id = v_imp
   where l.entrada >= v_desde and l.removido_em is null and not exists (select 1 from _frota_imp i where i.chave = l.chave);

  update public.frota_servicos s set ativo = exists (select 1 from public.frota_lancamentos l where l.servico_id = s.id and l.removido_em is null)
   where s.ativo is distinct from exists (select 1 from public.frota_lancamentos l where l.servico_id = s.id and l.removido_em is null);

  -- o financeiro corrigiu a placa da nota: o apontamento antigo (etiquetas) passa para a nota com a placa nova
  update public.frota_servicos novo set tags = velho.tags, observacao = velho.observacao, hodometro = velho.hodometro,
         veiculo_manual_id = coalesce(novo.veiculo_manual_id, velho.veiculo_manual_id), apontado_por = velho.apontado_por, apontado_em = velho.apontado_em
    from public.frota_servicos velho
   where novo.ativo and cardinality(novo.tags) = 0 and not velho.ativo and cardinality(velho.tags) > 0
     and velho.fornecedor_codigo = novo.fornecedor_codigo and velho.titulo = novo.titulo and velho.id <> novo.id;
  update public.frota_rateios r set servico_id = novo.id
    from public.frota_servicos velho, public.frota_servicos novo
   where r.servico_id = velho.id and not velho.ativo and novo.ativo and novo.id <> velho.id
     and velho.fornecedor_codigo = novo.fornecedor_codigo and velho.titulo = novo.titulo
     and not exists (select 1 from public.frota_rateios r2 where r2.servico_id = novo.id);

  perform public._frota_resolver();
  return jsonb_build_object('importacao_id', v_imp, 'desde', v_desde, 'linhas', v_n, 'novas', v_novas, 'alteradas', v_alt, 'removidas', v_rem,
    'notas_novas', v_serv_novos, 'placas_desconhecidas', v_placas);
end $$;


-- apontar VÁRIAS notas de uma vez (mesmas etiquetas): para pôr em dia o que já existia
create or replace function public.frota_apontar_varios(p jsonb)
returns int language plpgsql security definer set search_path = public, pg_temp as $$
declare v_ids bigint[]; v_tags bigint[]; v_n int;
begin
  perform public._exigir('frota');
  select coalesce(array_agg(distinct x::bigint), '{}') into v_ids from jsonb_array_elements_text(coalesce(p->'ids', '[]'::jsonb)) x;
  select coalesce(array_agg(distinct x::bigint), '{}') into v_tags from jsonb_array_elements_text(coalesce(p->'tags', '[]'::jsonb)) x;
  if cardinality(v_ids) = 0 then raise exception 'Escolha as notas.'; end if;
  if cardinality(v_ids) > 500 then raise exception 'No máximo 500 notas de uma vez.'; end if;
  if cardinality(v_tags) = 0 then raise exception 'Marque pelo menos um tipo de manutenção.'; end if;
  if exists (select 1 from unnest(v_tags) t where not exists (select 1 from public.frota_tags g where g.id = t and g.ativo)) then
    raise exception 'Tipo de manutenção inválido ou desativado.';
  end if;
  update public.frota_servicos set tags = v_tags, observacao = coalesce(public._texto(p, 'observacao'), observacao),
         apontado_por = auth.uid(), apontado_em = now()
   where id = any(v_ids);
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- sininho: quantas notas esperam apontamento e quantas placas esperam cadastro/correção (só para quem tem a frota)
create or replace function public.frota_pendencias()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.pode('frota') then return null; end if;
  return jsonb_build_object(
    'apontar', (select count(*) from public.frota_servicos where ativo and cardinality(tags) = 0),
    'placas', (select count(distinct placa_arquivo) from public.frota_servicos
                where ativo and placa_arquivo not in ('', '9999999') and veiculo_id is null and veiculo_manual_id is null),
    'ultima_importacao', (select max(criado_em) from public.frota_importacoes));
end $$;

do $$
declare f text;
begin
  foreach f in array array['frota_salvar_veiculo(jsonb)', 'frota_salvar_tag(jsonb)', 'frota_corrigir_placa(text, bigint)',
                           'frota_apontar(jsonb)', 'frota_apontar_varios(jsonb)', 'frota_importar(jsonb)', 'frota_pendencias()'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;


insert into public.versao_banco (versao, descricao)
values ('2.20.0', 'Módulo Manutenção de veículos: cadastro, importação incremental, apontamento por etiquetas')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Tabelas da frota protegidas (RLS)' as verificacao,
       case when count(*) = 7 then 'OK (7)' else 'ATENÇÃO: ' || count(*) end as resultado
  from pg_class where relname in ('frota_veiculos','frota_tags','frota_placa_apelidos','frota_importacoes','frota_servicos','frota_lancamentos','frota_rateios')
   and relrowsecurity and relforcerowsecurity
union all
select 'Ninguém grava direto nas tabelas da frota',
       case when count(*) = 0 then 'OK' else 'ATENÇÃO: ' || string_agg(relname, ', ') end
  from pg_class where relname like 'frota\_%' and relkind = 'r'
   and (has_table_privilege('authenticated', oid, 'insert') or has_table_privilege('authenticated', oid, 'update') or has_table_privilege('authenticated', oid, 'delete'))
union all
select 'Papel "frota" aceito nos usuários',
       case when pg_get_constraintdef((select oid from pg_constraint where conname = 'perfis_papeis_check')) like '%frota%' then 'OK' else 'ATENÇÃO' end
union all
select 'Etiquetas iniciais', case when (select count(*) from public.frota_tags) >= 15 then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.20.0') then 'OK (2.20.0)' else 'ATENÇÃO' end;

-- ---------------------------------------------------------------------
-- SEMENTE DEMO DA FROTA (só no modo demonstração; placas e notas FICTÍCIAS)
-- ---------------------------------------------------------------------
do $$
declare v record; i int; s bigint; d date; g text; n int := 0; val numeric; forn text[] := array['Oficina Diesel Norte', 'Auto Peças Centro', 'Retífica Modelo', 'Pneus Bom Caminho', 'Elétrica Rodovia'];
begin
  if exists (select 1 from public.frota_veiculos) then return; end if;
  insert into public.frota_veiculos (placa, marca, modelo, categoria, ano_fabricacao, situacao, uso, pneus_qtd, pneus_medida, preventiva_dias, hodometro_atual, hodometro_em, licenciamento_venc) values
    ('DMO1A11', 'Iveco', 'DAILY 35-150 CS', 'Caminhão', 2019, 'ativo', 'empresa', 6, '215/75 R17,5', 90, 182300, current_date - 20, current_date + 20),
    ('DMO1A12', 'Iveco', 'DAILY 35-150 CS', 'Caminhão', 2019, 'ativo', 'empresa', 6, '215/75 R17,5', 90, 201500, current_date - 15, current_date + 200),
    ('DMO2B21', 'Iveco', 'TECTOR 9-190', 'Caminhão 3/4', 2021, 'ativo', 'empresa', 6, '235/75 R17,5', 120, 140200, current_date - 10, current_date + 90),
    ('DMO2B22', 'Mercedes Benz', 'ACCELO 1117', 'Caminhão 3/4', 2022, 'ativo', 'empresa', 6, '235/75 R17,5', 120, 98000, current_date - 30, current_date - 5),
    ('DMO3C31', 'Iveco', 'S-WAY 480 6X2', 'Cavalo mecânico', 2023, 'ativo', 'empresa', 10, '295/80 R22,5', 60, 250000, current_date - 5, current_date + 300),
    ('DMO4D41', 'Volkswagen', 'POLO TRACK MA', 'Carro', 2024, 'ativo', 'empresa', 4, '185/65 R15', 180, 32000, current_date - 40, current_date + 150),
    ('DMO4D42', 'Fiat', 'UNO MILLE ECONOMY', 'Carro', 2012, 'parado', 'empresa', 4, '175/70 R13', 180, 210000, current_date - 90, null),
    ('DMO5E51', 'Toyota', 'HILUX SW4', 'Picape', 2020, 'ativo', 'empresa', 4, '265/65 R17', 180, 88000, current_date - 60, current_date + 60);
  insert into public.frota_placa_apelidos (placa, veiculo_id) select 'DMO1411', id from public.frota_veiculos where placa = 'DMO1A11';
  insert into public.frota_importacoes (arquivo, desde, linhas, novas) values ('demonstracao.csv', date_trunc('year', current_date)::date, 0, 0);
  for v in select * from (values ('DMO1A11'), ('DMO1A12'), ('DMO2B21'), ('DMO2B22'), ('DMO3C31'), ('DMO4D41'), ('DMO4D42'), ('DMO5E51'), ('DMO1411'), ('XYZ9Z99'), ('9999999'), ('')) x(placa) loop
    for i in 1 .. (case when v.placa in ('DMO3C31', 'DMO1A11') then 9 when v.placa in ('XYZ9Z99', 'DMO1411') then 2 else 5 end) loop
      n := n + 1;
      d := (date_trunc('year', current_date) + ((n * 37) % greatest(1, (current_date - date_trunc('year', current_date)::date))) * interval '1 day')::date;
      g := (array['MANUTENÇÃO CORRETIVA', 'MANUTENÇÃO PREVENTIVA', 'PNEUS - COMPRA E MANUTENÇÃO', 'MANUTENÇÃO CORRETIVA'])[1 + n % 4];
      val := round((300 + (n * 977) % 9000)::numeric, 2);
      insert into public.frota_servicos (fornecedor_codigo, titulo, placa_arquivo, tags, observacao, apontado_em)
      values ('D' || (1 + n % 5), (5000 + n)::text, v.placa,
              case when n % 3 = 0 then '{}'::bigint[] else array[(select id from public.frota_tags order by ordem offset (n % 9) limit 1)] end,
              case when n % 4 = 1 then 'Serviço de demonstração' end, case when n % 3 = 0 then null else now() end)
      returning id into s;
      insert into public.frota_lancamentos (chave, servico_id, fornecedor_codigo, fornecedor_nome, titulo, parcela, emissao, entrada, vencimento, pagamento,
             valor_titulo, valor_pago, centro_custo, conta, valor, observacao, status, placa_original, tipo_documento, assinatura, importacao_id)
      select concat_ws('|', 'D' || (1 + n % 5), 5000 + n, p, g, v.placa, 1), s, 'D' || (1 + n % 5), forn[1 + n % 5], (5000 + n)::text, p, d, d, d + (30 * k), case when d + (30 * k) < current_date then d + (30 * k) end,
             round(val / 2, 2), case when d + (30 * k) < current_date then round(val / 2, 2) end, 'VEICULOS', g, round(val / 2, 2),
             'REF. NF ' || (5000 + n) || ' - SERVIÇO DE DEMONSTRAÇÃO - PLACA ' || v.placa, 'A', v.placa, 'BOLETO BANCARIO', md5(n::text || p), 1
        from (values ('A', 1), ('B', 2)) z(p, k);
    end loop;
  end loop;
  update public.frota_servicos s set veiculo_id = coalesce((select f.id from public.frota_veiculos f where f.placa = s.placa_arquivo), (select a.veiculo_id from public.frota_placa_apelidos a where a.placa = s.placa_arquivo));
  update public.frota_servicos set apontado_por = (select user_id from public.perfis where 'admin' = any(papeis) limit 1) where apontado_em is not null;
end $$;
-- demo: uma nota dividida entre 2 veículos (a oficina mandou nota única)
do $$
declare s bigint;
begin
  if exists (select 1 from public.frota_rateios) then return; end if;
  select id into s from public.frota_servicos where placa_arquivo = 'DMO3C31' and cardinality(tags) > 0 order by id limit 1;
  if s is null then return; end if;
  insert into public.frota_rateios (servico_id, veiculo_id, valor, tags, observacao)
  select s, v.id, round((select sum(valor) from public.frota_lancamentos where servico_id = s) / 3, 2), array[(select id from public.frota_tags where nome = 'Suspensão')], 'Mesma oficina, nota única'
    from public.frota_veiculos v where v.placa = 'DMO2B21';
end $$;


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.21 · CORREÇÃO DA IMPORTAÇÃO DA FROTA
-- (aplicar DEPOIS da v2.20; pode rodar de novo sem problema; não apaga dados)
--
--  O Supabase recusa "UPDATE sem WHERE" (proteção). A importação tinha um desses numa tabela temporária
--  e parava com "UPDATE requires a WHERE clause". Esta versão só troca a função de importação.
-- =====================================================================

create or replace function public.frota_importar(p jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_desde date; v_novas int; v_alt int; v_rem int; v_imp bigint; v_n int; v_placas jsonb; v_serv_novos int;
begin
  perform public._exigir('importacao');   -- importar despesas: só o ADMINISTRADOR
  if jsonb_typeof(p->'linhas') <> 'array' then raise exception 'Arquivo sem linhas.'; end if;
  if jsonb_array_length(p->'linhas') > 50000 then raise exception 'Arquivo grande demais (máximo 50.000 linhas de manutenção).'; end if;

  create temp table if not exists _frota_imp (
    seq int, fornecedor_codigo text, fornecedor_nome text, cnpj text, titulo text, parcela text,
    emissao date, entrada date, vencimento date, pagamento date, valor_titulo numeric, juros numeric, desconto numeric, valor_pago numeric,
    centro_custo text, conta text, valor numeric, observacao text, status text, placa_original text, placa text, tipo_documento text,
    chave text, assinatura text) on commit drop;
  truncate _frota_imp;
  insert into _frota_imp (seq, fornecedor_codigo, fornecedor_nome, cnpj, titulo, parcela, emissao, entrada, vencimento, pagamento,
                          valor_titulo, juros, desconto, valor_pago, centro_custo, conta, valor, observacao, status, placa_original, placa, tipo_documento)
  select x.ord, left(btrim(x.l->>'fornecedor_codigo'), 30), left(btrim(x.l->>'fornecedor_nome'), 120), left(btrim(x.l->>'cnpj'), 20),
         left(btrim(x.l->>'titulo'), 40), left(btrim(coalesce(x.l->>'parcela', '')), 10),
         nullif(x.l->>'emissao', '')::date, nullif(x.l->>'entrada', '')::date, nullif(x.l->>'vencimento', '')::date, nullif(x.l->>'pagamento', '')::date,
         nullif(x.l->>'valor_titulo', '')::numeric, nullif(x.l->>'juros', '')::numeric, nullif(x.l->>'desconto', '')::numeric, nullif(x.l->>'valor_pago', '')::numeric,
         left(btrim(x.l->>'centro_custo'), 80), left(btrim(x.l->>'conta'), 80), round(nullif(x.l->>'valor', '')::numeric, 2),
         left(btrim(x.l->>'observacao'), 500), left(btrim(x.l->>'status'), 5), left(btrim(coalesce(x.l->>'placa', '')), 20),
         left(public.frota_placa(x.l->>'placa'), 12), left(btrim(x.l->>'tipo_documento'), 40)
    from jsonb_array_elements(p->'linhas') with ordinality as x(l, ord);
  delete from _frota_imp where entrada is null or coalesce(fornecedor_codigo, '') = '' or coalesce(titulo, '') = '' or valor is null or coalesce(conta, '') = '';
  select count(*) into v_n from _frota_imp;
  if v_n = 0 then raise exception 'Nenhuma linha de manutenção de veículos no arquivo (contas: manutenção corretiva, preventiva e pneus).'; end if;
  if (select min(entrada) from _frota_imp) < date '2020-01-01' then raise exception 'Data de entrada muito antiga no arquivo: confira o arquivo.'; end if;

  -- chave de cada linha: fornecedor + título + parcela + conta + placa (+ nº de ordem se repetir no arquivo)
  update _frota_imp i set chave = k.chave
    from (select seq, concat_ws('|', fornecedor_codigo, titulo, parcela, conta, placa,
                 row_number() over (partition by fornecedor_codigo, titulo, parcela, conta, placa order by seq)) as chave from _frota_imp) k
   where k.seq = i.seq;
  update _frota_imp set assinatura = md5(concat_ws('|', fornecedor_nome, cnpj, emissao, entrada, vencimento, pagamento, valor_titulo, juros, desconto,
                                                   valor_pago, centro_custo, valor, observacao, status, placa_original, tipo_documento))
   where true;   -- o Supabase recusa UPDATE sem WHERE (proteção contra alterar a tabela inteira sem querer)
  v_desde := date_trunc('year', (select min(entrada) from _frota_imp))::date;

  select count(*) into v_novas from _frota_imp i where not exists (select 1 from public.frota_lancamentos l where l.chave = i.chave);
  select count(*) into v_alt from _frota_imp i join public.frota_lancamentos l on l.chave = i.chave
   where l.assinatura <> i.assinatura or l.removido_em is not null;
  select count(*) into v_rem from public.frota_lancamentos l
   where l.entrada >= v_desde and l.removido_em is null and not exists (select 1 from _frota_imp i where i.chave = l.chave);
  select count(distinct (fornecedor_codigo, titulo, placa)) into v_serv_novos from _frota_imp i
   where not exists (select 1 from public.frota_servicos s where s.fornecedor_codigo = i.fornecedor_codigo and s.titulo = i.titulo and s.placa_arquivo = i.placa);
  -- placas que ninguém reconhece (nem cadastro nem correção)
  select coalesce(jsonb_agg(jsonb_build_object('placa', placa, 'linhas', n, 'valor', v) order by v desc), '[]') into v_placas
    from (select placa, count(*) n, sum(valor) v from _frota_imp i
           where placa not in ('', '9999999')
             and not exists (select 1 from public.frota_veiculos f where f.placa = i.placa)
             and not exists (select 1 from public.frota_placa_apelidos a where a.placa = i.placa)
           group by placa) z;

  if coalesce((p->>'simular')::boolean, false) then
    return jsonb_build_object('simulado', true, 'desde', v_desde, 'linhas', v_n, 'novas', v_novas, 'alteradas', v_alt, 'removidas', v_rem,
      'notas_novas', v_serv_novos, 'placas_desconhecidas', v_placas, 'valor_total', (select sum(valor) from _frota_imp),
      'ate', (select max(entrada) from _frota_imp));
  end if;

  insert into public.frota_importacoes (origem, arquivo, desde, linhas, novas, alteradas, removidas)
  values (coalesce(nullif(p->>'origem', ''), 'csv'), left(p->>'arquivo', 200), v_desde, v_n, v_novas, v_alt, v_rem) returning id into v_imp;

  insert into public.frota_servicos (fornecedor_codigo, titulo, placa_arquivo)
  select distinct fornecedor_codigo, titulo, placa from _frota_imp
  on conflict (fornecedor_codigo, titulo, placa_arquivo) do nothing;

  insert into public.frota_lancamentos as l (chave, servico_id, fornecedor_codigo, fornecedor_nome, cnpj, titulo, parcela, emissao, entrada, vencimento,
         pagamento, valor_titulo, juros, desconto, valor_pago, centro_custo, conta, valor, observacao, status, placa_original, tipo_documento,
         assinatura, importacao_id, removido_em, atualizado_em)
  select i.chave, s.id, i.fornecedor_codigo, i.fornecedor_nome, i.cnpj, i.titulo, i.parcela, i.emissao, i.entrada, i.vencimento,
         i.pagamento, i.valor_titulo, i.juros, i.desconto, i.valor_pago, i.centro_custo, i.conta, i.valor, i.observacao, i.status, i.placa_original,
         i.tipo_documento, i.assinatura, v_imp, null, now()
    from _frota_imp i join public.frota_servicos s on s.fornecedor_codigo = i.fornecedor_codigo and s.titulo = i.titulo and s.placa_arquivo = i.placa
  on conflict (chave) do update set servico_id = excluded.servico_id, fornecedor_nome = excluded.fornecedor_nome, cnpj = excluded.cnpj,
         emissao = excluded.emissao, entrada = excluded.entrada, vencimento = excluded.vencimento, pagamento = excluded.pagamento,
         valor_titulo = excluded.valor_titulo, juros = excluded.juros, desconto = excluded.desconto, valor_pago = excluded.valor_pago,
         centro_custo = excluded.centro_custo, valor = excluded.valor, observacao = excluded.observacao, status = excluded.status,
         placa_original = excluded.placa_original, tipo_documento = excluded.tipo_documento, assinatura = excluded.assinatura,
         importacao_id = excluded.importacao_id, removido_em = null, atualizado_em = now()
   where l.assinatura is distinct from excluded.assinatura or l.removido_em is not null;

  update public.frota_lancamentos l set removido_em = now(), importacao_id = v_imp
   where l.entrada >= v_desde and l.removido_em is null and not exists (select 1 from _frota_imp i where i.chave = l.chave);

  update public.frota_servicos s set ativo = exists (select 1 from public.frota_lancamentos l where l.servico_id = s.id and l.removido_em is null)
   where s.ativo is distinct from exists (select 1 from public.frota_lancamentos l where l.servico_id = s.id and l.removido_em is null);

  -- o financeiro corrigiu a placa da nota: o apontamento antigo (etiquetas) passa para a nota com a placa nova
  update public.frota_servicos novo set tags = velho.tags, observacao = velho.observacao, hodometro = velho.hodometro,
         veiculo_manual_id = coalesce(novo.veiculo_manual_id, velho.veiculo_manual_id), apontado_por = velho.apontado_por, apontado_em = velho.apontado_em
    from public.frota_servicos velho
   where novo.ativo and cardinality(novo.tags) = 0 and not velho.ativo and cardinality(velho.tags) > 0
     and velho.fornecedor_codigo = novo.fornecedor_codigo and velho.titulo = novo.titulo and velho.id <> novo.id;
  update public.frota_rateios r set servico_id = novo.id
    from public.frota_servicos velho, public.frota_servicos novo
   where r.servico_id = velho.id and not velho.ativo and novo.ativo and novo.id <> velho.id
     and velho.fornecedor_codigo = novo.fornecedor_codigo and velho.titulo = novo.titulo
     and not exists (select 1 from public.frota_rateios r2 where r2.servico_id = novo.id);

  perform public._frota_resolver();
  return jsonb_build_object('importacao_id', v_imp, 'desde', v_desde, 'linhas', v_n, 'novas', v_novas, 'alteradas', v_alt, 'removidas', v_rem,
    'notas_novas', v_serv_novos, 'placas_desconhecidas', v_placas);
end $$;
revoke execute on function public.frota_importar(jsonb) from public, anon;
grant execute on function public.frota_importar(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.21.0', 'Correção da importação da frota (UPDATE com WHERE)')
on conflict (versao) do nothing;

-- CONFERÊNCIA (todas as linhas devem dizer OK)
select 'Importação da frota corrigida' as verificacao,
       case when position('where true' in pg_get_functiondef('public.frota_importar(jsonb)'::regprocedure)) > 0 then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Importação só para quem tem login',
       case when not has_function_privilege('anon', 'public.frota_importar(jsonb)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.21.0') then 'OK (2.21.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Compras & Estoque PSS · ATUALIZAÇÃO DO BANCO v2.23 · FROTA: DATA DE INÍCIO E PROTEÇÃO CONTRA LIMPEZA
-- (aplicar DEPOIS da v2.21; pode rodar de novo sem problema; não apaga dados)
--
--  1. DATA DE INÍCIO DO APONTAMENTO (parâmetro frota_inicio_apontamento = 2026-11-01):
--     só notas com data de entrada a partir dela pedem apontamento (tipo de manutenção) e
--     só as placas dessas notas aparecem em "Placas a resolver". As anteriores ficam carregadas
--     para os painéis (placa desconhecida antiga = despesa geral).
--  2. OS DADOS DA FROTA NUNCA ENTRAM NA LIMPEZA DOS DADOS DE TESTE (decisão do dono, 24/11/2026):
--     as tabelas frota_* não podem ser esvaziadas (TRUNCATE) e as linhas do financeiro, as
--     importações e os tipos de manutenção não podem ser apagados. Cada tabela leva esse aviso.
-- =====================================================================

insert into public.parametros (chave, valor, descricao)
values ('frota_inicio_apontamento', '2026-11-01',
        'Manutenção de veículos: só notas com data de entrada a partir desta data pedem apontamento e resolução de placa (AAAA-MM-DD).')
on conflict (chave) do nothing;

-- pendências da frota respeitam a data de início
create or replace function public.frota_pendencias()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_ini date := coalesce((select nullif(valor, '')::date from public.parametros where chave = 'frota_inicio_apontamento'), date '2026-11-01');
begin
  if not public.pode('frota') then return null; end if;
  return jsonb_build_object(
    'inicio', v_ini,
    'apontar', (select count(*) from public.frota_servicos s where s.ativo and cardinality(s.tags) = 0
                  and (select min(l.entrada) from public.frota_lancamentos l where l.servico_id = s.id and l.removido_em is null) >= v_ini),
    'placas', (select count(distinct s.placa_arquivo) from public.frota_servicos s
                where s.ativo and s.placa_arquivo not in ('', '9999999') and s.veiculo_id is null and s.veiculo_manual_id is null
                  and (select min(l.entrada) from public.frota_lancamentos l where l.servico_id = s.id and l.removido_em is null) >= v_ini),
    'ultima_importacao', (select max(criado_em) from public.frota_importacoes));
end $$;
revoke execute on function public.frota_pendencias() from public, anon;
grant execute on function public.frota_pendencias() to authenticated;

-- ---------------------------------------------------------------------
-- PROTEÇÃO: limpeza de dados de teste NÃO apaga a frota
-- ---------------------------------------------------------------------
create or replace function public._frota_nao_apagar()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  raise exception 'Dados da MANUTENÇÃO DE VEÍCULOS (frota) não podem ser apagados: a limpeza dos dados de teste NÃO inclui a frota (decisão do dono, 24/11/2026). Tabela: %', tg_table_name
    using errcode = '42501';
end $$;
revoke execute on function public._frota_nao_apagar() from public, anon, authenticated;

do $$
declare t text;
begin
  -- ninguém esvazia as tabelas da frota
  foreach t in array array['frota_veiculos','frota_tags','frota_placa_apelidos','frota_importacoes','frota_servicos','frota_lancamentos','frota_rateios'] loop
    execute format('drop trigger if exists frota_sem_truncate on public.%I', t);
    execute format('create trigger frota_sem_truncate before truncate on public.%I for each statement execute function public._frota_nao_apagar()', t);
    execute format('comment on table public.%I is %L', t,
      'MANUTENÇÃO DE VEÍCULOS (frota). NÃO APAGAR na limpeza dos dados de teste: estes dados são reais e ficam (decisão do dono, 24/11/2026).');
  end loop;
  -- linhas do financeiro, importações e tipos não se apagam (veículo e serviço já eram protegidos)
  foreach t in array array['frota_lancamentos','frota_importacoes','frota_tags'] loop
    execute format('drop trigger if exists frota_sem_exclusao on public.%I', t);
    execute format('create trigger frota_sem_exclusao before delete on public.%I for each row execute function public._frota_nao_apagar()', t);
  end loop;
end $$;

insert into public.versao_banco (versao, descricao)
values ('2.23.0', 'Frota: data de início do apontamento (01/11/2026) e proteção dos dados da frota na limpeza de testes')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Data de início do apontamento' as verificacao,
       coalesce('OK (' || (select valor from public.parametros where chave = 'frota_inicio_apontamento') || ')', 'ATENÇÃO') as resultado
union all
select 'Tabelas da frota protegidas contra esvaziar (TRUNCATE)',
       case when count(*) = 7 then 'OK (7)' else 'ATENÇÃO: ' || count(*) end
  from pg_trigger where tgname = 'frota_sem_truncate' and not tgisinternal
union all
select 'Linhas do financeiro, importações e tipos protegidas contra apagar',
       case when count(*) = 3 then 'OK (3)' else 'ATENÇÃO: ' || count(*) end
  from pg_trigger where tgname = 'frota_sem_exclusao' and not tgisinternal
union all
select 'Aviso "NÃO APAGAR" nas tabelas da frota',
       case when count(*) = 7 then 'OK (7)' else 'ATENÇÃO: ' || count(*) end
  from pg_class c where c.relname like 'frota\_%' and c.relkind = 'r' and obj_description(c.oid, 'pg_class') like '%NÃO APAGAR%'
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.23.0') then 'OK (2.23.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Projeto Artas · ATUALIZAÇÃO DO BANCO v2.24 · PEDIDOS DE VENDA DO ERP (INTEGRAÇÃO)
-- (aplicar DEPOIS da v2.23; pode rodar de novo sem problema; não apaga dados)
--
--  · Papel novo "integracao" (robô do ERP): o usuário do robô SÓ consegue entregar os pedidos.
--    Ele NÃO conta como "usuário ativo": não lê parâmetros, usuários, estoque nem nada do sistema.
--  · Pedidos de venda em aberto vindos do ERP (Firebird), uma linha por produto do pedido.
--    O robô (script no servidor da empresa) lê o ERP só para consulta e envia a lista a cada 30 min.
--    ESPELHO: pedido novo entra, alterado atualiza, e o que saiu da lista do ERP (faturado/cancelado)
--    fica marcado com removido_em (nunca é apagado).
--  · Cada envio fica registrado (erp_sincronizacoes): quando, quantos, quanto tempo, e erros do robô.
--  · Leitura: admin, engenharia, diretoria, financeiro, faturamento e gestor da produção.
--  · Sem dados da empresa neste arquivo: os pedidos entram pelo robô.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PAPEL "integracao" e PERMISSÕES
-- ---------------------------------------------------------------------
alter table public.perfis drop constraint if exists perfis_papeis_check;
alter table public.perfis add constraint perfis_papeis_check check (papeis <@ array['admin','comprador','almoxarifado','recebimento',
  'pesagem','engenharia','diretoria','financeiro','faturamento','padeiro','gestor_producao','frota','integracao']::text[]);

-- o robô (só o papel "integracao") não é um usuário do sistema: não lê nada pelas regras de "usuário ativo"
create or replace function public.usuario_ativo()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfis
                 where user_id = auth.uid() and ativo and cardinality(papeis) > 0
                   and not (papeis <@ array['integracao']::text[]))
$$;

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
    when 'pedidos_erp'         then array['admin','engenharia','diretoria','financeiro','faturamento','gestor_producao']
    when 'integracao_erp'      then array['admin','integracao']
    else array[]::text[] end)::text[], false)
$$;

-- ---------------------------------------------------------------------
-- 2. TABELAS
-- ---------------------------------------------------------------------
create table if not exists public.erp_sincronizacoes (
  id           bigint generated always as identity primary key,
  criado_em    timestamptz not null default now(),
  criado_por   uuid default auth.uid(),
  origem       text not null default 'robo' check (origem in ('robo','manual')),
  maquina      text check (length(maquina) <= 80),
  versao_robo  text check (length(versao_robo) <= 20),
  desde        date,
  ate          date,
  segundos     numeric(10,2),          -- tempo da consulta no ERP
  linhas       int not null default 0,
  novas        int not null default 0,
  alteradas    int not null default 0,
  removidas    int not null default 0,
  erro         text check (length(erro) <= 2000)
);
create index if not exists erp_sinc_criado on public.erp_sincronizacoes (criado_em desc);

create table if not exists public.erp_pedidos_itens (
  id                  bigint generated always as identity primary key,
  chave               text not null unique,     -- empresa | nº do pedido | data | produto
  empresa             text not null,
  numero              text not null,
  data_venda          date not null,
  romaneio            text,
  cliente_codigo      text,
  cliente_nome        text,
  cliente_fantasia    text,
  rede_codigo         text,
  rede_nome           text,
  cidade              text,
  uf                  text,
  produto_codigo      text not null,
  produto_nome        text,
  grupo_codigo        text,
  grupo_nome          text,
  subgrupo_codigo     text,
  subgrupo_nome       text,
  quantidade          numeric(14,3) not null,
  funcionario_codigo  text,
  funcionario_nome    text,
  colaborador_codigo  text,
  colaborador_nome    text,
  assinatura          text not null,            -- para saber se mudou desde o último envio
  sincronizacao_id    bigint references public.erp_sincronizacoes(id),
  criado_em           timestamptz not null default now(),
  atualizado_em       timestamptz,
  removido_em         timestamptz               -- saiu da lista de abertos do ERP (faturado/cancelado)
);
create index if not exists erp_ped_produto on public.erp_pedidos_itens (produto_codigo) where removido_em is null;
create index if not exists erp_ped_data on public.erp_pedidos_itens (data_venda);

comment on table public.erp_pedidos_itens is 'Pedidos de venda em aberto vindos do ERP (robô de integração). Espelho: removido_em = saiu da lista do ERP.';
comment on table public.erp_sincronizacoes is 'Registro de cada envio do robô de integração com o ERP.';

-- segurança: só quem acompanha a produção lê; ninguém grava direto (só pela função do robô)
do $$
declare t text;
begin
  foreach t in array array['erp_sincronizacoes','erp_pedidos_itens'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists le_pedidos_erp on public.%I', t);
    execute format('create policy le_pedidos_erp on public.%I for select to authenticated using (public.pode(''pedidos_erp''))', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3. RECEBER OS PEDIDOS DO ROBÔ (espelho da lista de pedidos em aberto do ERP)
--    p = { maquina, versao_robo, desde, ate, segundos, erro,
--          linhas: [{ empresa, numero, data_venda, romaneio, cliente_codigo, cliente_nome, cliente_fantasia,
--                     rede_codigo, rede_nome, cidade, uf, produto_codigo, produto_nome, grupo_codigo, grupo_nome,
--                     subgrupo_codigo, subgrupo_nome, quantidade, funcionario_codigo, funcionario_nome,
--                     colaborador_codigo, colaborador_nome }] }
--    · mesmo produto repetido no mesmo pedido: as quantidades são somadas (1 linha por pedido × produto)
--    · lista VAZIA não apaga nada (protege contra consulta que falhou): fica registrada como aviso
-- ---------------------------------------------------------------------
create or replace function public.erp_receber_pedidos(p jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_sinc bigint; v_n int; v_novas int; v_alt int; v_rem int; v_desde date; v_ate date; v_erro text;
begin
  perform public._exigir('integracao_erp');   -- só o robô (papel "integracao") ou o administrador
  if jsonb_typeof(p) <> 'object' then raise exception 'Envio inválido.'; end if;
  v_desde := nullif(p->>'desde', '')::date;
  v_ate   := nullif(p->>'ate', '')::date;
  v_erro  := left(nullif(btrim(p->>'erro'), ''), 2000);

  -- o robô não conseguiu ler o ERP: só registra (para o aviso "robô com problema")
  if v_erro is not null then
    insert into public.erp_sincronizacoes (maquina, versao_robo, desde, ate, segundos, erro)
    values (left(p->>'maquina', 80), left(p->>'versao_robo', 20), v_desde, v_ate, nullif(p->>'segundos', '')::numeric, v_erro)
    returning id into v_sinc;
    return jsonb_build_object('sincronizacao_id', v_sinc, 'erro_registrado', true);
  end if;

  if v_desde is null or v_ate is null or v_ate < v_desde or v_ate - v_desde > 400 then
    raise exception 'Período do envio inválido (desde/ate).';
  end if;
  if jsonb_typeof(p->'linhas') <> 'array' then raise exception 'Envio sem a lista de pedidos.'; end if;
  if jsonb_array_length(p->'linhas') > 50000 then raise exception 'Envio grande demais (máximo 50.000 linhas).'; end if;

  create temp table if not exists _erp_ped (
    empresa text, numero text, data_venda date, romaneio text, cliente_codigo text, cliente_nome text, cliente_fantasia text,
    rede_codigo text, rede_nome text, cidade text, uf text, produto_codigo text, produto_nome text, grupo_codigo text, grupo_nome text,
    subgrupo_codigo text, subgrupo_nome text, quantidade numeric, funcionario_codigo text, funcionario_nome text,
    colaborador_codigo text, colaborador_nome text) on commit drop;
  truncate _erp_ped;
  insert into _erp_ped
  select left(btrim(l->>'empresa'), 20), left(btrim(l->>'numero'), 30), nullif(l->>'data_venda', '')::date, left(btrim(l->>'romaneio'), 30),
         left(btrim(l->>'cliente_codigo'), 30), left(btrim(l->>'cliente_nome'), 150), left(btrim(l->>'cliente_fantasia'), 150),
         left(btrim(l->>'rede_codigo'), 30), left(btrim(l->>'rede_nome'), 120), left(btrim(l->>'cidade'), 80), left(upper(btrim(l->>'uf')), 2),
         left(btrim(l->>'produto_codigo'), 30), left(btrim(l->>'produto_nome'), 150), left(btrim(l->>'grupo_codigo'), 30), left(btrim(l->>'grupo_nome'), 80),
         left(btrim(l->>'subgrupo_codigo'), 30), left(btrim(l->>'subgrupo_nome'), 80), nullif(l->>'quantidade', '')::numeric,
         left(btrim(l->>'funcionario_codigo'), 30), left(btrim(l->>'funcionario_nome'), 120),
         left(btrim(l->>'colaborador_codigo'), 30), left(btrim(l->>'colaborador_nome'), 120)
    from jsonb_array_elements(p->'linhas') l;
  delete from _erp_ped where coalesce(empresa, '') = '' or coalesce(numero, '') = '' or data_venda is null
                          or coalesce(produto_codigo, '') = '' or quantidade is null;
  if exists (select 1 from _erp_ped where quantidade < -1000000 or quantidade > 1000000) then
    raise exception 'Quantidade fora da faixa num pedido: confira a consulta do robô.';
  end if;
  if exists (select 1 from _erp_ped where data_venda < v_desde or data_venda > v_ate) then
    raise exception 'Pedido com data fora do período enviado: confira a consulta do robô.';
  end if;

  -- 1 linha por pedido × produto (soma se o produto vier repetido no mesmo pedido)
  create temp table if not exists _erp_agr on commit drop as select * from _erp_ped limit 0;
  alter table _erp_agr add column if not exists chave text;
  alter table _erp_agr add column if not exists assinatura text;
  truncate _erp_agr;
  insert into _erp_agr
  select empresa, numero, data_venda, max(romaneio), max(cliente_codigo), max(cliente_nome), max(cliente_fantasia), max(rede_codigo), max(rede_nome),
         max(cidade), max(uf), produto_codigo, max(produto_nome), max(grupo_codigo), max(grupo_nome), max(subgrupo_codigo), max(subgrupo_nome),
         round(sum(quantidade), 3), max(funcionario_codigo), max(funcionario_nome), max(colaborador_codigo), max(colaborador_nome),
         concat_ws('|', empresa, numero, data_venda, produto_codigo), null
    from _erp_ped group by empresa, numero, data_venda, produto_codigo;
  update _erp_agr set assinatura = md5(concat_ws('|', romaneio, cliente_codigo, cliente_nome, cliente_fantasia, rede_codigo, rede_nome, cidade, uf,
         produto_nome, grupo_codigo, grupo_nome, subgrupo_codigo, subgrupo_nome, quantidade, funcionario_codigo, funcionario_nome,
         colaborador_codigo, colaborador_nome))
   where true;   -- o Supabase recusa UPDATE sem WHERE
  select count(*) into v_n from _erp_agr;

  select count(*) into v_novas from _erp_agr a where not exists (select 1 from public.erp_pedidos_itens e where e.chave = a.chave);
  select count(*) into v_alt from _erp_agr a join public.erp_pedidos_itens e on e.chave = a.chave
   where e.assinatura <> a.assinatura or e.removido_em is not null;
  select count(*) into v_rem from public.erp_pedidos_itens e
   where e.removido_em is null and e.data_venda between v_desde and v_ate and not exists (select 1 from _erp_agr a where a.chave = e.chave);

  insert into public.erp_sincronizacoes (maquina, versao_robo, desde, ate, segundos, linhas, novas, alteradas, removidas, erro)
  values (left(p->>'maquina', 80), left(p->>'versao_robo', 20), v_desde, v_ate, nullif(p->>'segundos', '')::numeric, v_n, v_novas, v_alt,
          case when v_n = 0 then 0 else v_rem end,
          case when v_n = 0 and v_rem > 0 then 'Consulta do ERP voltou vazia: nada foi tirado da lista (proteção).' end)
  returning id into v_sinc;

  if v_n = 0 then   -- lista vazia: não tira nada (pode ser falha da consulta)
    return jsonb_build_object('sincronizacao_id', v_sinc, 'linhas', 0, 'novas', 0, 'alteradas', 0, 'removidas', 0, 'protecao_lista_vazia', v_rem > 0);
  end if;

  insert into public.erp_pedidos_itens as e (chave, empresa, numero, data_venda, romaneio, cliente_codigo, cliente_nome, cliente_fantasia,
         rede_codigo, rede_nome, cidade, uf, produto_codigo, produto_nome, grupo_codigo, grupo_nome, subgrupo_codigo, subgrupo_nome,
         quantidade, funcionario_codigo, funcionario_nome, colaborador_codigo, colaborador_nome, assinatura, sincronizacao_id)
  select chave, empresa, numero, data_venda, romaneio, cliente_codigo, cliente_nome, cliente_fantasia, rede_codigo, rede_nome, cidade, uf,
         produto_codigo, produto_nome, grupo_codigo, grupo_nome, subgrupo_codigo, subgrupo_nome, quantidade, funcionario_codigo, funcionario_nome,
         colaborador_codigo, colaborador_nome, assinatura, v_sinc
    from _erp_agr
  on conflict (chave) do update set romaneio = excluded.romaneio, cliente_codigo = excluded.cliente_codigo, cliente_nome = excluded.cliente_nome,
         cliente_fantasia = excluded.cliente_fantasia, rede_codigo = excluded.rede_codigo, rede_nome = excluded.rede_nome, cidade = excluded.cidade,
         uf = excluded.uf, produto_nome = excluded.produto_nome, grupo_codigo = excluded.grupo_codigo, grupo_nome = excluded.grupo_nome,
         subgrupo_codigo = excluded.subgrupo_codigo, subgrupo_nome = excluded.subgrupo_nome, quantidade = excluded.quantidade,
         funcionario_codigo = excluded.funcionario_codigo, funcionario_nome = excluded.funcionario_nome,
         colaborador_codigo = excluded.colaborador_codigo, colaborador_nome = excluded.colaborador_nome, assinatura = excluded.assinatura,
         sincronizacao_id = excluded.sincronizacao_id, removido_em = null, atualizado_em = now()
   where e.assinatura is distinct from excluded.assinatura or e.removido_em is not null;

  update public.erp_pedidos_itens e set removido_em = now(), sincronizacao_id = v_sinc
   where e.removido_em is null and e.data_venda between v_desde and v_ate and not exists (select 1 from _erp_agr a where a.chave = e.chave);

  return jsonb_build_object('sincronizacao_id', v_sinc, 'linhas', v_n, 'novas', v_novas, 'alteradas', v_alt, 'removidas', v_rem);
end $$;
revoke execute on function public.erp_receber_pedidos(jsonb) from public, anon;
grant execute on function public.erp_receber_pedidos(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.24.0', 'Pedidos de venda do ERP: papel integracao (robô), tabelas espelho e registro de sincronizações')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Tabelas dos pedidos do ERP protegidas (RLS)' as verificacao,
       case when count(*) = 2 then 'OK (2)' else 'ATENÇÃO: ' || count(*) end as resultado
  from pg_class where relname in ('erp_sincronizacoes','erp_pedidos_itens') and relrowsecurity and relforcerowsecurity
union all
select 'Ninguém grava direto nas tabelas do ERP',
       case when count(*) = 0 then 'OK' else 'ATENÇÃO: ' || string_agg(relname, ', ') end
  from pg_class where relname like 'erp\_%' and relkind = 'r'
   and (has_table_privilege('authenticated', oid, 'insert') or has_table_privilege('authenticated', oid, 'update') or has_table_privilege('authenticated', oid, 'delete'))
union all
select 'Papel "integracao" aceito nos usuários',
       case when pg_get_constraintdef((select oid from pg_constraint where conname = 'perfis_papeis_check')) like '%integracao%' then 'OK' else 'ATENÇÃO' end
union all
select 'Robô não conta como usuário ativo',
       case when pg_get_functiondef('public.usuario_ativo()'::regprocedure) like '%integracao%' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Tabelas SEM proteção por linha (RLS)',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(c.relname, ', ') end
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.24.0') then 'OK (2.24.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Projeto Artas · ATUALIZAÇÃO DO BANCO v2.25 (26/11/2026)
-- Módulo PREVISÃO, 1ª tela "Pedidos em aberto" (tabelão dos pedidos do ERP):
--   · pedidos do ERP passam a guardar o VALOR (unitário e total do item)
--   · enquanto o módulo é construído, só o ADMINISTRADOR lê os pedidos do ERP (antes: gestão e faturamento)
-- Idempotente: pode rodar mais de uma vez. Cole no SQL Editor do Supabase e rode.
-- =====================================================================

-- 1. VALORES nos itens dos pedidos do ERP
alter table public.erp_pedidos_itens add column if not exists valor_unitario numeric(14,4);
alter table public.erp_pedidos_itens add column if not exists valor_total    numeric(14,2);
comment on column public.erp_pedidos_itens.valor_total is 'Valor total do item no pedido (ERP: VRTOTAL), somado quando o produto se repete no pedido.';

-- 2. QUEM LÊ: só o administrador (o resto da regra continua igual à v2.24)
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
    else array[]::text[] end)::text[], false)
$$;

-- 3. RECEBER OS PEDIDOS: agora também valor_unitario e valor_total (consulta-pedidos.sql com VALOR_UNITARIO e VALOR_TOTAL)
--    Envio sem os valores (consulta antiga) continua funcionando: os valores ficam vazios.
create or replace function public.erp_receber_pedidos(p jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare v_sinc bigint; v_n int; v_novas int; v_alt int; v_rem int; v_desde date; v_ate date; v_erro text;
begin
  perform public._exigir('integracao_erp');   -- só o robô (papel "integracao") ou o administrador
  if jsonb_typeof(p) <> 'object' then raise exception 'Envio inválido.'; end if;
  v_desde := nullif(p->>'desde', '')::date;
  v_ate   := nullif(p->>'ate', '')::date;
  v_erro  := left(nullif(btrim(p->>'erro'), ''), 2000);

  -- o robô não conseguiu ler o ERP: só registra (para o aviso "robô com problema")
  if v_erro is not null then
    insert into public.erp_sincronizacoes (maquina, versao_robo, desde, ate, segundos, erro)
    values (left(p->>'maquina', 80), left(p->>'versao_robo', 20), v_desde, v_ate, nullif(p->>'segundos', '')::numeric, v_erro)
    returning id into v_sinc;
    return jsonb_build_object('sincronizacao_id', v_sinc, 'erro_registrado', true);
  end if;

  if v_desde is null or v_ate is null or v_ate < v_desde or v_ate - v_desde > 400 then
    raise exception 'Período do envio inválido (desde/ate).';
  end if;
  if jsonb_typeof(p->'linhas') <> 'array' then raise exception 'Envio sem a lista de pedidos.'; end if;
  if jsonb_array_length(p->'linhas') > 50000 then raise exception 'Envio grande demais (máximo 50.000 linhas).'; end if;

  create temp table if not exists _erp_ped (
    empresa text, numero text, data_venda date, romaneio text, cliente_codigo text, cliente_nome text, cliente_fantasia text,
    rede_codigo text, rede_nome text, cidade text, uf text, produto_codigo text, produto_nome text, grupo_codigo text, grupo_nome text,
    subgrupo_codigo text, subgrupo_nome text, quantidade numeric, funcionario_codigo text, funcionario_nome text,
    colaborador_codigo text, colaborador_nome text, valor_unitario numeric, valor_total numeric) on commit drop;
  truncate _erp_ped;
  insert into _erp_ped
  select left(btrim(l->>'empresa'), 20), left(btrim(l->>'numero'), 30), nullif(l->>'data_venda', '')::date, left(btrim(l->>'romaneio'), 30),
         left(btrim(l->>'cliente_codigo'), 30), left(btrim(l->>'cliente_nome'), 150), left(btrim(l->>'cliente_fantasia'), 150),
         left(btrim(l->>'rede_codigo'), 30), left(btrim(l->>'rede_nome'), 120), left(btrim(l->>'cidade'), 80), left(upper(btrim(l->>'uf')), 2),
         left(btrim(l->>'produto_codigo'), 30), left(btrim(l->>'produto_nome'), 150), left(btrim(l->>'grupo_codigo'), 30), left(btrim(l->>'grupo_nome'), 80),
         left(btrim(l->>'subgrupo_codigo'), 30), left(btrim(l->>'subgrupo_nome'), 80), nullif(l->>'quantidade', '')::numeric,
         left(btrim(l->>'funcionario_codigo'), 30), left(btrim(l->>'funcionario_nome'), 120),
         left(btrim(l->>'colaborador_codigo'), 30), left(btrim(l->>'colaborador_nome'), 120),
         nullif(l->>'valor_unitario', '')::numeric, nullif(l->>'valor_total', '')::numeric
    from jsonb_array_elements(p->'linhas') l;
  delete from _erp_ped where coalesce(empresa, '') = '' or coalesce(numero, '') = '' or data_venda is null
                          or coalesce(produto_codigo, '') = '' or quantidade is null;
  if exists (select 1 from _erp_ped where quantidade < -1000000 or quantidade > 1000000) then
    raise exception 'Quantidade fora da faixa num pedido: confira a consulta do robô.';
  end if;
  if exists (select 1 from _erp_ped where abs(valor_unitario) > 10000000 or abs(valor_total) > 100000000) then
    raise exception 'Valor fora da faixa num pedido: confira a consulta do ERP.';
  end if;
  if exists (select 1 from _erp_ped where data_venda < v_desde or data_venda > v_ate) then
    raise exception 'Pedido com data fora do período enviado: confira a consulta do robô.';
  end if;

  -- 1 linha por pedido × produto (soma se o produto vier repetido no mesmo pedido)
  create temp table if not exists _erp_agr on commit drop as select * from _erp_ped limit 0;
  alter table _erp_agr add column if not exists chave text;
  alter table _erp_agr add column if not exists assinatura text;
  truncate _erp_agr;
  insert into _erp_agr
  select empresa, numero, data_venda, max(romaneio), max(cliente_codigo), max(cliente_nome), max(cliente_fantasia), max(rede_codigo), max(rede_nome),
         max(cidade), max(uf), produto_codigo, max(produto_nome), max(grupo_codigo), max(grupo_nome), max(subgrupo_codigo), max(subgrupo_nome),
         round(sum(quantidade), 3), max(funcionario_codigo), max(funcionario_nome), max(colaborador_codigo), max(colaborador_nome),
         round(case when sum(quantidade) <> 0 and sum(valor_total) is not null then sum(valor_total) / sum(quantidade) else max(valor_unitario) end, 4),
         round(sum(valor_total), 2),
         concat_ws('|', empresa, numero, data_venda, produto_codigo), null
    from _erp_ped group by empresa, numero, data_venda, produto_codigo;
  update _erp_agr set assinatura = md5(concat_ws('|', romaneio, cliente_codigo, cliente_nome, cliente_fantasia, rede_codigo, rede_nome, cidade, uf,
         produto_nome, grupo_codigo, grupo_nome, subgrupo_codigo, subgrupo_nome, quantidade, funcionario_codigo, funcionario_nome,
         colaborador_codigo, colaborador_nome, valor_unitario, valor_total))
   where true;   -- o Supabase recusa UPDATE sem WHERE
  select count(*) into v_n from _erp_agr;

  select count(*) into v_novas from _erp_agr a where not exists (select 1 from public.erp_pedidos_itens e where e.chave = a.chave);
  select count(*) into v_alt from _erp_agr a join public.erp_pedidos_itens e on e.chave = a.chave
   where e.assinatura <> a.assinatura or e.removido_em is not null;
  select count(*) into v_rem from public.erp_pedidos_itens e
   where e.removido_em is null and e.data_venda between v_desde and v_ate and not exists (select 1 from _erp_agr a where a.chave = e.chave);

  insert into public.erp_sincronizacoes (maquina, versao_robo, desde, ate, segundos, linhas, novas, alteradas, removidas, erro)
  values (left(p->>'maquina', 80), left(p->>'versao_robo', 20), v_desde, v_ate, nullif(p->>'segundos', '')::numeric, v_n, v_novas, v_alt,
          case when v_n = 0 then 0 else v_rem end,
          case when v_n = 0 and v_rem > 0 then 'Consulta do ERP voltou vazia: nada foi tirado da lista (proteção).' end)
  returning id into v_sinc;

  if v_n = 0 then   -- lista vazia: não tira nada (pode ser falha da consulta)
    return jsonb_build_object('sincronizacao_id', v_sinc, 'linhas', 0, 'novas', 0, 'alteradas', 0, 'removidas', 0, 'protecao_lista_vazia', v_rem > 0);
  end if;

  insert into public.erp_pedidos_itens as e (chave, empresa, numero, data_venda, romaneio, cliente_codigo, cliente_nome, cliente_fantasia,
         rede_codigo, rede_nome, cidade, uf, produto_codigo, produto_nome, grupo_codigo, grupo_nome, subgrupo_codigo, subgrupo_nome,
         quantidade, funcionario_codigo, funcionario_nome, colaborador_codigo, colaborador_nome, valor_unitario, valor_total, assinatura, sincronizacao_id)
  select chave, empresa, numero, data_venda, romaneio, cliente_codigo, cliente_nome, cliente_fantasia, rede_codigo, rede_nome, cidade, uf,
         produto_codigo, produto_nome, grupo_codigo, grupo_nome, subgrupo_codigo, subgrupo_nome, quantidade, funcionario_codigo, funcionario_nome,
         colaborador_codigo, colaborador_nome, valor_unitario, valor_total, assinatura, v_sinc
    from _erp_agr
  on conflict (chave) do update set romaneio = excluded.romaneio, cliente_codigo = excluded.cliente_codigo, cliente_nome = excluded.cliente_nome,
         cliente_fantasia = excluded.cliente_fantasia, rede_codigo = excluded.rede_codigo, rede_nome = excluded.rede_nome, cidade = excluded.cidade,
         uf = excluded.uf, produto_nome = excluded.produto_nome, grupo_codigo = excluded.grupo_codigo, grupo_nome = excluded.grupo_nome,
         subgrupo_codigo = excluded.subgrupo_codigo, subgrupo_nome = excluded.subgrupo_nome, quantidade = excluded.quantidade,
         funcionario_codigo = excluded.funcionario_codigo, funcionario_nome = excluded.funcionario_nome,
         colaborador_codigo = excluded.colaborador_codigo, colaborador_nome = excluded.colaborador_nome, valor_unitario = excluded.valor_unitario,
         valor_total = excluded.valor_total, assinatura = excluded.assinatura,
         sincronizacao_id = excluded.sincronizacao_id, removido_em = null, atualizado_em = now()
   where e.assinatura is distinct from excluded.assinatura or e.removido_em is not null;

  update public.erp_pedidos_itens e set removido_em = now(), sincronizacao_id = v_sinc
   where e.removido_em is null and e.data_venda between v_desde and v_ate and not exists (select 1 from _erp_agr a where a.chave = e.chave);

  return jsonb_build_object('sincronizacao_id', v_sinc, 'linhas', v_n, 'novas', v_novas, 'alteradas', v_alt, 'removidas', v_rem);
end $$;
revoke execute on function public.erp_receber_pedidos(jsonb) from public, anon;
grant execute on function public.erp_receber_pedidos(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.25.0', 'Previsão: valores nos pedidos do ERP; leitura só do administrador')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Colunas de valor nos pedidos do ERP' as verificacao,
       case when count(*) = 2 then 'OK (2)' else 'ATENÇÃO: ' || count(*) end as resultado
  from information_schema.columns where table_schema = 'public' and table_name = 'erp_pedidos_itens' and column_name in ('valor_unitario','valor_total')
union all
select 'Pedidos do ERP: leitura só do administrador',
       case when pg_get_functiondef('public.pode(text)'::regprocedure) like '%''pedidos_erp''         then array[''admin'']   --%' then 'OK' else 'ATENÇÃO' end
union all
select 'Função de receber pedidos grava os valores',
       case when pg_get_functiondef('public.erp_receber_pedidos(jsonb)'::regprocedure) like '%valor_total = excluded.valor_total%' then 'OK' else 'ATENÇÃO' end
union all
select 'Tabelas dos pedidos do ERP protegidas (RLS)',
       case when count(*) = 2 then 'OK (2)' else 'ATENÇÃO: ' || count(*) end
  from pg_class where relname in ('erp_sincronizacoes','erp_pedidos_itens') and relrowsecurity and relforcerowsecurity
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.25.0') then 'OK (2.25.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Artas · atualização do banco v2.26 (DESEMPENHO do consumo médio) · idempotente
-- O cálculo do consumo médio (estatisticas_estoque) já mostrava só a janela (90 dias), mas lia o histórico
-- INTEIRO de movimentações a cada chamada. Agora lê só a janela (usa o índice por data).
-- Os números NÃO mudam. Nenhuma tabela é alterada; nenhum dado é apagado.
-- =====================================================================

create or replace function public.estatisticas_estoque(p_janela integer DEFAULT 90)
 RETURNS TABLE(produto_id bigint, dias_historico integer, consumo_total numeric, media_dia numeric, desvio_dia numeric, a_receber numeric, lt_medio numeric, lt_desvio numeric, lt_qtd integer, ultima_saida timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_ini date; v_fim date := public._hoje() - 1; v_dias int;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if not public.acesso_amplo() then return; end if;
  select coalesce(min((data_hora at time zone 'America/Sao_Paulo')::date), public._hoje())
    into v_ini from public.movimentos;
  v_ini := greatest(v_ini, public._hoje() - p_janela);
  v_dias := greatest(v_fim - v_ini + 1, 0);

  return query
  with consumo as (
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
  dias as (select generate_series(v_ini, v_fim, interval '1 day')::date as dia where v_dias > 0),
  serie as (
    select p.id as produto_id, d.dia, coalesce(sum(c.q), 0) as q
      from public.produtos p cross join dias d
      left join consumo c on c.produto_id = p.id and c.dia = d.dia
     group by p.id, d.dia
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
  select p.id, v_dias, coalesce(e.total, 0), coalesce(e.media, 0), coalesce(e.desvio, 0),
         coalesce(r.q, 0), l.media, l.desvio, coalesce(l.n, 0)::int, u.d
    from public.produtos p
    left join est e on e.produto_id = p.id
    left join receber r on r.produto_id = p.id
    left join ltp l on l.produto_id = p.id
    left join ult u on u.produto_id = p.id;
end $function$;
revoke execute on function public.estatisticas_estoque(integer) from public, anon;
grant execute on function public.estatisticas_estoque(integer) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.26.0', 'Desempenho: consumo médio lê só a janela de dias do cálculo')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Consumo médio lê só a janela do cálculo' as verificacao,
       case when pg_get_functiondef('public.estatisticas_estoque(integer)'::regprocedure) like '%m.data_hora >= (v_ini::timestamp at time zone%' then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Consumo médio: sem acesso para quem não tem login',
       case when has_function_privilege('anon', 'public.estatisticas_estoque(integer)', 'execute') then 'ATENÇÃO' else 'OK' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.26.0') then 'OK (2.26.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Artas · atualização do banco v2.27 · PRODUTOS COMERCIAIS (de-para com o NOME DA PRODUÇÃO) · idempotente
-- Contexto (decisão do dono, 27/11/2026): vários pães comerciais (marcas próprias e terceirizadas) saem da MESMA
-- massa. A produção (programação → pesagem → masseira → finalizar) usa só o NOME DA PRODUÇÃO, que é a ficha
-- técnica (uma ficha por massa, não por marca). O cadastro novo guarda cada pão COMERCIAL (código e nome do ERP)
-- e de qual massa ele sai, com o peso do pacote. Serve às próximas fases (pedidos × produção; embalagem).
-- Quem cadastra e edita: administrador e engenharia. Quem vê (e recebe o aviso): também o gestor da produção.
-- Nenhum dado existente é alterado ou apagado.
-- =====================================================================

-- 1. TABELA
create table if not exists public.produtos_comerciais (
  id              bigint generated always as identity primary key,
  codigo          text not null,                      -- código do produto no ERP (o que fatura)
  nome            text not null,                      -- nome comercial (como está no ERP)
  ficha_id        bigint references public.fichas_tecnicas(id),   -- NOME DA PRODUÇÃO (a massa de onde sai)
  peso_pacote_g   numeric(10,2),                      -- peso do pacote em gramas (para calcular pacotes por massa)
  observacao      text,
  ativo           boolean not null default true,
  criado_em       timestamptz not null default now(),
  criado_por      uuid references auth.users(id),
  atualizado_em   timestamptz,
  atualizado_por  uuid references auth.users(id),
  constraint produtos_comerciais_codigo_unico unique (codigo),
  constraint produtos_comerciais_codigo_tam check (char_length(codigo) between 1 and 30),
  constraint produtos_comerciais_nome_tam check (char_length(nome) between 2 and 150),
  constraint produtos_comerciais_peso check (peso_pacote_g is null or (peso_pacote_g > 0 and peso_pacote_g <= 100000)),
  constraint produtos_comerciais_obs_tam check (observacao is null or char_length(observacao) <= 500)
);
create index if not exists produtos_comerciais_ficha on public.produtos_comerciais (ficha_id);
comment on table public.produtos_comerciais is 'Pães comerciais (código/nome do ERP) e a massa (ficha técnica = nome da produção) de onde saem. v2.27';

-- 2. PERMISSÕES NOVAS: 'produto_comercial' = cadastrar/editar (admin, engenharia);
--    'produto_comercial_ver' = ver a lista e o aviso (admin, engenharia, gestor da produção)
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
    else array[]::text[] end)::text[], false)
$$;

-- 3. SEGURANÇA: RLS ligado e forçado; leitura só de quem tem a permissão; gravação só pela função
alter table public.produtos_comerciais enable row level security;
alter table public.produtos_comerciais force row level security;
revoke all on public.produtos_comerciais from public, anon, authenticated;
grant select on public.produtos_comerciais to authenticated;
drop policy if exists leitura on public.produtos_comerciais;
create policy leitura on public.produtos_comerciais for select to authenticated
  using (public.usuario_ativo() and public.pode('produto_comercial_ver'));

-- 4. NOME COMERCIAL: fica como no ERP (tem marcas e nomes próprios: "Gold Boys", "João"), só sem espaços sobrando.
--    (Exceção à regra de nomes: o nome da PRODUÇÃO é a ficha técnica, que continua padronizada.)
create or replace function public._padrao_produto_comercial()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.codigo := btrim(new.codigo);
  new.nome := regexp_replace(btrim(new.nome), '\s+', ' ', 'g');
  return new;
end $$;
revoke execute on function public._padrao_produto_comercial() from public, anon, authenticated;
drop trigger if exists padronizar_nomes on public.produtos_comerciais;
create trigger padronizar_nomes before insert or update on public.produtos_comerciais
  for each row execute function public._padrao_produto_comercial();

-- 5. AUDITORIA (tudo que muda fica registrado)
drop trigger if exists aud on public.produtos_comerciais;
create trigger aud after insert or update or delete on public.produtos_comerciais
  for each row execute function public.auditar();

-- 6. SALVAR (criar ou alterar). Não há exclusão: desativa (ativo = false).
create or replace function public.salvar_produto_comercial(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := nullif(p->>'id', '')::bigint;
        v_cod text := btrim(coalesce(p->>'codigo', ''));
        v_nome text := btrim(coalesce(p->>'nome', ''));
        v_ficha bigint := nullif(p->>'ficha_id', '')::bigint;
        v_peso numeric := nullif(p->>'peso_pacote_g', '')::numeric;
        v_obs text := nullif(btrim(coalesce(p->>'observacao', '')), '');
begin
  perform public._exigir('produto_comercial');
  if jsonb_typeof(p) <> 'object' then raise exception 'Dados inválidos.'; end if;
  if v_cod = '' then raise exception 'Informe o código do produto no ERP.'; end if;
  if char_length(v_cod) > 30 then raise exception 'Código muito longo (máximo 30).'; end if;
  if char_length(v_nome) < 2 then raise exception 'Informe o nome comercial.'; end if;
  if char_length(v_nome) > 150 then raise exception 'Nome comercial muito longo (máximo 150).'; end if;
  if v_peso is not null and (v_peso <= 0 or v_peso > 100000) then raise exception 'Peso do pacote inválido (em gramas).'; end if;
  if v_obs is not null and char_length(v_obs) > 500 then raise exception 'Observação muito longa (máximo 500).'; end if;
  if v_ficha is not null and not exists (select 1 from public.fichas_tecnicas where id = v_ficha) then
    raise exception 'Nome da produção não encontrado.';
  end if;
  if exists (select 1 from public.produtos_comerciais where codigo = v_cod and id is distinct from v_id) then
    raise exception 'Já existe um produto comercial com o código %.', v_cod;
  end if;
  if v_id is null then
    insert into public.produtos_comerciais (codigo, nome, ficha_id, peso_pacote_g, observacao, ativo, criado_por)
    values (v_cod, v_nome, v_ficha, v_peso, v_obs, coalesce((p->>'ativo')::boolean, true), auth.uid())
    returning id into v_id;
  else
    update public.produtos_comerciais
       set codigo = v_cod, nome = v_nome, ficha_id = v_ficha, peso_pacote_g = v_peso, observacao = v_obs,
           ativo = coalesce((p->>'ativo')::boolean, ativo), atualizado_em = now(), atualizado_por = auth.uid()
     where id = v_id;
    if not found then raise exception 'Produto comercial não encontrado.'; end if;
  end if;
  return v_id;
end $$;
revoke execute on function public.salvar_produto_comercial(jsonb) from public, anon;
grant execute on function public.salvar_produto_comercial(jsonb) to authenticated;

-- 7. SUGESTÕES DO ERP: produtos que já vieram nos pedidos e ainda não estão cadastrados
--    (só código, nome e grupo; nada de cliente ou valor). Evita digitar o código errado.
create or replace function public.produtos_comerciais_do_erp()
returns table (codigo text, nome text, grupo text, ultima_venda date)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  perform public._exigir('produto_comercial');
  return query
  select e.produto_codigo::text, max(e.produto_nome)::text, max(e.grupo_nome)::text, max(e.data_venda)
    from public.erp_pedidos_itens e
   where coalesce(e.produto_codigo, '') <> ''
     and not exists (select 1 from public.produtos_comerciais c where c.codigo = e.produto_codigo)
   group by e.produto_codigo
   order by max(e.produto_nome);
end $$;
revoke execute on function public.produtos_comerciais_do_erp() from public, anon;
grant execute on function public.produtos_comerciais_do_erp() to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.27.0', 'Produtos comerciais: de-para com o nome da produção (ficha técnica)')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Tabela de produtos comerciais protegida (RLS)' as verificacao,
       case when exists (select 1 from pg_class where relname = 'produtos_comerciais' and relrowsecurity and relforcerowsecurity) then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Produtos comerciais: ninguém grava direto na tabela',
       case when has_table_privilege('authenticated', 'public.produtos_comerciais', 'insert') or has_table_privilege('authenticated', 'public.produtos_comerciais', 'update')
              or has_table_privilege('authenticated', 'public.produtos_comerciais', 'delete') or has_table_privilege('anon', 'public.produtos_comerciais', 'select')
            then 'ATENÇÃO' else 'OK' end
union all
select 'Produtos comerciais: editar só admin e engenharia; ver também o gestor da produção',
       case when pg_get_functiondef('public.pode(text)'::regprocedure) like '%''produto_comercial''   then array[''admin'',''engenharia'']  %'
             and pg_get_functiondef('public.pode(text)'::regprocedure) like '%''produto_comercial_ver'' then array[''admin'',''engenharia'',''gestor_producao'']%' then 'OK' else 'ATENÇÃO' end
union all
select 'Auditoria e nomes padronizados nos produtos comerciais',
       case when (select count(*) from pg_trigger where tgrelid = 'public.produtos_comerciais'::regclass and tgname in ('aud','padronizar_nomes')) = 2 then 'OK (2)' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.27.0') then 'OK (2.27.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Artas · atualização do banco v2.28 · TABLET DA BALANÇA (pesagem) igual ao das masseiras · idempotente
-- Decisão do dono (29/11/2026): a balança vira tablet compartilhado. Cada AÇÃO pede a senha de 6 números de quem
-- fez (como os padeiros) e a pessoa sai na hora. O cadastro de padeiros passa a ser de "operadores da produção":
-- cada pessoa diz onde trabalha (masseira e/ou balança). Base FORA da programação (avulsa) exige o motivo.
-- Nenhum dado é apagado. Pesagem pelo login individual (sem operadora) continua funcionando.
-- =====================================================================

-- 1. ONDE CADA OPERADOR TRABALHA (os já cadastrados continuam como masseira)
alter table public.operadores add column if not exists areas text[] not null default array['masseira'];
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'operadores_areas_validas') then
    alter table public.operadores add constraint operadores_areas_validas
      check (cardinality(areas) > 0 and areas <@ array['masseira','pesagem']);
  end if;
end $$;
grant select (areas) on public.operadores to authenticated;   -- a senha (sal e hash) continua sem leitura

-- 2. QUEM PESOU (operadora da balança) em cada pesagem
alter table public.producoes add column if not exists operador_id bigint references public.operadores(id);
create index if not exists producoes_operador on public.producoes (operador_id);

-- 3. CONFERE A SENHA E O LOCAL DE TRABALHO
create or replace function public._operador_ok_area(p_operador bigint, p_pin text, p_area text)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select public._operador_ok(p_operador, p_pin)
     and exists (select 1 from public.operadores o where o.id = p_operador and p_area = any(o.areas))
$$;
revoke execute on function public._operador_ok_area(bigint, text, text) from public, anon, authenticated;

-- entrar na balança ou na masseira (o tablet confere a senha antes de abrir a ação)
create or replace function public.entrar_operador_area(p_operador bigint, p_pin text, p_area text)
returns boolean language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if p_area = 'pesagem' then perform public._exigir('saida_receita');
  elsif p_area = 'masseira' then perform public._exigir('batelada');
  else raise exception 'Local de trabalho inválido.'; end if;
  if not public._operador_ok_area(p_operador, p_pin, p_area) then
    raise exception 'Senha incorreta (ou esta pessoa não trabalha %).', case when p_area = 'pesagem' then 'na balança' else 'na masseira' end;
  end if;
  return true;
end $$;
revoke execute on function public.entrar_operador_area(bigint, text, text) from public, anon;
grant execute on function public.entrar_operador_area(bigint, text, text) to authenticated;

-- 4. CADASTRO: nome, senha e onde trabalha
create or replace function public.salvar_operador(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_pin text := public._texto(p,'pin'); v_sal text;
        v_areas text[] := case when jsonb_typeof(p->'areas') = 'array' then (select array_agg(distinct x) from jsonb_array_elements_text(p->'areas') x) end;
begin
  perform public._exigir('producao_config');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome.'; end if;
  if char_length(btrim(p->>'nome')) > 80 then raise exception 'Nome muito longo (máximo 80).'; end if;
  if v_areas is not null and (cardinality(v_areas) = 0 or not v_areas <@ array['masseira','pesagem']) then
    raise exception 'Escolha onde a pessoa trabalha: masseira e/ou balança.';
  end if;
  if v_pin is not null and v_pin !~ '^[0-9]{6}$' then raise exception 'A senha precisa ter exatamente 6 números.'; end if;
  if v_id is null and v_pin is null then raise exception 'Informe a senha de 6 números.'; end if;
  if v_pin is not null then v_sal := md5(random()::text || clock_timestamp()::text); end if;
  if v_id is null then
    insert into public.operadores (nome, pin_sal, pin_hash, ativo, areas)
    values (btrim(p->>'nome'), v_sal, encode(sha256(convert_to(v_sal || v_pin, 'UTF8')), 'hex'), coalesce((p->>'ativo')::boolean, true),
            coalesce(v_areas, array['masseira']))
    returning id into v_id;
  else
    update public.operadores set nome = btrim(p->>'nome'), ativo = coalesce((p->>'ativo')::boolean, true), areas = coalesce(v_areas, areas),
           pin_sal = coalesce(v_sal, pin_sal),
           pin_hash = case when v_pin is not null then encode(sha256(convert_to(v_sal || v_pin, 'UTF8')), 'hex') else pin_hash end
     where id = v_id;
    if not found then raise exception 'Pessoa não encontrada.'; end if;
  end if;
  return v_id;
end $function$;
revoke execute on function public.salvar_operador(jsonb) from public, anon;
grant execute on function public.salvar_operador(jsonb) to authenticated;

-- 5. PESAGEM com a operadora (opcional) e motivo obrigatório na base fora da programação
create or replace function public.registrar_producao(p jsonb)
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
    if v_ficha is null then v_ficha := v_prog.ficha_id; end if;
    if v_ficha <> v_prog.ficha_id then raise exception 'A receita não confere com a programação.'; end if;
    if not v_alt and v_prog.itens_alterados is not null then v_alt := true; v_itens := v_prog.itens_alterados; end if;
  end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Ficha técnica não encontrada ou inativa.';
  end if;
  insert into public.producoes (ficha_id, multiplicador, alterada, observacao, programacao_id, usuario_id, local_id, operador_id)
  values (v_ficha, v_mult, v_alt, left(public._texto(p,'observacao'), 1000), v_progid, auth.uid(), v_pes, v_oper)
  returning id into v_prod;

  -- só os itens da PESAGEM (pós); farinha e fermento ficam para a maceira; embalagem não baixa aqui
  if not v_alt then
    for it in select fi.produto_id, fi.quantidade from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
               where fi.ficha_id = v_ficha and pr.categoria = 'materia_prima' and coalesce(pr.usado_na,'pesagem') = 'pesagem'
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
      if coalesce(v_pr.usado_na,'pesagem') <> 'pesagem' or not v_pr.baixa_producao or not v_pr.controla_estoque then continue; end if;
      v_q := coalesce((itj->>'quantidade')::numeric, 0) * public._fator(v_pr.id, itj->>'unidade') * v_mult;
      if v_q > 0 then
        v_mov := public._movimentar(v_pr.id, 'saida_receita', -v_q, null,
          jsonb_build_object('producao_id', v_prod, 'local_id', v_pes, 'programacao_id', v_progid));
        v_custo := v_custo + coalesce((select -valor from public.movimentos where id = v_mov), 0);
      end if;
    end loop;
  end if;

  -- entra a mistura (1 por receita) na Pesagem, com o custo dos pós
  v_mis := public._mistura_da_ficha(v_ficha);
  perform public._movimentar(v_mis, 'entrada_producao', v_mult, v_custo / v_mult,
    jsonb_build_object('producao_id', v_prod, 'local_id', v_pes, 'programacao_id', v_progid,
                       'observacao', 'Mistura pesada'));

  if coalesce((p->>'enviar')::boolean, false) and v_mac is not null then
    perform public.criar_transferencia(jsonb_build_object('origem_id', v_pes, 'destino_id', v_mac, 'enviar', true,
      'observacao', 'Misturas da pesagem',
      'itens', jsonb_build_array(jsonb_build_object('produto_id', v_mis, 'quantidade', v_mult, 'programacao_id', v_progid))));
  end if;
  return v_prod;
end $function$;
revoke execute on function public.registrar_producao(jsonb) from public, anon;
grant execute on function public.registrar_producao(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.28.0', 'Balança como tablet compartilhado: operadores com local de trabalho, pesagem com senha, base avulsa com motivo')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Operadores com local de trabalho (masseira/balança)' as verificacao,
       case when exists (select 1 from information_schema.columns where table_name = 'operadores' and column_name = 'areas') then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Senha dos operadores continua sem leitura',
       case when has_column_privilege('authenticated', 'public.operadores', 'pin_hash', 'select') or has_column_privilege('authenticated', 'public.operadores', 'pin_sal', 'select')
            then 'ATENÇÃO' else 'OK' end
union all
select 'Pesagem registra a operadora e exige motivo fora da programação',
       case when pg_get_functiondef('public.registrar_producao(jsonb)'::regprocedure) like '%_operador_ok_area(v_oper%'
             and pg_get_functiondef('public.registrar_producao(jsonb)'::regprocedure) like '%informe o motivo%' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.28.0') then 'OK (2.28.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Artas · atualização do banco v2.29 · PROGRAMAÇÃO POR PA OU PI + NOME DA BASE · idempotente
-- Decisões do dono (29/11/2026):
--  · PI = a massa (ficha técnica = nome da produção); PA = produto comercial (marca/embalagem). Vários PAs saem da
--    mesma massa. Na programação escolhe-se o PA (marca certa) ou só o PI (marca "a definir"). Isso muda só o
--    DESTINO: a matéria-prima, a pesagem, a masseira e a baixa são sempre as da massa.
--  · O destino "a definir" é definido depois (gestor da produção, engenharia ou administrador), sem mexer na produção.
--  · Cada massa tem a sua BASE (os pós pesados na balança, 1 base por batelada): agora com nome cadastrado na
--    ficha (ex.: "Base do pão de forma tradicional"); sem nome, continua "Base – <nome da massa>".
--  · O "Entendi" do aviso da pesagem passa a aceitar a senha da operadora (tablet da balança).
-- Nenhum dado é apagado.
-- =====================================================================

-- 1. DESTINO da programação (PA). Vazio = marca a definir.
alter table public.programacoes add column if not exists produto_comercial_id bigint references public.produtos_comerciais(id);
create index if not exists programacoes_produto_comercial on public.programacoes (produto_comercial_id);

create or replace function public.definir_destino_programacao(p_id bigint, p_produto bigint)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_prog public.programacoes; v_pa public.produtos_comerciais;
begin
  perform public._exigir('programacao');   -- administrador, engenharia e gestor da produção
  select * into v_prog from public.programacoes where id = p_id for update;
  if not found then raise exception 'Programação não encontrada.'; end if;
  if p_produto is not null then
    select * into v_pa from public.produtos_comerciais where id = p_produto;
    if not found or not v_pa.ativo then raise exception 'Produto comercial não encontrado ou inativo.'; end if;
    if v_pa.ficha_id is distinct from v_prog.ficha_id then
      raise exception 'Este produto comercial não sai desta massa. Confira o "nome da produção" dele em Produtos comerciais.';
    end if;
  end if;
  update public.programacoes set produto_comercial_id = p_produto, atualizado_em = now(), atualizado_por = auth.uid()
   where id = p_id and produto_comercial_id is distinct from p_produto;
end $$;
revoke execute on function public.definir_destino_programacao(bigint, bigint) from public, anon;
grant execute on function public.definir_destino_programacao(bigint, bigint) to authenticated;

-- 2. NOME DA BASE na ficha da massa (padronizado como os outros nomes da ficha)
alter table public.fichas_tecnicas add column if not exists nome_base text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'fichas_nome_base_tam') then
    alter table public.fichas_tecnicas add constraint fichas_nome_base_tam check (nome_base is null or char_length(nome_base) <= 120);
  end if;
end $$;
create or replace function public._padrao_ficha()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  new.nome := public.nome_padrao(new.nome);
  new.produto_final := public.nome_padrao(new.produto_final);
  new.nome_base := public.nome_padrao(nullif(btrim(new.nome_base), ''));
  return new;
end $$;

create or replace function public._mistura_da_ficha(p_ficha bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint; f public.fichas_tecnicas; v_nome text;
begin
  select id into v_id from public.produtos where ficha_id = p_ficha and categoria = 'intermediario';
  select * into f from public.fichas_tecnicas where id = p_ficha;
  v_nome := coalesce(nullif(btrim(f.nome_base), ''), 'Base – ' || f.nome);   -- v2.29: nome da base cadastrado na ficha
  if v_id is not null then
    update public.produtos set descricao = v_nome, grupo = 'Base', ativo = f.ativo
     where id = v_id and (descricao <> v_nome or grupo is distinct from 'Base' or ativo <> f.ativo);
    return v_id;
  end if;
  insert into public.produtos (codigo, descricao, categoria, grupo, unidade_estoque, controla_estoque, baixa_producao, baixa_requisicao,
                               local_padrao_id, ficha_id, ativo, observacao)
  values ('MIS-' || f.codigo, v_nome, 'intermediario', 'Base', 'un', true, true, false,
          public._local_tipo('pesagem'), p_ficha, f.ativo, 'Produto intermediário: 1 un = 1 base pesada (balde). Criado pelo sistema.')
  on conflict (codigo) do nothing
  returning id into v_id;
  if v_id is null then select id into v_id from public.produtos where codigo = 'MIS-' || f.codigo; end if;
  return v_id;
end $function$;
revoke execute on function public._mistura_da_ficha(bigint) from public, anon, authenticated;

-- a base (produto intermediário) acompanha o nome da ficha na hora em que a ficha é salva
create or replace function public._sincronizar_base_ficha()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if exists (select 1 from public.produtos where ficha_id = new.id and categoria = 'intermediario') then
    perform public._mistura_da_ficha(new.id);
  end if;
  return new;
end $$;
revoke execute on function public._sincronizar_base_ficha() from public, anon, authenticated;
drop trigger if exists sincronizar_base on public.fichas_tecnicas;
create trigger sincronizar_base after update of nome, nome_base, ativo on public.fichas_tecnicas
  for each row execute function public._sincronizar_base_ficha();

create or replace function public.salvar_ficha(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_old public.fichas_tecnicas; it jsonb; r record;
        v_novos jsonb := '{}'::jsonb; v_desc text[] := '{}'; v_pid bigint; v_q numeric;
        k text; v text; v_pr public.produtos; v_n int := 0; v_cat text;
begin
  perform public._exigir('ficha_tecnica');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da ficha técnica.'; end if;
  if public._texto(p,'rendimento_qtd') is null and public._texto(p,'rendimento') ~ '^\s*[0-9][0-9.]*(,[0-9]+)?\s*\S' then
    p := p || jsonb_build_object(
      'rendimento_qtd', replace(replace(substring(p->>'rendimento' from '^\s*([0-9][0-9.]*(,[0-9]+)?)'), '.', ''), ',', '.'),
      'rendimento_unidade', coalesce(public._texto(p,'rendimento_unidade'), btrim(regexp_replace(p->>'rendimento', '^\s*[0-9][0-9.]*(,[0-9]+)?\s*', ''))));
  end if;
  if public._texto(p,'rendimento_qtd') is not null and (p->>'rendimento_qtd')::numeric <= 0 then
    raise exception 'O rendimento precisa ser maior que zero.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int <= 0 then
    raise exception 'O tempo da batelada precisa ser maior que zero.';
  end if;
  if (p->>'tolerancia_batelada_min') is not null and (p->>'tolerancia_batelada_min')::int not between 0 and 600 then
    raise exception 'A tolerância precisa ser de 0 a 600 minutos.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int > 1440 then
    raise exception 'O tempo da batelada pode ser no máximo 1440 minutos.';
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) = 0 then
    raise exception 'A ficha técnica precisa de pelo menos 1 ingrediente.';
  end if;
  if public._texto(p,'codigo') is not null and exists (select 1 from public.fichas_tecnicas
       where lower(codigo) = lower(btrim(p->>'codigo')) and id is distinct from v_id) then
    raise exception 'Já existe uma ficha técnica com o código %.', p->>'codigo';
  end if;
  for it in select * from jsonb_array_elements(p->'itens') loop
    v_pid := (it->>'produto_id')::bigint;
    select categoria into v_cat from public.produtos where id = v_pid;
    if v_cat is null or v_cat not in ('materia_prima','embalagem') then
      raise exception 'Ficha técnica só aceita matéria-prima e embalagem (produto %).', v_pid;
    end if;
    if coalesce((it->>'quantidade')::numeric, 0) <= 0 then
      raise exception 'Quantidade do ingrediente precisa ser maior que zero.';
    end if;
    v_q := case when v_cat = 'embalagem' then (it->>'quantidade')::numeric      -- por unidade produzida
                else (it->>'quantidade')::numeric * public._fator(v_pid, it->>'unidade') end;
    v_novos := jsonb_set(v_novos, array[v_pid::text], to_jsonb(coalesce((v_novos->>v_pid::text)::numeric, 0) + v_q));
  end loop;
  if not exists (select 1 from jsonb_object_keys(v_novos) k2 join public.produtos pr on pr.id = k2::bigint where pr.categoria = 'materia_prima') then
    raise exception 'A ficha técnica precisa de pelo menos 1 matéria-prima.';
  end if;

  if v_id is null then
    insert into public.fichas_tecnicas (codigo, nome, produto_final, rendimento, rendimento_qtd, rendimento_unidade, observacao, ativo,
        linha_id, tempo_batelada_min, tolerancia_batelada_min, atualizado_em, atualizado_por, nome_base)
    values (coalesce(btrim(p->>'codigo'), 'R' || lpad((select coalesce(max(id),0)+1 from public.fichas_tecnicas)::text, 3, '0')),
            btrim(p->>'nome'), public._texto(p,'produto_final'), public._texto(p,'rendimento'),
            (public._texto(p,'rendimento_qtd'))::numeric, public._texto(p,'rendimento_unidade'),
            public._texto(p,'observacao'), coalesce((p->>'ativo')::boolean, true),
            (p->>'linha_id')::bigint, (p->>'tempo_batelada_min')::int, (p->>'tolerancia_batelada_min')::int, now(), auth.uid(),
            left(public._texto(p,'nome_base'), 120))
    returning id into v_id;
    select count(*) into v_n from jsonb_object_keys(v_novos);
    v_desc := array[format('Criou a ficha com %s %s', v_n, case when v_n = 1 then 'item' else 'itens' end)];
  else
    select * into v_old from public.fichas_tecnicas where id = v_id for update;
    if not found then raise exception 'Ficha técnica não encontrada.'; end if;
    if public._texto(p,'codigo') is not null and v_old.codigo is distinct from btrim(p->>'codigo') then
      v_desc := v_desc || format('código: "%s" → "%s"', v_old.codigo, btrim(p->>'codigo')); end if;
    if v_old.nome is distinct from btrim(p->>'nome') then
      v_desc := v_desc || format('nome: "%s" → "%s"', v_old.nome, btrim(p->>'nome')); end if;
    if v_old.nome_base is distinct from public.nome_padrao(left(public._texto(p,'nome_base'), 120)) then
      v_desc := v_desc || format('nome da base: "%s" → "%s"', coalesce(v_old.nome_base,''), coalesce(public._texto(p,'nome_base'),'')); end if;
    if v_old.produto_final is distinct from public._texto(p,'produto_final') then
      v_desc := v_desc || format('produto final: "%s" → "%s"', coalesce(v_old.produto_final,''), coalesce(public._texto(p,'produto_final'),'')); end if;
    if v_old.rendimento_qtd is distinct from (public._texto(p,'rendimento_qtd'))::numeric
       or v_old.rendimento_unidade is distinct from public._texto(p,'rendimento_unidade') then
      v_desc := v_desc || format('rendimento por receita: %s %s → %s %s', coalesce(public._fmt(v_old.rendimento_qtd),'–'), coalesce(v_old.rendimento_unidade,''),
                                 coalesce(public._fmt((public._texto(p,'rendimento_qtd'))::numeric),'–'), coalesce(public._texto(p,'rendimento_unidade'),'')); end if;
    if v_old.tempo_batelada_min is distinct from (p->>'tempo_batelada_min')::int then
      v_desc := v_desc || format('tempo da batelada: %s → %s min', coalesce(v_old.tempo_batelada_min::text,'–'), coalesce(p->>'tempo_batelada_min','–')); end if;
    if v_old.tolerancia_batelada_min is distinct from (p->>'tolerancia_batelada_min')::int then
      v_desc := v_desc || format('tolerância da batelada: %s → %s min', coalesce(v_old.tolerancia_batelada_min::text,'–'), coalesce(p->>'tolerancia_batelada_min','–')); end if;
    if v_old.linha_id is distinct from (p->>'linha_id')::bigint then
      v_desc := v_desc || 'mudou a linha de produção'::text; end if;
    if v_old.observacao is distinct from public._texto(p,'observacao') then
      v_desc := v_desc || 'alterou a observação'::text; end if;
    if v_old.ativo is distinct from coalesce((p->>'ativo')::boolean, true) then
      v_desc := v_desc || (case when coalesce((p->>'ativo')::boolean, true) then 'reativou a ficha' else 'desativou a ficha' end); end if;
    update public.fichas_tecnicas set codigo = coalesce(btrim(p->>'codigo'), codigo), nome = btrim(p->>'nome'), produto_final = public._texto(p,'produto_final'),
      rendimento = public._texto(p,'rendimento'), rendimento_qtd = (public._texto(p,'rendimento_qtd'))::numeric,
      rendimento_unidade = public._texto(p,'rendimento_unidade'), observacao = public._texto(p,'observacao'),
      linha_id = (p->>'linha_id')::bigint, tempo_batelada_min = (p->>'tempo_batelada_min')::int, tolerancia_batelada_min = (p->>'tolerancia_batelada_min')::int,
      ativo = coalesce((p->>'ativo')::boolean, true), atualizado_em = now(), atualizado_por = auth.uid(),
      nome_base = left(public._texto(p,'nome_base'), 120)
    where id = v_id;
    for r in select fi.id, fi.produto_id, fi.quantidade, pr.descricao, pr.unidade_estoque, pr.categoria
               from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = v_id order by fi.id loop
      if not (v_novos ? r.produto_id::text) then
        delete from public.ficha_itens where id = r.id;
        v_desc := v_desc || format('retirou %s (%s %s)', r.descricao, public._fmt(r.quantidade),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, r.quantidade) end);
      elsif abs((v_novos->>r.produto_id::text)::numeric - r.quantidade) > 0.00005 then
        update public.ficha_itens set quantidade = (v_novos->>r.produto_id::text)::numeric where id = r.id;
        v_desc := v_desc || format('%s: %s → %s %s', r.descricao, public._fmt(r.quantidade),
                                   public._fmt((v_novos->>r.produto_id::text)::numeric),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, (v_novos->>r.produto_id::text)::numeric) end);
      end if;
      v_novos := v_novos - r.produto_id::text;
    end loop;
  end if;
  for k, v in select key, value from jsonb_each_text(v_novos) loop
    insert into public.ficha_itens (ficha_id, produto_id, quantidade) values (v_id, k::bigint, v::numeric);
    if v_old.id is not null then
      select * into v_pr from public.produtos where id = k::bigint;
      v_desc := v_desc || format('incluiu %s (%s %s)', v_pr.descricao, public._fmt(v::numeric),
                                 case when v_pr.categoria = 'embalagem' then 'por unidade produzida' else public._un(v_pr.unidade_estoque, v::numeric) end);
    end if;
  end loop;
  if coalesce(array_length(v_desc, 1), 0) > 0 then
    insert into public.fichas_historico (ficha_id, usuario_id, descricao)
    values (v_id, auth.uid(), array_to_string(v_desc, '; '));
  end if;
  perform public._mistura_da_ficha(v_id);
  return v_id;
end $function$;
revoke execute on function public.salvar_ficha(jsonb) from public, anon;
grant execute on function public.salvar_ficha(jsonb) to authenticated;

-- 3. AVISO DA PESAGEM confirmado com a senha da operadora (tablet da balança)
create or replace function public.confirmar_avisos_pesagem(p jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_n int; v_oper bigint := nullif(p->>'operador_id', '')::bigint;
begin
  perform public._exigir('saida_receita');
  -- v2.29: no tablet da balança, quem viu o aviso confirma com a senha de 6 números
  if v_oper is not null and not public._operador_ok_area(v_oper, p->>'pin', 'pesagem') then
    raise exception 'Senha incorreta (ou esta pessoa não trabalha na balança).';
  end if;
  if jsonb_typeof(coalesce(p->'ids', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'ids') > 500 then raise exception 'Lista inválida.'; end if;
  update public.avisos_producao set ciente_em = now(), ciente_por = auth.uid(), ciente_operador_id = v_oper
   where ciente_em is null and setor = 'pesagem'
     and id in (select (x)::bigint from jsonb_array_elements_text(p->'ids') x);
  get diagnostics v_n = row_count;
  return v_n;
end $function$;
revoke execute on function public.confirmar_avisos_pesagem(jsonb) from public, anon;
grant execute on function public.confirmar_avisos_pesagem(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.29.0', 'Programação por PA ou PI (destino), nome da base na ficha, aviso da pesagem com a operadora')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Programação com destino (produto comercial)' as verificacao,
       case when exists (select 1 from information_schema.columns where table_name = 'programacoes' and column_name = 'produto_comercial_id') then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Ficha com nome da base',
       case when exists (select 1 from information_schema.columns where table_name = 'fichas_tecnicas' and column_name = 'nome_base')
             and pg_get_functiondef('public.salvar_ficha(jsonb)'::regprocedure) like '%nome_base = left(%' then 'OK' else 'ATENÇÃO' end
union all
select 'Aviso da pesagem aceita a operadora',
       case when pg_get_functiondef('public.confirmar_avisos_pesagem(jsonb)'::regprocedure) like '%ciente_operador_id = v_oper%' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.29.0') then 'OK (2.29.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Artas · atualização do banco v2.30 · CÉLULAS PRODUTIVAS + ESTRUTURA DO PRODUTO (cascata de PIs) · idempotente
-- Decisões do dono (29/11/2026):
--  · CÉLULA PRODUTIVA = setor que faz um PI (Pesagem, Prod_Massas, Prod_Pão de Alho...). Cadastro flexível.
--  · Cada PI (ficha técnica) diz em que célula é feito. Um PI pode ter matérias-primas E outros PIs (quantos níveis
--    forem precisos). Ex.: Massa bisnaguinha 250g (Prod_Massas) = 1 Base bisnaguinha 250g (Pesagem) + farinha +
--    fermento + água + gelo. A sequência sai da própria estrutura (a base vai para quem faz a massa).
--  · A pesagem pesa a ficha da BASE; a masseira consome 1 base + os itens da massa. Fichas no modelo antigo (sem PI
--    dentro) continuam funcionando como antes.
-- Nenhum dado é apagado.
-- =====================================================================

-- 1. CÉLULAS PRODUTIVAS
create table if not exists public.celulas (
  id         bigint generated always as identity primary key,
  nome       text not null,
  descricao  text,
  local_id   bigint references public.locais(id),          -- onde fica o que ela produz
  area       text check (area is null or area in ('pesagem','masseira')),   -- tela/operadores que já existem (balança, masseiras)
  ordem      integer not null default 0,
  ativa      boolean not null default true,
  criado_em  timestamptz not null default now(),
  constraint celulas_nome_unico unique (nome),
  constraint celulas_nome_tam check (char_length(nome) between 2 and 60),
  constraint celulas_desc_tam check (descricao is null or char_length(descricao) <= 300)
);
alter table public.celulas enable row level security;
alter table public.celulas force row level security;
revoke all on public.celulas from public, anon, authenticated;
grant select on public.celulas to authenticated;
drop policy if exists leitura on public.celulas;
create policy leitura on public.celulas for select to authenticated using (public.usuario_ativo());
drop trigger if exists aud on public.celulas;
create trigger aud after insert or update or delete on public.celulas for each row execute function public.auditar();

insert into public.celulas (nome, descricao, local_id, area, ordem)
select 'Pesagem', 'Pesa os pós e faz a BASE (balde) de cada massa', (select id from public.locais where tipo = 'pesagem' order by id limit 1), 'pesagem', 1
where not exists (select 1 from public.celulas where nome = 'Pesagem');
insert into public.celulas (nome, descricao, local_id, area, ordem)
select 'Prod_Massas', 'Junta a base com farinha, fermento, água e gelo e faz a MASSA (batelada)', (select id from public.locais where tipo = 'maceiras' order by id limit 1), 'masseira', 2
where not exists (select 1 from public.celulas where nome = 'Prod_Massas');
insert into public.celulas (nome, descricao, ordem)
select 'Prod_Pão de Alho', 'Recheio e montagem do pão de alho (entra depois)', 3
where not exists (select 1 from public.celulas where nome = 'Prod_Pão de Alho');

create or replace function public.salvar_celula(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := nullif(p->>'id', '')::bigint; v_nome text := btrim(coalesce(p->>'nome', ''));
        v_local bigint := nullif(p->>'local_id', '')::bigint;
begin
  perform public._exigir('producao_config');   -- administrador, engenharia e gestor da produção
  if char_length(v_nome) < 2 or char_length(v_nome) > 60 then raise exception 'Informe o nome da célula (2 a 60 letras).'; end if;
  if v_local is not null and not exists (select 1 from public.locais where id = v_local) then raise exception 'Local não encontrado.'; end if;
  if exists (select 1 from public.celulas where lower(nome) = lower(v_nome) and id is distinct from v_id) then raise exception 'Já existe uma célula com esse nome.'; end if;
  if v_id is null then
    insert into public.celulas (nome, descricao, local_id, ordem, ativa)
    values (v_nome, left(nullif(btrim(coalesce(p->>'descricao','')), ''), 300), v_local,
            coalesce((p->>'ordem')::int, (select coalesce(max(ordem),0)+1 from public.celulas)), coalesce((p->>'ativa')::boolean, true))
    returning id into v_id;
  else
    update public.celulas set nome = v_nome, descricao = left(nullif(btrim(coalesce(p->>'descricao','')), ''), 300), local_id = v_local,
           ordem = coalesce((p->>'ordem')::int, ordem), ativa = coalesce((p->>'ativa')::boolean, ativa)
     where id = v_id;
    if not found then raise exception 'Célula não encontrada.'; end if;
  end if;
  return v_id;
end $$;
revoke execute on function public.salvar_celula(jsonb) from public, anon;
grant execute on function public.salvar_celula(jsonb) to authenticated;

-- 2. CADA PI (FICHA) DIZ EM QUE CÉLULA É FEITO
alter table public.fichas_tecnicas add column if not exists celula_id bigint references public.celulas(id);
create index if not exists fichas_celula on public.fichas_tecnicas (celula_id);

-- 3. FICHAS ABAIXO de uma ficha (todos os níveis; protege contra laço)
create or replace function public._fichas_abaixo(p_ficha bigint)
returns bigint[] language sql stable security definer set search_path = public, pg_temp as $$
  with recursive arv(fid, nivel) as (
    select p_ficha, 0
    union
    select pr.ficha_id, a.nivel + 1 from arv a
      join public.ficha_itens fi on fi.ficha_id = a.fid
      join public.produtos pr on pr.id = fi.produto_id and pr.categoria = 'intermediario' and pr.ficha_id is not null
     where a.nivel < 20
  )
  select coalesce(array_agg(distinct fid) filter (where fid <> p_ficha), '{}') from arv
$$;
revoke execute on function public._fichas_abaixo(bigint) from public, anon, authenticated;

-- 4. A BASE de uma ficha é o PI que está nos ingredientes dela (modelo antigo: a própria mistura)
create or replace function public._mistura_da_ficha(p_ficha bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint; f public.fichas_tecnicas; v_nome text;
begin
  -- v2.30 ESTRUTURA EM CASCATA: se a ficha (ex.: a MASSA) tem um PI entre os ingredientes, a "base" dela É esse PI
  -- (ex.: "Base bisnaguinha 250g", feita na Pesagem). Pesagem, transferência e masseira usam esse produto.
  select fi.produto_id into v_id from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
   where fi.ficha_id = p_ficha and pr.categoria = 'intermediario' order by fi.id limit 1;
  if v_id is not null then return v_id; end if;
  select id into v_id from public.produtos where ficha_id = p_ficha and categoria = 'intermediario';
  select * into f from public.fichas_tecnicas where id = p_ficha;
  -- v2.30: ficha com célula = o próprio PI (o produto leva o nome da ficha); sem célula (modelo antigo): "Base – <massa>"
  v_nome := case when f.celula_id is not null then f.nome else coalesce(nullif(btrim(f.nome_base), ''), 'Base – ' || f.nome) end;
  if v_id is not null then
    update public.produtos set descricao = v_nome, grupo = 'Base', ativo = f.ativo
     where id = v_id and (descricao <> v_nome or grupo is distinct from 'Base' or ativo <> f.ativo);
    return v_id;
  end if;
  insert into public.produtos (codigo, descricao, categoria, grupo, unidade_estoque, controla_estoque, baixa_producao, baixa_requisicao,
                               local_padrao_id, ficha_id, ativo, observacao)
  values ('MIS-' || f.codigo, v_nome, 'intermediario', 'Base', 'un', true, true, false,
          public._local_tipo('pesagem'), p_ficha, f.ativo, 'Produto intermediário: 1 un = 1 base pesada (balde). Criado pelo sistema.')
  on conflict (codigo) do nothing
  returning id into v_id;
  if v_id is null then select id into v_id from public.produtos where codigo = 'MIS-' || f.codigo; end if;
  return v_id;
end $function$;
revoke execute on function public._mistura_da_ficha(bigint) from public, anon, authenticated;

-- 5. SALVAR FICHA: célula + PIs como ingrediente (sem laço)
create or replace function public.salvar_ficha(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_old public.fichas_tecnicas; it jsonb; r record;
        v_novos jsonb := '{}'::jsonb; v_desc text[] := '{}'; v_pid bigint; v_q numeric;
        k text; v text; v_pr public.produtos; v_n int := 0; v_cat text;
        v_cel bigint := nullif(p->>'celula_id', '')::bigint; v_sub bigint;
begin
  perform public._exigir('ficha_tecnica');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da ficha técnica.'; end if;
  if public._texto(p,'rendimento_qtd') is null and public._texto(p,'rendimento') ~ '^\s*[0-9][0-9.]*(,[0-9]+)?\s*\S' then
    p := p || jsonb_build_object(
      'rendimento_qtd', replace(replace(substring(p->>'rendimento' from '^\s*([0-9][0-9.]*(,[0-9]+)?)'), '.', ''), ',', '.'),
      'rendimento_unidade', coalesce(public._texto(p,'rendimento_unidade'), btrim(regexp_replace(p->>'rendimento', '^\s*[0-9][0-9.]*(,[0-9]+)?\s*', ''))));
  end if;
  if public._texto(p,'rendimento_qtd') is not null and (p->>'rendimento_qtd')::numeric <= 0 then
    raise exception 'O rendimento precisa ser maior que zero.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int <= 0 then
    raise exception 'O tempo da batelada precisa ser maior que zero.';
  end if;
  if (p->>'tolerancia_batelada_min') is not null and (p->>'tolerancia_batelada_min')::int not between 0 and 600 then
    raise exception 'A tolerância precisa ser de 0 a 600 minutos.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int > 1440 then
    raise exception 'O tempo da batelada pode ser no máximo 1440 minutos.';
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) = 0 then
    raise exception 'A ficha técnica precisa de pelo menos 1 ingrediente.';
  end if;
  if public._texto(p,'codigo') is not null and exists (select 1 from public.fichas_tecnicas
       where lower(codigo) = lower(btrim(p->>'codigo')) and id is distinct from v_id) then
    raise exception 'Já existe uma ficha técnica com o código %.', p->>'codigo';
  end if;
  if v_cel is not null and not exists (select 1 from public.celulas where id = v_cel) then raise exception 'Célula produtiva não encontrada.'; end if;
  for it in select * from jsonb_array_elements(p->'itens') loop
    v_pid := (it->>'produto_id')::bigint;
    select categoria, ficha_id into v_cat, v_sub from public.produtos where id = v_pid;
    -- v2.30: além de matéria-prima e embalagem, um PI (produto intermediário de outra ficha) pode ser ingrediente
    if v_cat is null or v_cat not in ('materia_prima','embalagem','intermediario') then
      raise exception 'Ficha técnica só aceita matéria-prima, embalagem ou PI (produto %).', v_pid;
    end if;
    if v_cat = 'intermediario' then
      if v_sub is null then raise exception 'Este PI não tem ficha técnica.'; end if;
      if v_id is not null and (v_sub = v_id or v_id = any(public._fichas_abaixo(v_sub))) then
        raise exception 'Um PI não pode conter ele mesmo (a estrutura ficaria sem fim).';
      end if;
    end if;
    if coalesce((it->>'quantidade')::numeric, 0) <= 0 then
      raise exception 'Quantidade do ingrediente precisa ser maior que zero.';
    end if;
    v_q := case when v_cat = 'embalagem' then (it->>'quantidade')::numeric      -- por unidade produzida
                else (it->>'quantidade')::numeric * public._fator(v_pid, it->>'unidade') end;
    v_novos := jsonb_set(v_novos, array[v_pid::text], to_jsonb(coalesce((v_novos->>v_pid::text)::numeric, 0) + v_q));
  end loop;
  if not exists (select 1 from jsonb_object_keys(v_novos) k2 join public.produtos pr on pr.id = k2::bigint where pr.categoria in ('materia_prima','intermediario')) then
    raise exception 'A ficha técnica precisa de pelo menos 1 matéria-prima ou PI.';
  end if;

  if v_id is null then
    insert into public.fichas_tecnicas (codigo, nome, produto_final, rendimento, rendimento_qtd, rendimento_unidade, observacao, ativo,
        linha_id, tempo_batelada_min, tolerancia_batelada_min, atualizado_em, atualizado_por, nome_base, celula_id)
    values (coalesce(btrim(p->>'codigo'), 'R' || lpad((select coalesce(max(id),0)+1 from public.fichas_tecnicas)::text, 3, '0')),
            btrim(p->>'nome'), public._texto(p,'produto_final'), public._texto(p,'rendimento'),
            (public._texto(p,'rendimento_qtd'))::numeric, public._texto(p,'rendimento_unidade'),
            public._texto(p,'observacao'), coalesce((p->>'ativo')::boolean, true),
            (p->>'linha_id')::bigint, (p->>'tempo_batelada_min')::int, (p->>'tolerancia_batelada_min')::int, now(), auth.uid(),
            left(public._texto(p,'nome_base'), 120), v_cel)
    returning id into v_id;
    select count(*) into v_n from jsonb_object_keys(v_novos);
    v_desc := array[format('Criou a ficha com %s %s', v_n, case when v_n = 1 then 'item' else 'itens' end)];
  else
    select * into v_old from public.fichas_tecnicas where id = v_id for update;
    if not found then raise exception 'Ficha técnica não encontrada.'; end if;
    if public._texto(p,'codigo') is not null and v_old.codigo is distinct from btrim(p->>'codigo') then
      v_desc := v_desc || format('código: "%s" → "%s"', v_old.codigo, btrim(p->>'codigo')); end if;
    if v_old.nome is distinct from btrim(p->>'nome') then
      v_desc := v_desc || format('nome: "%s" → "%s"', v_old.nome, btrim(p->>'nome')); end if;
    if v_old.celula_id is distinct from v_cel then
      v_desc := v_desc || format('célula: "%s" → "%s"', coalesce((select nome from public.celulas where id = v_old.celula_id),'–'),
                                 coalesce((select nome from public.celulas where id = v_cel),'–')); end if;
    if v_old.nome_base is distinct from public.nome_padrao(left(public._texto(p,'nome_base'), 120)) then
      v_desc := v_desc || format('nome da base: "%s" → "%s"', coalesce(v_old.nome_base,''), coalesce(public._texto(p,'nome_base'),'')); end if;
    if v_old.produto_final is distinct from public._texto(p,'produto_final') then
      v_desc := v_desc || format('produto final: "%s" → "%s"', coalesce(v_old.produto_final,''), coalesce(public._texto(p,'produto_final'),'')); end if;
    if v_old.rendimento_qtd is distinct from (public._texto(p,'rendimento_qtd'))::numeric
       or v_old.rendimento_unidade is distinct from public._texto(p,'rendimento_unidade') then
      v_desc := v_desc || format('rendimento por receita: %s %s → %s %s', coalesce(public._fmt(v_old.rendimento_qtd),'–'), coalesce(v_old.rendimento_unidade,''),
                                 coalesce(public._fmt((public._texto(p,'rendimento_qtd'))::numeric),'–'), coalesce(public._texto(p,'rendimento_unidade'),'')); end if;
    if v_old.tempo_batelada_min is distinct from (p->>'tempo_batelada_min')::int then
      v_desc := v_desc || format('tempo da batelada: %s → %s min', coalesce(v_old.tempo_batelada_min::text,'–'), coalesce(p->>'tempo_batelada_min','–')); end if;
    if v_old.tolerancia_batelada_min is distinct from (p->>'tolerancia_batelada_min')::int then
      v_desc := v_desc || format('tolerância da batelada: %s → %s min', coalesce(v_old.tolerancia_batelada_min::text,'–'), coalesce(p->>'tolerancia_batelada_min','–')); end if;
    if v_old.linha_id is distinct from (p->>'linha_id')::bigint then
      v_desc := v_desc || 'mudou a linha de produção'::text; end if;
    if v_old.observacao is distinct from public._texto(p,'observacao') then
      v_desc := v_desc || 'alterou a observação'::text; end if;
    if v_old.ativo is distinct from coalesce((p->>'ativo')::boolean, true) then
      v_desc := v_desc || (case when coalesce((p->>'ativo')::boolean, true) then 'reativou a ficha' else 'desativou a ficha' end); end if;
    update public.fichas_tecnicas set codigo = coalesce(btrim(p->>'codigo'), codigo), nome = btrim(p->>'nome'), produto_final = public._texto(p,'produto_final'),
      rendimento = public._texto(p,'rendimento'), rendimento_qtd = (public._texto(p,'rendimento_qtd'))::numeric,
      rendimento_unidade = public._texto(p,'rendimento_unidade'), observacao = public._texto(p,'observacao'),
      linha_id = (p->>'linha_id')::bigint, tempo_batelada_min = (p->>'tempo_batelada_min')::int, tolerancia_batelada_min = (p->>'tolerancia_batelada_min')::int,
      ativo = coalesce((p->>'ativo')::boolean, true), atualizado_em = now(), atualizado_por = auth.uid(),
      nome_base = left(public._texto(p,'nome_base'), 120), celula_id = v_cel
    where id = v_id;
    for r in select fi.id, fi.produto_id, fi.quantidade, pr.descricao, pr.unidade_estoque, pr.categoria
               from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = v_id order by fi.id loop
      if not (v_novos ? r.produto_id::text) then
        delete from public.ficha_itens where id = r.id;
        v_desc := v_desc || format('retirou %s (%s %s)', r.descricao, public._fmt(r.quantidade),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, r.quantidade) end);
      elsif abs((v_novos->>r.produto_id::text)::numeric - r.quantidade) > 0.00005 then
        update public.ficha_itens set quantidade = (v_novos->>r.produto_id::text)::numeric where id = r.id;
        v_desc := v_desc || format('%s: %s → %s %s', r.descricao, public._fmt(r.quantidade),
                                   public._fmt((v_novos->>r.produto_id::text)::numeric),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, (v_novos->>r.produto_id::text)::numeric) end);
      end if;
      v_novos := v_novos - r.produto_id::text;
    end loop;
  end if;
  for k, v in select key, value from jsonb_each_text(v_novos) loop
    insert into public.ficha_itens (ficha_id, produto_id, quantidade) values (v_id, k::bigint, v::numeric);
    if v_old.id is not null then
      select * into v_pr from public.produtos where id = k::bigint;
      v_desc := v_desc || format('incluiu %s (%s %s)', v_pr.descricao, public._fmt(v::numeric),
                                 case when v_pr.categoria = 'embalagem' then 'por unidade produzida' else public._un(v_pr.unidade_estoque, v::numeric) end);
    end if;
  end loop;
  if coalesce(array_length(v_desc, 1), 0) > 0 then
    insert into public.fichas_historico (ficha_id, usuario_id, descricao)
    values (v_id, auth.uid(), array_to_string(v_desc, '; '));
  end if;
  perform public._mistura_da_ficha(v_id);
  return v_id;
end $function$;
revoke execute on function public.salvar_ficha(jsonb) from public, anon;
grant execute on function public.salvar_ficha(jsonb) to authenticated;

-- 6. PESAGEM pesa a ficha da BASE (estrutura em cascata)
create or replace function public.registrar_producao(p jsonb)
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
    if v_ficha is null then v_ficha := v_prog.ficha_id; end if;
    if v_ficha <> v_prog.ficha_id then raise exception 'A receita não confere com a programação.'; end if;
    if not v_alt and v_prog.itens_alterados is not null then v_alt := true; v_itens := v_prog.itens_alterados; end if;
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
end $function$;
revoke execute on function public.registrar_producao(jsonb) from public, anon;
grant execute on function public.registrar_producao(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.30.0', 'Células produtivas e estrutura do produto em cascata (PI dentro de PI)')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Células produtivas protegidas (RLS) e cadastradas' as verificacao,
       case when exists (select 1 from pg_class where relname = 'celulas' and relrowsecurity and relforcerowsecurity)
             and (select count(*) from public.celulas where nome in ('Pesagem','Prod_Massas','Prod_Pão de Alho')) = 3 then 'OK (3)' else 'ATENÇÃO' end as resultado
union all
select 'Ficha com célula e PI como ingrediente',
       case when exists (select 1 from information_schema.columns where table_name = 'fichas_tecnicas' and column_name = 'celula_id')
             and pg_get_functiondef('public.salvar_ficha(jsonb)'::regprocedure) like '%_fichas_abaixo(v_sub)%' then 'OK' else 'ATENÇÃO' end
union all
select 'Pesagem segue a ficha da base',
       case when pg_get_functiondef('public.registrar_producao(jsonb)'::regprocedure) like '%fi.ficha_id = v_base%' then 'OK' else 'ATENÇÃO' end
union all
select 'Ninguém grava direto nas células',
       case when has_table_privilege('authenticated', 'public.celulas', 'insert') or has_table_privilege('authenticated', 'public.celulas', 'update') then 'ATENÇÃO' else 'OK' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.30.0') then 'OK (2.30.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Artas · atualização do banco v2.31 · AVISO DA MASSEIRA SÓ DEPOIS DA PESAGEM · idempotente
-- Decisões do dono (30/11/2026):
--  · Aviso de mudança só quando a produção muda NO DECORRER DO DIA (programação de hoje). Mudança para outro dia
--    não avisa ninguém: a pessoa já começa o dia com a programação certa. (O banco já fazia assim; mantido.)
--  · A ordem dos avisos segue o caminho da produção: primeiro a PESAGEM; a MASSEIRA (próxima célula) só recebe o
--    aviso quando a pesagem ENVIA a base daquela produção. Até lá o aviso da masseira fica GUARDADO.
--  · Se a produção é cancelada ou sai da masseira antes de a base ser enviada, a masseira nem fica sabendo
--    (não havia nada chegando para ela). Recado do PCP para o padeiro continua imediato.
-- Nenhum dado é apagado.
-- =====================================================================

-- 1. AVISO GUARDADO: liberado_em vazio = ainda esperando a pesagem enviar a base
-- (na 1ª vez, os avisos que já existem entram como liberados; rodar de novo não mexe em nada)
alter table public.avisos_producao add column if not exists liberado_em timestamptz default now();
create index if not exists avisos_producao_guardados on public.avisos_producao (programacao_id) where liberado_em is null;

-- a pesagem já enviou (ou a masseira já recebeu) alguma base desta programação?
create or replace function public._base_enviada(p_prog bigint)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select p_prog is not null and exists (
    select 1 from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
     where ti.programacao_id = p_prog and t.situacao in ('enviada', 'recebida'))
$$;
revoke execute on function public._base_enviada(bigint) from public, anon, authenticated;

-- 2. AVISO AUTOMÁTICO DA PROGRAMAÇÃO (mesmo de antes; a parte da masseira espera a base ser enviada)
create or replace function public._aviso_programacao()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_ficha text; v_mac_old text; v_mac_new text; v_q text; v_lote boolean := coalesce(current_setting('pss.reordenando', true), '') = '1';
        v_env boolean; v_lib timestamptz; v_mov int := 0;
begin
  if new.data is distinct from public._hoje() then return new; end if;              -- só a produção do dia
  select upper(nome) into v_ficha from public.fichas_tecnicas where id = new.ficha_id;
  v_q := trim(to_char(new.quantidade, 'FM999990.##')); v_q := rtrim(v_q, '.');
  v_env := tg_op = 'UPDATE' and public._base_enviada(new.id);
  v_lib := case when v_env then now() end;                                          -- null = guardado até a base sair
  if tg_op = 'INSERT' then
    if new.situacao = 'ativa' then
      if new.maceira_id is not null then
        insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe, liberado_em) values (new.maceira_id, new.id, 'nova',
          format('NOVA produção: %s (%s bateladas), em %sº lugar.', v_ficha, v_q, coalesce(new.prioridade::text, '?')),
          public._texto_ordem_masseira(new.maceira_id, new.data), null);
      end if;
      insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe) values ('pesagem', new.id, 'nova',
        format('NOVA produção para pesar: %s (%s receitas).', v_ficha, v_q), public._texto_ordem_pesagem(new.data));
    end if;
    return new;
  end if;
  if new.finalizada_em is not null and old.finalizada_em is null then return new; end if;   -- finalização não é mudança
  if new.situacao = 'cancelada' and old.situacao is distinct from 'cancelada' then
    if old.maceira_id is not null and v_env then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (old.maceira_id, new.id, 'retirada',
        format('CANCELADA: %s não é mais para fazer.', v_ficha));
    end if;
    -- nada chegou ainda: os avisos guardados desta produção nunca serão liberados (a base não vai sair)
    insert into public.avisos_producao (setor, programacao_id, tipo, texto) values ('pesagem', new.id, 'retirada',
      format('CANCELADA: %s não é mais para pesar.', v_ficha));
    return new;
  end if;
  if new.situacao <> 'ativa' then return new; end if;
  if new.maceira_id is distinct from old.maceira_id then
    select nome into v_mac_old from public.maceiras where id = old.maceira_id;
    select nome into v_mac_new from public.maceiras where id = new.maceira_id;
    if old.maceira_id is not null and v_env then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto) values (old.maceira_id, new.id, 'masseira',
        format('SAIU daqui: %s foi para %s.', v_ficha, coalesce(v_mac_new, 'outra masseira')));
    end if;
    if not v_env and new.maceira_id is not null then   -- avisos guardados da masseira antiga passam para a nova
      update public.avisos_producao set maceira_id = new.maceira_id
       where programacao_id = new.id and setor = 'masseira' and liberado_em is null and ciente_em is null;
      get diagnostics v_mov = row_count;
    end if;
    if new.maceira_id is not null and (v_env or v_mov = 0) then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, liberado_em) values (new.maceira_id, new.id, 'masseira',
        format('VEIO para cá: %s (%s bateladas), em %sº lugar%s.', v_ficha, v_q, coalesce(new.prioridade::text, '?'),
               case when v_mac_old is not null then ', vindo da ' || v_mac_old else '' end), v_lib);
    end if;
    return new;
  end if;
  if not v_lote and new.maceira_id is not null and new.prioridade is distinct from old.prioridade then
    insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe, liberado_em) values (new.maceira_id, new.id, 'ordem',
      case when new.prioridade = 1 then format('%s passou para o 1º lugar: PRIORIDADE MÁXIMA.', v_ficha)
           else format('%s passou de %sº para %sº lugar.', v_ficha, coalesce(old.prioridade::text, '?'), coalesce(new.prioridade::text, '?')) end,
      public._texto_ordem_masseira(new.maceira_id, new.data), v_lib);
  end if;
  if new.maceira_id is not null and new.quantidade is distinct from old.quantidade then
    insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, liberado_em) values (new.maceira_id, new.id, 'quantidade',
      format('QUANTIDADE mudou: %s agora são %s bateladas (antes %s).', v_ficha, v_q, rtrim(trim(to_char(old.quantidade, 'FM999990.##')), '.')), v_lib);
  end if;
  return new;
end $$;
revoke execute on function public._aviso_programacao() from public, anon, authenticated;

-- 3. MUDANÇA DE ORDEM PELO QUADRO: um aviso por fila (igual a antes); o da masseira espera a base
create or replace function public._avisar_nova_ordem(p_antes jsonb, p_setor text)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_hoje date := public._hoje(); r record; v_n int := 0; v_txt text; v_prim bigint; v_env boolean;
begin
  for r in
    select g.maceira_id mac from public.programacoes g
     where p_setor = 'masseira' and g.id in (select k::bigint from jsonb_object_keys(p_antes) k)
       and g.data = v_hoje and g.maceira_id is not null and g.situacao = 'ativa'
    union
    select null::bigint where p_setor = 'pesagem'
  loop
    with mud as (
      select g.id, upper(f.nome) nome,
             case when p_setor = 'pesagem' then g.prioridade_pesagem else g.prioridade end nova,
             (p_antes -> g.id::text ->> 'p')::int velha
        from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
       where g.id in (select k::bigint from jsonb_object_keys(p_antes) k) and g.data = v_hoje and g.situacao = 'ativa'
         and (p_setor = 'pesagem' or (g.maceira_id = r.mac and (p_antes -> g.id::text ->> 'm')::bigint is not distinct from r.mac))),
    m2 as (select * from mud where nova is distinct from velha and velha is not null),
    esc as (
      select * from m2 where nova < velha and (select count(*) from m2 where nova < velha) = 1
      union all
      select * from m2 where nova > velha and (select count(*) from m2 where nova < velha) <> 1 and (select count(*) from m2 where nova > velha) = 1
      union all
      select * from m2 where nova < velha and (select count(*) from m2 where nova < velha) > 1 and (select count(*) from m2 where nova > velha) <> 1)
    select left(string_agg(case when nova = 1 then nome || ' passou para o 1º lugar: PRIORIDADE MÁXIMA.'
                                else nome || ' passou de ' || velha || 'º para ' || nova || 'º lugar.' end, ' ' order by nova), 500),
           min(id), bool_or(public._base_enviada(id))
      into v_txt, v_prim, v_env from esc;
    if v_txt is not null then
      if p_setor = 'pesagem' then
        insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe)
        values ('pesagem', v_prim, 'ordem', v_txt, public._texto_ordem_pesagem(v_hoje));
      else
        insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe, liberado_em)
        values (r.mac, v_prim, 'ordem', v_txt, public._texto_ordem_masseira(r.mac, v_hoje), case when v_env then now() end);
      end if;
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;
revoke execute on function public._avisar_nova_ordem(jsonb, text) from public, anon, authenticated;

-- 4. URGENTE: 1º lugar na pesagem E na masseira (igual a antes); o aviso da masseira espera a base
create or replace function public.programacao_urgente(p_id bigint)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare v public.programacoes; v_nome text;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' or v.finalizada_em is not null then raise exception 'Esta produção não está aberta.'; end if;
  select upper(nome) into v_nome from public.fichas_tecnicas where id = v.ficha_id;
  perform set_config('pss.reordenando', '1', true);
  with o as (select g.id, row_number() over (order by case when g.id = p_id then 0 else 1 end, g.prioridade_pesagem nulls last, g.id) n
               from public.programacoes g where g.data = v.data and g.situacao = 'ativa' and g.finalizada_em is null)
  update public.programacoes g set prioridade_pesagem = least(o.n, 9999), atualizado_em = now(), atualizado_por = auth.uid()
    from o where o.id = g.id and g.prioridade_pesagem is distinct from least(o.n, 9999);
  if v.maceira_id is not null then
    with o as (select g.id, row_number() over (order by case when g.id = p_id then 0 else 1 end, g.prioridade nulls last, g.id) n
                 from public.programacoes g where g.data = v.data and g.maceira_id = v.maceira_id and g.situacao = 'ativa' and g.finalizada_em is null)
    update public.programacoes g set prioridade = least(o.n, 9999), atualizado_em = now(), atualizado_por = auth.uid()
      from o where o.id = g.id and g.prioridade is distinct from least(o.n, 9999);
  end if;
  perform set_config('pss.reordenando', '', true);
  if v.data = public._hoje() then
    if v.maceira_id is not null then
      insert into public.avisos_producao (maceira_id, programacao_id, tipo, texto, detalhe, liberado_em) values (v.maceira_id, p_id, 'urgente',
        format('URGENTE: %s passou para o 1º lugar. PRIORIDADE MÁXIMA.', v_nome), public._texto_ordem_masseira(v.maceira_id, v.data),
        case when public._base_enviada(p_id) then now() end);
    end if;
    insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe) values ('pesagem', p_id, 'urgente',
      format('URGENTE: pese %s primeiro. PRIORIDADE MÁXIMA.', v_nome), public._texto_ordem_pesagem(v.data));
  end if;
  return true;
end $$;
revoke execute on function public.programacao_urgente(bigint) from public, anon;
grant execute on function public.programacao_urgente(bigint) to authenticated;

-- 5. A PESAGEM ENVIOU A BASE: libera os avisos guardados daquela produção para a masseira
create or replace function public._liberar_avisos_envio()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.situacao = 'enviada' and old.situacao is distinct from 'enviada' then
    update public.avisos_producao a set liberado_em = now()
     where a.liberado_em is null and a.ciente_em is null and a.setor = 'masseira'
       and a.programacao_id in (select ti.programacao_id from public.transferencia_itens ti
                                 where ti.transferencia_id = new.id and ti.programacao_id is not null);
  end if;
  return new;
end $$;
revoke execute on function public._liberar_avisos_envio() from public, anon, authenticated;
drop trigger if exists liberar_avisos_envio on public.transferencias;
create trigger liberar_avisos_envio after update of situacao on public.transferencias
  for each row execute function public._liberar_avisos_envio();

insert into public.versao_banco (versao, descricao)
values ('2.31.0', 'Aviso da masseira só depois que a pesagem envia a base; avisos só da produção do dia')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Aviso guardado até a pesagem enviar' as verificacao,
       case when exists (select 1 from information_schema.columns where table_name = 'avisos_producao' and column_name = 'liberado_em')
             and pg_get_functiondef('public._aviso_programacao()'::regprocedure) like '%_base_enviada(new.id)%' then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Envio da base libera o aviso da masseira',
       case when exists (select 1 from pg_trigger where tgname = 'liberar_avisos_envio' and not tgisinternal) then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.31.0') then 'OK (2.31.0)' else 'ATENÇÃO' end;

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

-- =====================================================================
-- Artas · atualização do banco v2.38 · DIA QUE PASSOU, PASSOU · idempotente
-- Decisão do dono (30/11/2026):
--  · A pesagem e as células produtivas (masseiras) trabalham SEMPRE no dia de hoje: não pesam nem iniciam batelada
--    em programação de um dia que já passou (mesmo que o engenheiro ainda não tenha finalizado o dia).
--  · O dia de hoje nunca trava por causa de ontem. A pendência de ontem é só do engenheiro ("Finalizar o dia",
--    v2.37: ele confere como o dia terminou e dá o OK; fica registrado quem e quando).
--  · Batelada que JÁ ESTAVA batendo continua podendo ser finalizada (produção em andamento nunca se perde).
--  · Base fora da programação (com motivo) continua como antes.
-- Só acrescenta a trava em registrar_producao e iniciar_batelada (o resto das funções é igual à v2.37).
-- Nenhum dado é apagado.
-- =====================================================================

-- 1. PESAGEM: não pesa em programação de dia que já passou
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
end $function$;

-- 2. MASSEIRA: não inicia batelada em programação de dia que já passou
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
    raise exception 'Escolha a maceira.'; end if;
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
    if v_pr.categoria <> 'materia_prima' then raise exception 'Na maceira só entra matéria-prima.'; end if;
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
end $function$;

insert into public.versao_banco (versao, descricao)
values ('2.38.0', 'Dia que passou, passou: pesagem e masseiras não lançam em programação de dia anterior')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Pesagem não lança em dia que passou' as verificacao,
       case when pg_get_functiondef('public.registrar_producao(jsonb)'::regprocedure) like '%v_prog.data < public._hoje()%' then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Masseira não inicia batelada em dia que passou',
       case when pg_get_functiondef('public.iniciar_batelada(jsonb)'::regprocedure) like '%v_prog.data < public._hoje()%' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.38.0') then 'OK (2.38.0)' else 'ATENÇÃO' end;

-- =====================================================================
-- Artas · atualização do banco v2.40 · NOMES PRÓPRIOS (MARCAS) COM MAIÚSCULA · idempotente
-- Decisão do dono (02/12/2026): na regra dos nomes de cadastro (produtos, funções, locais, fichas: só a 1ª letra
-- maiúscula), os NOMES PRÓPRIOS das marcas ficam com maiúscula, como as siglas (PCP, PSS…). Lista inicial: as farinhas
-- Nordeste, Coamo, Anniela, Realta e Maria Inês. Marca nova entra na lista com uma atualização do banco.
-- Só muda a função nome_padrao (os nomes já gravados só mudam quando forem salvos de novo). Nenhum dado é apagado.
-- =====================================================================

CREATE OR REPLACE FUNCTION public.nome_padrao(t text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  s text; sg text;
begin
  if t is null then return null; end if;
  s := btrim(regexp_replace(t, '\s+', ' ', 'g'));
  if s = '' then return ''; end if;
  s := upper(left(s, 1)) || lower(substr(s, 2));
  foreach sg in array array['PCP', 'PSS', 'PVC', 'UHT', 'BOPP', 'PEAD', 'PEBD', 'CNPJ', 'CPF', 'LTDA', 'EPI'] loop
    s := regexp_replace(s, '\m' || sg || '\M', sg, 'gi');
  end loop;
  -- v2.40 (dono, 02/12/2026): NOMES PRÓPRIOS (marcas) ficam com a 1ª letra maiúscula: "Farinha Nordeste".
  -- Marca nova: acrescentar aqui (atualização do banco), a pedido do dono.
  foreach sg in array array['Nordeste', 'Coamo', 'Anniela', 'Realta', 'Maria', 'Inês'] loop
    s := regexp_replace(s, '\m' || sg || '\M', sg, 'gi');
  end loop;
  return s;
end $function$;

revoke execute on function public.nome_padrao(text) from public, anon, authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.40.0', 'Nomes próprios (marcas) com maiúscula na padronização dos nomes de cadastro')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Marca com maiúscula' as verificacao,
       case when public.nome_padrao('FARINHA maria inês') = 'Farinha Maria Inês' and public.nome_padrao('farinha NORDESTE') = 'Farinha Nordeste'
             then 'OK' else 'ATENÇÃO: ' || public.nome_padrao('FARINHA maria inês') end as resultado
union all
select 'Regra antiga continua (resto minúsculo, siglas)',
       case when public.nome_padrao('CAIXA MASTER pss') = 'Caixa master PSS' then 'OK' else 'ATENÇÃO: ' || public.nome_padrao('CAIXA MASTER pss') end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.40.0') then 'OK (2.40.0)' else 'ATENÇÃO' end;
-- =====================================================================
-- Artas · atualização do banco v2.41 · TEMPERATURA DA MASSA · idempotente
-- Decisão do dono (07/12/2026, confirmada com o engenheiro de produção):
--  · No cadastro do PI (ficha técnica): "Controlar temperatura" (sim/não) + faixa MÍNIMA e MÁXIMA em °C (uma por PI).
--    Ex.: panetone tem 2 massas (esponja e massa final): cada PI liga o seu controle.
--  · Ao FINALIZAR a batelada de um PI com o controle ligado, o padeiro digita a temperatura (ex.: 22). Fica gravada
--    na batelada (quem, quando e tablet já ficam registrados).
--  · Fora da faixa: SÓ REGISTRA. Nenhum aviso, nenhuma trava (decisão do dono). Relatório para a Qualidade: futuro.
-- Nenhum dado é apagado. Telas antigas continuam funcionando (sem o campo, nada muda na ficha).
-- =====================================================================

alter table public.fichas_tecnicas add column if not exists controla_temperatura boolean not null default false;
alter table public.fichas_tecnicas add column if not exists temperatura_min numeric(4,1);
alter table public.fichas_tecnicas add column if not exists temperatura_max numeric(4,1);
alter table public.fichas_tecnicas drop constraint if exists fichas_tecnicas_temperatura_check;
alter table public.fichas_tecnicas add constraint fichas_tecnicas_temperatura_check check (
  (temperatura_min is null or temperatura_min between 0 and 60) and (temperatura_max is null or temperatura_max between 0 and 60)
  and (temperatura_min is null or temperatura_max is null or temperatura_min <= temperatura_max)
  and (not controla_temperatura or (temperatura_min is not null and temperatura_max is not null)));
comment on column public.fichas_tecnicas.controla_temperatura is 'v2.41: pede a temperatura da massa ao finalizar a batelada deste PI';
alter table public.bateladas add column if not exists temperatura_final numeric(4,1);
alter table public.bateladas drop constraint if exists bateladas_temperatura_final_check;
alter table public.bateladas add constraint bateladas_temperatura_final_check check (temperatura_final is null or temperatura_final between 0 and 60);
comment on column public.bateladas.temperatura_final is 'v2.41: temperatura da massa (°C) digitada ao finalizar; só registro, sem trava';

-- 1. FINALIZAR (comum ao tablet e à tela do engenheiro): grava a temperatura
create or replace function public._finalizar_bateladas(p jsonb, p_oper bigint)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare itj jsonb; b public.bateladas; v_q numeric; v_n int := 0; r record; v_un numeric; v_emb numeric; v_cemb numeric;
        v_det jsonb; v_c public.batelada_custos; v_padrao numeric; v_mov bigint; v_temp numeric;
begin
  for itj in select * from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) loop
    select * into b from public.bateladas where id = (itj->>'id')::bigint for update;
    if not found then raise exception 'Batelada % não encontrada.', itj->>'id'; end if;
    if b.situacao <> 'em_producao' then continue; end if;
    v_q := coalesce((itj->>'quantidade')::numeric, b.rendimento_padrao);
    if v_q is null then raise exception 'A receita da batelada nº % não tem rendimento padrão: digite a quantidade produzida.', b.id; end if;
    if v_q < 0 then raise exception 'Quantidade produzida não pode ser negativa.'; end if;
    -- v2.41: temperatura da massa no fim da batelada (só registra; fora da faixa NÃO trava nem avisa)
    if coalesce(itj->>'temperatura', '') !~ '^\s*-?[0-9]{0,3}([.,][0-9]+)?\s*$' then raise exception 'Temperatura: digite só números (ex.: 22 ou 22,5).'; end if;
    v_temp := round(nullif(replace(btrim(coalesce(itj->>'temperatura', '')), ',', '.'), '')::numeric, 1);
    if v_temp is not null and v_temp not between 0 and 60 then raise exception 'Temperatura da massa precisa ficar entre 0 e 60 °C. Confira o número.'; end if;
    v_cemb := 0; v_det := '[]'::jsonb;
    for r in select fi.produto_id, fi.quantidade, pr.* from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = b.ficha_id and pr.categoria = 'embalagem' loop
      v_un := v_q * r.quantidade;                                         -- nº de embalagens
      v_emb := case when lower(r.unidade_estoque) = 'kg' then v_un * coalesce(r.peso_embalagem_g, 0) / 1000
                    when lower(r.unidade_estoque) = 'g' then v_un * coalesce(r.peso_embalagem_g, 0)
                    else v_un end;                                         -- na unidade de estoque
      v_cemb := v_cemb + v_emb * r.custo_medio;
      v_det := v_det || jsonb_build_array(jsonb_build_object('produto_id', r.produto_id, 'embalagens', v_un, 'qtd_estoque', v_emb,
                                                             'custo', round(v_emb * r.custo_medio, 4), 'baixou', r.baixa_producao and r.controla_estoque));
      if r.baixa_producao and r.controla_estoque and v_emb > 0 then
        v_mov := public._movimentar(r.produto_id, 'saida_receita', -v_emb, null,
          jsonb_build_object('batelada_id', b.id, 'local_id', coalesce(public._local_tipo('pcp'), r.local_padrao_id), 'programacao_id', b.programacao_id,
                             'observacao', format('Embalagem da batelada nº %s (%s un)', b.id, public._fmt(v_un))));
      end if;
    end loop;
    -- custo padrão da ficha (comparação): ficha × custo médio de hoje
    select coalesce(sum(case when pr.categoria = 'embalagem' then v_q * fi.quantidade *
                              case when lower(pr.unidade_estoque) = 'kg' then coalesce(pr.peso_embalagem_g,0)/1000
                                   when lower(pr.unidade_estoque) = 'g' then coalesce(pr.peso_embalagem_g,0) else 1 end
                             else fi.quantidade end * pr.custo_medio), 0)
      into v_padrao from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id where fi.ficha_id = b.ficha_id;
    select * into v_c from public.batelada_custos where batelada_id = b.id;
    update public.batelada_custos set custo_embalagem = round(v_cemb, 4),
           custo_total = round(coalesce(v_c.custo_mistura,0) + coalesce(v_c.custo_maceira,0) + v_cemb, 4),
           custo_unitario = case when v_q > 0 then round((coalesce(v_c.custo_mistura,0) + coalesce(v_c.custo_maceira,0) + v_cemb) / v_q, 6) end,
           custo_padrao = round(v_padrao, 4),
           detalhe = coalesce(detalhe, '{}'::jsonb) || jsonb_build_object('embalagem', v_det)
     where batelada_id = b.id;
    update public.bateladas set situacao = 'finalizada', quantidade_produzida = v_q, finalizada_em = now(), finalizada_por = auth.uid(), finalizada_operador_id = p_oper,
           temperatura_final = v_temp
     where id = b.id;
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma batelada em produção foi selecionada.'; end if;
  return v_n;
end $$;
revoke execute on function public._finalizar_bateladas(jsonb, bigint) from public, anon, authenticated;

-- 2. PADEIRO (tablet): pede a temperatura quando o PI controla
create or replace function public.finalizar_batelada_padeiro(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint := (p->>'operador_id')::bigint; b public.bateladas; v_rend numeric;
begin
  perform public._exigir('batelada');
  if v_oper is null then raise exception 'Escolha o seu nome.'; end if;
  if not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  select * into b from public.bateladas where id = (p->>'id')::bigint for update;
  if not found then raise exception 'Batelada não encontrada.'; end if;
  if b.situacao = 'finalizada' then return 0; end if;                          -- toque repetido: não faz nada
  if b.situacao <> 'em_producao' then raise exception 'Esta batelada foi cancelada.'; end if;
  v_rend := coalesce(b.rendimento_padrao, (select rendimento_qtd from public.fichas_tecnicas where id = b.ficha_id));
  if v_rend is null then
    raise exception 'Esta receita ainda não tem o rendimento médio cadastrado. Avise o engenheiro (Fichas técnicas).';
  end if;
  -- v2.41: PI com "Controlar temperatura" pede a temperatura da massa ao finalizar
  if (select controla_temperatura from public.fichas_tecnicas where id = b.ficha_id) and nullif(btrim(coalesce(p->>'temperatura', '')), '') is null then
    raise exception 'Digite a temperatura da massa.';
  end if;
  return public._finalizar_bateladas(jsonb_build_object('itens', jsonb_build_array(jsonb_build_object('id', b.id, 'quantidade', v_rend,
           'temperatura', nullif(btrim(coalesce(p->>'temperatura', '')), '')))), v_oper);
end $$;
revoke execute on function public.finalizar_batelada_padeiro(jsonb) from public, anon;
grant execute on function public.finalizar_batelada_padeiro(jsonb) to authenticated;

-- 3. CADASTRO DO PI: "Controlar temperatura" + faixa
create or replace function public.salvar_ficha(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_old public.fichas_tecnicas; it jsonb; r record;
        v_novos jsonb := '{}'::jsonb; v_desc text[] := '{}'; v_pid bigint; v_q numeric;
        k text; v text; v_pr public.produtos; v_n int := 0; v_cat text;
        v_cel bigint := nullif(p->>'celula_id', '')::bigint; v_sub bigint;
        -- v2.41 TEMPERATURA: só mexe se a tela mandar o campo (tela antiga não apaga o que está gravado)
        v_tem_t boolean := p ? 'controla_temperatura'; v_ct boolean; v_tmin numeric; v_tmax numeric;
begin
  perform public._exigir('ficha_tecnica');
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da ficha técnica.'; end if;
  if public._texto(p,'rendimento_qtd') is null and public._texto(p,'rendimento') ~ '^\s*[0-9][0-9.]*(,[0-9]+)?\s*\S' then
    p := p || jsonb_build_object(
      'rendimento_qtd', replace(replace(substring(p->>'rendimento' from '^\s*([0-9][0-9.]*(,[0-9]+)?)'), '.', ''), ',', '.'),
      'rendimento_unidade', coalesce(public._texto(p,'rendimento_unidade'), btrim(regexp_replace(p->>'rendimento', '^\s*[0-9][0-9.]*(,[0-9]+)?\s*', ''))));
  end if;
  if public._texto(p,'rendimento_qtd') is not null and (p->>'rendimento_qtd')::numeric <= 0 then
    raise exception 'O rendimento precisa ser maior que zero.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int <= 0 then
    raise exception 'O tempo da batelada precisa ser maior que zero.';
  end if;
  if (p->>'tolerancia_batelada_min') is not null and (p->>'tolerancia_batelada_min')::int not between 0 and 600 then
    raise exception 'A tolerância precisa ser de 0 a 600 minutos.';
  end if;
  if (p->>'tempo_batelada_min') is not null and (p->>'tempo_batelada_min')::int > 1440 then
    raise exception 'O tempo da batelada pode ser no máximo 1440 minutos.';
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) = 0 then
    raise exception 'A ficha técnica precisa de pelo menos 1 ingrediente.';
  end if;
  if public._texto(p,'codigo') is not null and exists (select 1 from public.fichas_tecnicas
       where lower(codigo) = lower(btrim(p->>'codigo')) and id is distinct from v_id) then
    raise exception 'Já existe uma ficha técnica com o código %.', p->>'codigo';
  end if;
  if v_cel is not null and not exists (select 1 from public.celulas where id = v_cel) then raise exception 'Célula produtiva não encontrada.'; end if;
  if v_tem_t then
    v_ct := coalesce((p->>'controla_temperatura')::boolean, false);
    if coalesce(p->>'temperatura_min', '') !~ '^\s*-?[0-9]{0,3}([.,][0-9]+)?\s*$' or coalesce(p->>'temperatura_max', '') !~ '^\s*-?[0-9]{0,3}([.,][0-9]+)?\s*$' then
      raise exception 'Temperatura mínima e máxima: digite só números (ex.: 22 ou 22,5).';
    end if;
    v_tmin := nullif(replace(btrim(coalesce(p->>'temperatura_min', '')), ',', '.'), '')::numeric;
    v_tmax := nullif(replace(btrim(coalesce(p->>'temperatura_max', '')), ',', '.'), '')::numeric;
    if v_ct and (v_tmin is null or v_tmax is null) then raise exception 'Controlar temperatura: informe a mínima e a máxima (°C).'; end if;
    if v_tmin is not null and v_tmin not between 0 and 60 or v_tmax is not null and v_tmax not between 0 and 60 then
      raise exception 'A temperatura precisa ficar entre 0 e 60 °C.'; end if;
    if v_tmin > v_tmax then raise exception 'A temperatura mínima não pode ser maior que a máxima.'; end if;
    if not v_ct then v_tmin := null; v_tmax := null; end if;
    v_tmin := round(v_tmin, 1); v_tmax := round(v_tmax, 1);
  end if;
  for it in select * from jsonb_array_elements(p->'itens') loop
    v_pid := (it->>'produto_id')::bigint;
    select categoria, ficha_id into v_cat, v_sub from public.produtos where id = v_pid;
    -- v2.30: além de matéria-prima e embalagem, um PI (produto intermediário de outra ficha) pode ser ingrediente
    if v_cat is null or v_cat not in ('materia_prima','embalagem','intermediario') then
      raise exception 'Ficha técnica só aceita matéria-prima, embalagem ou PI (produto %).', v_pid;
    end if;
    if v_cat = 'intermediario' then
      if v_sub is null then raise exception 'Este PI não tem ficha técnica.'; end if;
      if v_id is not null and (v_sub = v_id or v_id = any(public._fichas_abaixo(v_sub))) then
        raise exception 'Um PI não pode conter ele mesmo (a estrutura ficaria sem fim).';
      end if;
    end if;
    if coalesce((it->>'quantidade')::numeric, 0) <= 0 then
      raise exception 'Quantidade do ingrediente precisa ser maior que zero.';
    end if;
    v_q := case when v_cat = 'embalagem' then (it->>'quantidade')::numeric      -- por unidade produzida
                else (it->>'quantidade')::numeric * public._fator(v_pid, it->>'unidade') end;
    v_novos := jsonb_set(v_novos, array[v_pid::text], to_jsonb(coalesce((v_novos->>v_pid::text)::numeric, 0) + v_q));
  end loop;
  if not exists (select 1 from jsonb_object_keys(v_novos) k2 join public.produtos pr on pr.id = k2::bigint where pr.categoria in ('materia_prima','intermediario')) then
    raise exception 'A ficha técnica precisa de pelo menos 1 matéria-prima ou PI.';
  end if;

  if v_id is null then
    insert into public.fichas_tecnicas (codigo, nome, produto_final, rendimento, rendimento_qtd, rendimento_unidade, observacao, ativo,
        linha_id, tempo_batelada_min, tolerancia_batelada_min, atualizado_em, atualizado_por, nome_base, celula_id)
    values (coalesce(btrim(p->>'codigo'), 'R' || lpad((select coalesce(max(id),0)+1 from public.fichas_tecnicas)::text, 3, '0')),
            btrim(p->>'nome'), public._texto(p,'produto_final'), public._texto(p,'rendimento'),
            (public._texto(p,'rendimento_qtd'))::numeric, public._texto(p,'rendimento_unidade'),
            public._texto(p,'observacao'), coalesce((p->>'ativo')::boolean, true),
            (p->>'linha_id')::bigint, (p->>'tempo_batelada_min')::int, (p->>'tolerancia_batelada_min')::int, now(), auth.uid(),
            left(public._texto(p,'nome_base'), 120), v_cel)
    returning id into v_id;
    if v_tem_t then
      update public.fichas_tecnicas set controla_temperatura = v_ct, temperatura_min = v_tmin, temperatura_max = v_tmax where id = v_id;
    end if;
    select count(*) into v_n from jsonb_object_keys(v_novos);
    v_desc := array[format('Criou a ficha com %s %s', v_n, case when v_n = 1 then 'item' else 'itens' end)];
  else
    select * into v_old from public.fichas_tecnicas where id = v_id for update;
    if not found then raise exception 'Ficha técnica não encontrada.'; end if;
    if public._texto(p,'codigo') is not null and v_old.codigo is distinct from btrim(p->>'codigo') then
      v_desc := v_desc || format('código: "%s" → "%s"', v_old.codigo, btrim(p->>'codigo')); end if;
    if v_old.nome is distinct from btrim(p->>'nome') then
      v_desc := v_desc || format('nome: "%s" → "%s"', v_old.nome, btrim(p->>'nome')); end if;
    if v_old.celula_id is distinct from v_cel then
      v_desc := v_desc || format('célula: "%s" → "%s"', coalesce((select nome from public.celulas where id = v_old.celula_id),'–'),
                                 coalesce((select nome from public.celulas where id = v_cel),'–')); end if;
    if v_old.nome_base is distinct from public.nome_padrao(left(public._texto(p,'nome_base'), 120)) then
      v_desc := v_desc || format('nome da base: "%s" → "%s"', coalesce(v_old.nome_base,''), coalesce(public._texto(p,'nome_base'),'')); end if;
    if v_old.produto_final is distinct from public._texto(p,'produto_final') then
      v_desc := v_desc || format('produto final: "%s" → "%s"', coalesce(v_old.produto_final,''), coalesce(public._texto(p,'produto_final'),'')); end if;
    if v_old.rendimento_qtd is distinct from (public._texto(p,'rendimento_qtd'))::numeric
       or v_old.rendimento_unidade is distinct from public._texto(p,'rendimento_unidade') then
      v_desc := v_desc || format('rendimento por receita: %s %s → %s %s', coalesce(public._fmt(v_old.rendimento_qtd),'–'), coalesce(v_old.rendimento_unidade,''),
                                 coalesce(public._fmt((public._texto(p,'rendimento_qtd'))::numeric),'–'), coalesce(public._texto(p,'rendimento_unidade'),'')); end if;
    if v_old.tempo_batelada_min is distinct from (p->>'tempo_batelada_min')::int then
      v_desc := v_desc || format('tempo da batelada: %s → %s min', coalesce(v_old.tempo_batelada_min::text,'–'), coalesce(p->>'tempo_batelada_min','–')); end if;
    if v_old.tolerancia_batelada_min is distinct from (p->>'tolerancia_batelada_min')::int then
      v_desc := v_desc || format('tolerância da batelada: %s → %s min', coalesce(v_old.tolerancia_batelada_min::text,'–'), coalesce(p->>'tolerancia_batelada_min','–')); end if;
    if v_tem_t and (v_old.controla_temperatura is distinct from v_ct or v_old.temperatura_min is distinct from v_tmin or v_old.temperatura_max is distinct from v_tmax) then
      v_desc := v_desc || case when v_ct then format('controle de temperatura: %s a %s °C', public._fmt(v_tmin), public._fmt(v_tmax))
                               else 'sem controle de temperatura' end; end if;
    if v_old.linha_id is distinct from (p->>'linha_id')::bigint then
      v_desc := v_desc || 'mudou a linha de produção'::text; end if;
    if v_old.observacao is distinct from public._texto(p,'observacao') then
      v_desc := v_desc || 'alterou a observação'::text; end if;
    if v_old.ativo is distinct from coalesce((p->>'ativo')::boolean, true) then
      v_desc := v_desc || (case when coalesce((p->>'ativo')::boolean, true) then 'reativou a ficha' else 'desativou a ficha' end); end if;
    update public.fichas_tecnicas set codigo = coalesce(btrim(p->>'codigo'), codigo), nome = btrim(p->>'nome'), produto_final = public._texto(p,'produto_final'),
      rendimento = public._texto(p,'rendimento'), rendimento_qtd = (public._texto(p,'rendimento_qtd'))::numeric,
      rendimento_unidade = public._texto(p,'rendimento_unidade'), observacao = public._texto(p,'observacao'),
      linha_id = (p->>'linha_id')::bigint, tempo_batelada_min = (p->>'tempo_batelada_min')::int, tolerancia_batelada_min = (p->>'tolerancia_batelada_min')::int,
      ativo = coalesce((p->>'ativo')::boolean, true), atualizado_em = now(), atualizado_por = auth.uid(),
      nome_base = left(public._texto(p,'nome_base'), 120), celula_id = v_cel,
      controla_temperatura = case when v_tem_t then v_ct else controla_temperatura end,
      temperatura_min = case when v_tem_t then v_tmin else temperatura_min end,
      temperatura_max = case when v_tem_t then v_tmax else temperatura_max end
    where id = v_id;
    for r in select fi.id, fi.produto_id, fi.quantidade, pr.descricao, pr.unidade_estoque, pr.categoria
               from public.ficha_itens fi join public.produtos pr on pr.id = fi.produto_id
              where fi.ficha_id = v_id order by fi.id loop
      if not (v_novos ? r.produto_id::text) then
        delete from public.ficha_itens where id = r.id;
        v_desc := v_desc || format('retirou %s (%s %s)', r.descricao, public._fmt(r.quantidade),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, r.quantidade) end);
      elsif abs((v_novos->>r.produto_id::text)::numeric - r.quantidade) > 0.00005 then
        update public.ficha_itens set quantidade = (v_novos->>r.produto_id::text)::numeric where id = r.id;
        v_desc := v_desc || format('%s: %s → %s %s', r.descricao, public._fmt(r.quantidade),
                                   public._fmt((v_novos->>r.produto_id::text)::numeric),
                                   case when r.categoria = 'embalagem' then 'por unidade produzida' else public._un(r.unidade_estoque, (v_novos->>r.produto_id::text)::numeric) end);
      end if;
      v_novos := v_novos - r.produto_id::text;
    end loop;
  end if;
  for k, v in select key, value from jsonb_each_text(v_novos) loop
    insert into public.ficha_itens (ficha_id, produto_id, quantidade) values (v_id, k::bigint, v::numeric);
    if v_old.id is not null then
      select * into v_pr from public.produtos where id = k::bigint;
      v_desc := v_desc || format('incluiu %s (%s %s)', v_pr.descricao, public._fmt(v::numeric),
                                 case when v_pr.categoria = 'embalagem' then 'por unidade produzida' else public._un(v_pr.unidade_estoque, v::numeric) end);
    end if;
  end loop;
  if coalesce(array_length(v_desc, 1), 0) > 0 then
    insert into public.fichas_historico (ficha_id, usuario_id, descricao)
    values (v_id, auth.uid(), array_to_string(v_desc, '; '));
  end if;
  perform public._mistura_da_ficha(v_id);
  return v_id;
end $function$;
revoke execute on function public.salvar_ficha(jsonb) from public, anon;
grant execute on function public.salvar_ficha(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.41.0', 'Temperatura da massa: controle por PI (faixa mín./máx.) e temperatura gravada ao finalizar a batelada (só registro)')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Campos de temperatura na ficha e na batelada' as verificacao,
       case when (select count(*) from information_schema.columns where table_schema = 'public'
                   and (table_name, column_name) in (('fichas_tecnicas','controla_temperatura'),('fichas_tecnicas','temperatura_min'),
                                                     ('fichas_tecnicas','temperatura_max'),('bateladas','temperatura_final'))) = 4 then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Salvar ficha grava a temperatura (função protegida)',
       case when (select prosecdef from pg_proc where oid = 'public.salvar_ficha(jsonb)'::regprocedure)
             and pg_get_functiondef('public.salvar_ficha(jsonb)'::regprocedure) like '%controla_temperatura%'
             and pg_get_functiondef('public.salvar_ficha(jsonb)'::regprocedure) like '%_exigir(''ficha_tecnica'')%' then 'OK' else 'ATENÇÃO' end
union all
select 'Finalizar batelada grava a temperatura',
       case when pg_get_functiondef('public._finalizar_bateladas(jsonb,bigint)'::regprocedure) like '%temperatura_final = v_temp%'
             and pg_get_functiondef('public.finalizar_batelada_padeiro(jsonb)'::regprocedure) like '%Digite a temperatura da massa%'
             and pg_get_functiondef('public.finalizar_batelada_padeiro(jsonb)'::regprocedure) like '%_operador_ok%' then 'OK' else 'ATENÇÃO' end
union all
select 'Função interna fechada para usuários',
       case when not has_function_privilege('authenticated', 'public._finalizar_bateladas(jsonb,bigint)', 'execute')
             and not has_function_privilege('anon', 'public.salvar_ficha(jsonb)', 'execute')
             and not has_function_privilege('anon', 'public.finalizar_batelada_padeiro(jsonb)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.41.0') then 'OK (2.41.0)' else 'ATENÇÃO' end;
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
-- =====================================================================
-- Artas · atualização do banco v2.43 (decisão 001 do chat, 13/12/2026)
-- PESAGEM E MASSEIRAS: data de produção, lotes de mistura ("baldes"), envio agendado, reaproveitamento,
-- remarcar/antecipar, devolução das masseiras, descarte do balde, perda da massa e DIÁRIO DA PRODUÇÃO.
--
-- Rodar inteiro no SQL Editor do Supabase (pode rodar de novo: é idempotente). No fim, a CONFERÊNCIA deve dizer OK.
--
-- O que muda:
--  1. misturas_lotes: cada grupo de baldes pesados (receita, quantidade, programação ou "Sem programação", data de
--     produção, pesado em, origem, com problema, troca de ingrediente, custo, situação). O saldo do estoque continua
--     no _movimentar de sempre; o lote é o "endereço" de cada balde.
--  2. Pesou = fica na Pesagem (acabou o envio automático). Enviar: data de hoje = transfere na hora; data futura =
--     envio AGENDADO (transferencias.liberar_em): o tablet e o banco só deixam receber a partir das 00:00 (Brasília).
--  3. Usar baldes "Sem programação" numa programação (sem baixar matéria-prima de novo), remarcar/antecipar (a
--     programação antiga DIMINUI; chegou a zero = "Cancelada por remarcação"), devolver da masseira com motivo,
--     receber a devolução, descartar o balde na pesagem (perda com o custo original) e perder a massa na masseira.
--  4. producao_diario: Diário da produção, SÓ INCLUSÃO (o banco recusa alterar ou apagar), gravado pelo banco.
--  5. "Pesado" de uma programação passa a ser contado pelos lotes (_pesado_prog).
--  6. Avisos para a engenharia (descarte, perda da massa, divergência, remarcação) e alertas calculados na hora.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. TABELAS E CAMPOS NOVOS
-- ---------------------------------------------------------------------
create table if not exists public.misturas_lotes (
  id                 bigint generated always as identity primary key,
  ficha_id           bigint not null references public.fichas_tecnicas(id),
  produto_id         bigint not null references public.produtos(id),          -- a mistura (base) no estoque
  quantidade         numeric(12,4) not null check (quantidade > 0),            -- baldes
  situacao           text not null check (situacao in ('pesagem','agendado','enviado','recebido','devolvendo','divergencia','descartado')),
  programacao_id     bigint references public.programacoes(id),               -- vazio = "Sem programação" (ou avulsa com data)
  data_producao      date,                                                     -- vazio = "Sem programação"
  pesado_em          timestamptz not null default now(),
  producao_id        bigint references public.producoes(id),                   -- a pesagem que fez estes baldes
  origem             text not null default 'pesada' check (origem in ('pesada','devolvida','legado')),
  do_estoque         boolean not null default false,                           -- ligado à programação pelo "Usar"
  com_problema       boolean not null default false,                           -- devolvida com problema (descartar)
  troca_ingrediente  boolean not null default false,
  custo_unitario     numeric(16,6),                                            -- custo do balde na pesagem original
  transferencia_id   bigint references public.transferencias(id),
  lote_pai_id        bigint references public.misturas_lotes(id),
  devolvido_de_prog  bigint references public.programacoes(id),
  devolvido_em       timestamptz,
  motivo_codigo      text check (motivo_codigo is null or length(motivo_codigo) <= 40),
  motivo_texto       text check (motivo_texto is null or length(motivo_texto) <= 300),
  criado_em          timestamptz not null default now(),
  atualizado_em      timestamptz
);
create index if not exists misturas_lotes_sit on public.misturas_lotes (situacao, ficha_id);
create index if not exists misturas_lotes_prog on public.misturas_lotes (programacao_id);
create index if not exists misturas_lotes_transf on public.misturas_lotes (transferencia_id);
create index if not exists misturas_lotes_pesado on public.misturas_lotes (pesado_em);

create table if not exists public.producao_diario (
  id               bigint generated always as identity primary key,
  data_hora        timestamptz not null default now(),
  evento           text not null check (evento in ('programou','alterou_qtd','alterou_data','cancelou','pesou','usou_estoque',
                     'enviou','agendou','cancelou_envio','recebeu','iniciou_batelada','produziu','devolveu','recebeu_devolucao',
                     'divergencia','descartou','remarcou','antecipou','finalizou','perdeu_massa','cancelou_batelada')),
  usuario_id       uuid default auth.uid(),
  papeis           text[],
  operador_id      bigint references public.operadores(id),
  programacao_id   bigint references public.programacoes(id),
  ficha_id         bigint references public.fichas_tecnicas(id),
  lote_id          bigint references public.misturas_lotes(id),
  batelada_id      bigint references public.bateladas(id),
  transferencia_id bigint references public.transferencias(id),
  quantidade       numeric(14,4),
  valor_de         text,
  valor_para       text,
  local_origem_id  bigint references public.locais(id),
  local_destino_id bigint references public.locais(id),
  motivo_codigo    text,
  motivo_texto     text,
  custo            numeric(16,4),
  detalhe          jsonb
);
create index if not exists producao_diario_prog on public.producao_diario (programacao_id);
create index if not exists producao_diario_data on public.producao_diario (data_hora);
create index if not exists producao_diario_evento on public.producao_diario (evento, data_hora);

alter table public.transferencias add column if not exists liberar_em date;           -- envio agendado (data de produção)
alter table public.bateladas add column if not exists perdida boolean not null default false;
alter table public.bateladas add column if not exists perda_motivo_codigo text;
alter table public.bateladas add column if not exists perda_motivo text;

alter table public.avisos_producao drop constraint if exists avisos_producao_setor_check;
alter table public.avisos_producao add constraint avisos_producao_setor_check check (setor in ('masseira','pesagem','engenharia'));
alter table public.avisos_producao drop constraint if exists avisos_producao_tipo_check;
alter table public.avisos_producao add constraint avisos_producao_tipo_check
  check (tipo in ('ordem','masseira','nova','retirada','quantidade','recado','urgente','descarte','perda_massa','divergencia','remarcacao'));

-- segurança: leitura para a operação; gravação só pelas funções
do $$
declare t text;
begin
  foreach t in array array['misturas_lotes','producao_diario'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists leitura on public.%I', t);
    execute format('create policy leitura on public.%I for select to authenticated using (public.acesso_amplo())', t);
  end loop;
end $$;

-- lote: auditoria de tudo que muda; nunca se apaga
drop trigger if exists aud on public.misturas_lotes;
create trigger aud after insert or update or delete on public.misturas_lotes for each row execute function public.auditar();
drop trigger if exists sem_exclusao on public.misturas_lotes;
create trigger sem_exclusao before delete on public.misturas_lotes for each row execute function public.bloquear_exclusao();

-- diário: SÓ INCLUSÃO (nem o administrador altera ou apaga)
create or replace function public._diario_so_inclusao()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  raise exception 'O Diário da produção não pode ser alterado nem apagado (só inclusão).';
end $$;
revoke execute on function public._diario_so_inclusao() from public, anon, authenticated;
drop trigger if exists so_inclusao on public.producao_diario;
create trigger so_inclusao before update or delete on public.producao_diario for each row execute function public._diario_so_inclusao();
drop trigger if exists so_inclusao_trunc on public.producao_diario;
create trigger so_inclusao_trunc before truncate on public.producao_diario for each statement execute function public._diario_so_inclusao();

-- tempo real
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['misturas_lotes'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 2. FUNÇÕES INTERNAS (fechadas para os usuários)
-- ---------------------------------------------------------------------
-- grava uma linha no Diário (quem: login, papéis e o operador do tablet)
create or replace function public._diario(p_evento text, p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint;
begin
  insert into public.producao_diario (evento, usuario_id, papeis, operador_id, programacao_id, ficha_id, lote_id, batelada_id,
      transferencia_id, quantidade, valor_de, valor_para, local_origem_id, local_destino_id, motivo_codigo, motivo_texto, custo, detalhe)
  values (p_evento, auth.uid(), (select papeis from public.perfis where user_id = auth.uid()),
      coalesce(nullif(p->>'operador_id','')::bigint, nullif(current_setting('artas.operador', true), '')::bigint),
      nullif(p->>'programacao_id','')::bigint, nullif(p->>'ficha_id','')::bigint, nullif(p->>'lote_id','')::bigint,
      nullif(p->>'batelada_id','')::bigint, nullif(p->>'transferencia_id','')::bigint, nullif(p->>'quantidade','')::numeric,
      left(p->>'de', 200), left(p->>'para', 200), nullif(p->>'origem_id','')::bigint, nullif(p->>'destino_id','')::bigint,
      left(coalesce(p->>'motivo_codigo', nullif(current_setting('artas.motivo_codigo', true), '')), 40),
      left(coalesce(p->>'motivo', nullif(current_setting('artas.motivo', true), '')), 300),
      nullif(p->>'custo','')::numeric, p->'detalhe')
  returning id into v_id;
  return v_id;
end $$;

-- baldes ligados a uma programação (o "pesado" dela): pesados + do estoque, menos devolvidos e descartados
create or replace function public._pesado_prog(p_id bigint)
returns numeric language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(sum(quantidade), 0) from public.misturas_lotes
   where programacao_id = p_id and situacao in ('pesagem','agendado','enviado','recebido','divergencia')
$$;

-- tira p_qtd baldes de um lote: devolve o id do lote com exatamente p_qtd (o mesmo lote, se for tudo)
create or replace function public._lote_dividir(p_lote bigint, p_qtd numeric)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare l public.misturas_lotes; v_id bigint;
begin
  select * into l from public.misturas_lotes where id = p_lote for update;
  if not found then raise exception 'Lote de mistura não encontrado.'; end if;
  if p_qtd <= 0 or p_qtd > l.quantidade + 0.00005 then raise exception 'Quantidade maior que a do lote.'; end if;
  if p_qtd >= l.quantidade - 0.00005 then return l.id; end if;
  update public.misturas_lotes set quantidade = quantidade - p_qtd, atualizado_em = now() where id = l.id;
  insert into public.misturas_lotes (ficha_id, produto_id, quantidade, situacao, programacao_id, data_producao, pesado_em, producao_id,
      origem, do_estoque, com_problema, troca_ingrediente, custo_unitario, transferencia_id, lote_pai_id, devolvido_de_prog, devolvido_em,
      motivo_codigo, motivo_texto)
  values (l.ficha_id, l.produto_id, p_qtd, l.situacao, l.programacao_id, l.data_producao, l.pesado_em, l.producao_id,
      l.origem, l.do_estoque, l.com_problema, l.troca_ingrediente, l.custo_unitario, l.transferencia_id, l.id, l.devolvido_de_prog, l.devolvido_em,
      l.motivo_codigo, l.motivo_texto)
  returning id into v_id;
  return v_id;
end $$;

-- operadora/padeiro do tablet: confere a senha (área opcional) e guarda para o Diário
create or replace function public._operador_acao(p jsonb, p_area text)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint := nullif(p->>'operador_id', '')::bigint;
begin
  if v_oper is null then return null; end if;
  if p_area is not null and not public._operador_ok_area(v_oper, p->>'pin', p_area) then
    raise exception 'Senha incorreta (ou esta pessoa não trabalha %).', case p_area when 'pesagem' then 'na balança' else 'nesta área' end;
  end if;
  if p_area is null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha incorreta.'; end if;
  perform set_config('artas.operador', v_oper::text, true);
  return v_oper;
end $$;

-- aviso registrado para a engenharia (some quando alguém da engenharia dá ciente)
create or replace function public._avisar_engenharia(p_tipo text, p_texto text, p_prog bigint)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.avisos_producao (setor, tipo, texto, programacao_id, liberado_em)
  values ('engenharia', p_tipo, left(p_texto, 500), p_prog, now());
end $$;

-- motivo escolhido no botão (código) + texto; "outro" exige texto
create or replace function public._motivo(p jsonb, p_codigos text[])
returns text language plpgsql immutable set search_path = public, pg_temp as $$
declare v_cod text := nullif(btrim(coalesce(p->>'motivo_codigo', '')), '');
begin
  if v_cod is null or not (v_cod = any(p_codigos)) then raise exception 'Escolha o motivo.'; end if;
  if v_cod = 'outro' and length(btrim(coalesce(p->>'motivo_texto', ''))) < 3 then raise exception 'Escreva o motivo.'; end if;
  if length(coalesce(p->>'motivo_texto', '')) > 300 then raise exception 'Motivo muito longo (máximo 300 letras).'; end if;
  return v_cod;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public._diario(text,jsonb)','public._pesado_prog(bigint)','public._lote_dividir(bigint,numeric)',
                           'public._operador_acao(jsonb,text)','public._avisar_engenharia(text,text,bigint)','public._motivo(jsonb,text[])'] loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 3. DIÁRIO POR GATILHO: programações e bateladas
-- ---------------------------------------------------------------------
create or replace function public._diario_programacao()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'INSERT' then
    perform public._diario('programou', jsonb_build_object('programacao_id', new.id, 'ficha_id', new.ficha_id, 'quantidade', new.quantidade,
      'para', to_char(new.data, 'DD/MM/YYYY')));
    return new;
  end if;
  if new.quantidade is distinct from old.quantidade then
    perform public._diario('alterou_qtd', jsonb_build_object('programacao_id', new.id, 'ficha_id', new.ficha_id,
      'quantidade', new.quantidade - old.quantidade, 'de', public._fmt(old.quantidade), 'para', public._fmt(new.quantidade)));
  end if;
  if new.data is distinct from old.data then
    perform public._diario('alterou_data', jsonb_build_object('programacao_id', new.id, 'ficha_id', new.ficha_id,
      'de', to_char(old.data, 'DD/MM/YYYY'), 'para', to_char(new.data, 'DD/MM/YYYY')));
  end if;
  if new.situacao = 'cancelada' and old.situacao <> 'cancelada' then
    perform public._diario('cancelou', jsonb_build_object('programacao_id', new.id, 'ficha_id', new.ficha_id, 'quantidade', new.quantidade,
      'motivo', new.cancelado_motivo));
  end if;
  if new.finalizada_em is not null and old.finalizada_em is null then
    perform public._diario('finalizou', jsonb_build_object('programacao_id', new.id, 'ficha_id', new.ficha_id,
      'quantidade', public._pesado_prog(new.id), 'de', public._fmt(new.quantidade), 'motivo', new.finalizada_obs));
  end if;
  return new;
end $$;
revoke execute on function public._diario_programacao() from public, anon, authenticated;
drop trigger if exists diario on public.programacoes;
create trigger diario after insert or update on public.programacoes for each row execute function public._diario_programacao();

create or replace function public._diario_batelada()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_custo numeric;
begin
  if tg_op = 'INSERT' then
    perform public._diario('iniciou_batelada', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
      'batelada_id', new.id, 'operador_id', new.operador_id, 'quantidade', 1, 'destino_id', public._local_tipo('maceiras'),
      'detalhe', jsonb_build_object('maceira_id', new.maceira_id)));
    return new;
  end if;
  if new.situacao is distinct from old.situacao then
    if new.situacao = 'finalizada' and new.perdida then
      select custo_mistura + custo_maceira into v_custo from public.batelada_custos where batelada_id = new.id;
      perform public._diario('perdeu_massa', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
        'batelada_id', new.id, 'operador_id', coalesce(new.finalizada_operador_id, new.operador_id), 'quantidade', 1,
        'motivo_codigo', new.perda_motivo_codigo, 'motivo', new.perda_motivo, 'custo', v_custo));
    elsif new.situacao = 'finalizada' then
      perform public._diario('produziu', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
        'batelada_id', new.id, 'operador_id', new.finalizada_operador_id, 'quantidade', new.quantidade_produzida,
        'detalhe', case when new.temperatura_final is not null then jsonb_build_object('temperatura', new.temperatura_final) end));
    elsif new.situacao = 'cancelada' then
      perform public._diario('cancelou_batelada', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
        'batelada_id', new.id, 'quantidade', 1, 'motivo', new.cancelada_motivo));
    end if;
  end if;
  return new;
end $$;
revoke execute on function public._diario_batelada() from public, anon, authenticated;
drop trigger if exists diario on public.bateladas;
create trigger diario after insert or update on public.bateladas for each row execute function public._diario_batelada();

-- ---------------------------------------------------------------------
-- 4. PESAGEM: pesou = fica na Pesagem (sem envio automático) e vira um lote
-- ---------------------------------------------------------------------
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
        v_pes bigint := public._local_tipo('pesagem');
        v_mis bigint; v_custo numeric := 0; v_pr public.produtos; v_mov bigint;
        v_oper bigint := nullif(p->>'operador_id', '')::bigint;   -- v2.28: operadora da balança (tablet compartilhado)
        v_base bigint;   -- v2.30: ficha da BASE (estrutura em cascata); no modelo antigo é a própria ficha
        v_data date; v_lote bigint;
        v_feito numeric; v_acima text := public._texto(p,'motivo_acima');   -- v2.42 (R15), mantido na v2.43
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
    -- v2.42 (R15): pesar ACIMA do programado avisa e pede o motivo (fica registrado na pesagem).
    -- v2.43: "já pesado" = baldes ligados à programação (pesados aqui ou usados do estoque), pelos lotes
    v_feito := public._pesado_prog(v_progid);
    if v_feito + v_mult > v_prog.quantidade + 0.0005 then
      if coalesce(length(v_acima), 0) < 5 then
        raise exception 'Acima do programado: programado %, já pesado %, agora %. Escreva o motivo para pesar a mais.',
          public._fmt(v_prog.quantidade), public._fmt(v_feito), public._fmt(v_mult);
      end if;
      p := jsonb_set(p, '{observacao}', to_jsonb(concat_ws(' ', public._texto(p,'observacao'),
        format('Acima do programado (%s de %s): %s', public._fmt(v_feito + v_mult), public._fmt(v_prog.quantidade), left(v_acima, 300)))));
    end if;
    v_data := v_prog.data;
  else
    -- v2.43: pesagem avulsa: data de produção escolhida (padrão hoje; nunca um dia que passou)
    v_data := coalesce(nullif(p->>'data_producao', '')::date, public._hoje());
    if v_data < public._hoje() then raise exception 'A data de produção não pode ser um dia que já passou.'; end if;
    if v_data > public._hoje() + 30 then raise exception 'Data de produção muito longe (máximo 30 dias).'; end if;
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

  -- v2.43: PESOU = FICA NA PESAGEM (o envio é feito depois, pelo botão Enviar). O parâmetro "enviar" é ignorado.
  insert into public.misturas_lotes (ficha_id, produto_id, quantidade, situacao, programacao_id, data_producao, producao_id,
                                     origem, troca_ingrediente, custo_unitario, motivo_texto)
  values (v_ficha, v_mis, v_mult, 'pesagem', v_progid, v_data, v_prod, 'pesada', v_alt,
          round(v_custo / v_mult, 6), case when v_progid is null then left(public._texto(p,'observacao'), 300) end)
  returning id into v_lote;
  perform public._diario('pesou', jsonb_build_object('programacao_id', v_progid, 'ficha_id', v_ficha, 'lote_id', v_lote,
    'quantidade', v_mult, 'operador_id', v_oper, 'destino_id', v_pes, 'para', to_char(v_data, 'DD/MM/YYYY'),
    'motivo', case when v_progid is null then public._texto(p,'observacao') end, 'custo', round(v_custo, 4)));
  return v_prod;
end $function$;
revoke execute on function public.registrar_producao(jsonb) from public, anon;
grant execute on function public.registrar_producao(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 5. ENVIAR (botão único): hoje = na hora; data futura = agendado (liberar_em)
--    p: { lotes: [ids], quantidade, operador_id, pin }  · os lotes são de UMA programação (ou uma avulsa) e uma data
-- ---------------------------------------------------------------------
-- transferência de mistura feita pelo PRÓPRIO SISTEMA (já enviada), para as funções de pesagem/masseira que já conferiram o
-- papel de quem pediu: não depende de a pessoa "operar" o local (ex.: engenharia remarcando um envio agendado)
create or replace function public._transf_mistura(p_org bigint, p_dst bigint, p_prod bigint, p_q numeric, p_prog bigint, p_obs text)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint;
begin
  if coalesce(p_q, 0) <= 0 then raise exception 'Nenhuma quantidade informada.'; end if;
  insert into public.transferencias (origem_id, destino_id, situacao, observacao, separado_por, enviado_por, enviado_em,
                                     operador_id)
  values (p_org, p_dst, 'enviada', left(p_obs, 2000), auth.uid(), auth.uid(), now(), nullif(current_setting('artas.operador', true), '')::bigint)
  returning id into v_id;
  insert into public.transferencia_itens (transferencia_id, produto_id, quantidade, programacao_id) values (v_id, p_prod, p_q, p_prog);
  perform public._mov_local(p_prod, p_org, -p_q, p_q, null, null,
    jsonb_build_object('transferencia_id', v_id, 'etapa', 'separacao', 'programacao_id', p_prog,
                       'observacao', format('Separado para %s', public._nome_local(p_dst))));
  perform public._mov_local(p_prod, p_org, 0, -p_q, 0, null,
    jsonb_build_object('transferencia_id', v_id, 'etapa', 'envio', 'programacao_id', p_prog,
                       'observacao', format('Enviado para %s', public._nome_local(p_dst))));
  return v_id;
end $$;
revoke execute on function public._transf_mistura(bigint, bigint, bigint, numeric, bigint, text) from public, anon, authenticated;

create or replace function public._enviar_lotes(p_lotes bigint[], p_qtd numeric)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare l record; v_resto numeric := p_qtd; v_q numeric; v_id bigint; v_t bigint; v_prog bigint; v_data date; v_ficha bigint; v_mis bigint;
        v_pes bigint := public._local_tipo('pesagem'); v_mac bigint := public._local_tipo('maceiras'); v_n int := 0; v_total numeric := 0;
        v_ids bigint[] := '{}';
begin
  if v_pes is null or v_mac is null then raise exception 'Locais Pesagem e Produção Masseiras não configurados.'; end if;
  for l in select * from public.misturas_lotes where id = any(p_lotes) order by pesado_em, id for update loop
    if l.situacao <> 'pesagem' then raise exception 'Estas bases não estão mais na pesagem (atualize a tela).'; end if;
    if l.data_producao is null then raise exception 'Bases "Sem programação" não podem ser enviadas: use-as numa programação primeiro.'; end if;
    if l.com_problema then raise exception 'Mistura devolvida com problema não pode ser enviada: descarte.'; end if;
    if v_n = 0 then v_prog := l.programacao_id; v_data := l.data_producao; v_ficha := l.ficha_id; v_mis := l.produto_id;
    elsif l.programacao_id is distinct from v_prog or l.data_producao <> v_data or l.ficha_id <> v_ficha then
      raise exception 'Envie uma programação por vez.';
    end if;
    v_n := v_n + 1; v_total := v_total + l.quantidade;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma base para enviar.'; end if;
  if coalesce(p_qtd, 0) <= 0 then raise exception 'Informe quantas bases vão.'; end if;
  if p_qtd > v_total + 0.00005 then raise exception 'Só há % bases aqui.', public._fmt(v_total); end if;
  if v_data < public._hoje() then
    raise exception 'Estas bases eram para %, que já passou: remarque para hoje (ou outro dia) antes de enviar.', to_char(v_data, 'DD/MM');
  end if;
  if v_prog is not null and exists (select 1 from public.programacoes where id = v_prog and (situacao <> 'ativa' or finalizada_em is not null)) then
    raise exception 'A programação destas bases foi cancelada ou finalizada.';
  end if;
  -- transferência Pesagem → Produção Masseiras (enviada); data futura = liberada só na data de produção
  v_t := public._transf_mistura(v_pes, v_mac, v_mis, p_qtd, v_prog,
    case when v_data > public._hoje() then format('Bases da pesagem para %s (agendado)', to_char(v_data, 'DD/MM')) else 'Bases da pesagem' end);
  update public.transferencias set liberar_em = case when v_data > public._hoje() then v_data end,
         operador_id = nullif(current_setting('artas.operador', true), '')::bigint
   where id = v_t;
  for l in select * from public.misturas_lotes where id = any(p_lotes) order by pesado_em, id loop
    exit when v_resto <= 0.00005;
    v_q := least(l.quantidade, v_resto);
    v_id := public._lote_dividir(l.id, v_q);
    update public.misturas_lotes set situacao = case when v_data > public._hoje() then 'agendado' else 'enviado' end,
           transferencia_id = v_t, atualizado_em = now() where id = v_id;
    v_ids := v_ids || v_id;
    v_resto := v_resto - v_q;
  end loop;
  perform public._diario(case when v_data > public._hoje() then 'agendou' else 'enviou' end,
    jsonb_build_object('programacao_id', v_prog, 'ficha_id', v_ficha, 'transferencia_id', v_t, 'quantidade', p_qtd,
      'origem_id', v_pes, 'destino_id', v_mac, 'para', to_char(v_data, 'DD/MM/YYYY'), 'detalhe', jsonb_build_object('lotes', to_jsonb(v_ids))));
  return v_t;
end $$;
revoke execute on function public._enviar_lotes(bigint[], numeric) from public, anon, authenticated;

create or replace function public.enviar_mistura(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_lotes bigint[];
begin
  perform public._exigir('saida_receita');
  perform public._operador_acao(p, 'pesagem');
  if jsonb_typeof(coalesce(p->'lotes', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'lotes') > 200 then raise exception 'Lista inválida.'; end if;
  select array_agg((x)::bigint) into v_lotes from jsonb_array_elements_text(p->'lotes') x;
  return public._enviar_lotes(v_lotes, (p->>'quantidade')::numeric);
end $$;

-- cancela um envio da pesagem ainda NÃO RECEBIDO: os baldes voltam para a Pesagem (situação "na pesagem")
create or replace function public._cancelar_envio(p_t bigint, p_motivo text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare t public.transferencias; it record;
begin
  select * into t from public.transferencias where id = p_t for update;
  if not found then raise exception 'Envio não encontrado.'; end if;
  if t.situacao = 'recebida' then raise exception 'Estas bases já foram recebidas na masseira: só voltam pela devolução.'; end if;
  if t.situacao not in ('enviada', 'separada') then raise exception 'Este envio já está % e não pode ser cancelado.', t.situacao; end if;
  -- desfaz sem depender de quem pede "operar" a Pesagem (o papel já foi conferido por quem chamou)
  for it in select * from public.transferencia_itens where transferencia_id = p_t loop
    if t.situacao = 'enviada' then
      perform public._mov_local(it.produto_id, t.origem_id, 0, it.quantidade, 0, it.qtd2,
        jsonb_build_object('transferencia_id', p_t, 'etapa', 'cancelamento_envio', 'motivo', p_motivo, 'programacao_id', it.programacao_id,
                           'observacao', 'Envio cancelado: voltou para separado'));
    end if;
    perform public._mov_local(it.produto_id, t.origem_id, it.quantidade, -it.quantidade, it.qtd2, -it.qtd2,
      jsonb_build_object('transferencia_id', p_t, 'etapa', 'cancelamento_separacao', 'motivo', p_motivo, 'programacao_id', it.programacao_id,
                         'observacao', 'Separação cancelada: voltou para o disponível'));
  end loop;
  update public.transferencias set situacao = 'cancelada', cancelado_por = auth.uid(), cancelado_em = now(), cancelado_motivo = left(p_motivo, 500)
   where id = p_t;
  update public.misturas_lotes set situacao = 'pesagem', transferencia_id = null, atualizado_em = now()
   where transferencia_id = p_t and situacao in ('agendado','enviado');
  perform public._diario('cancelou_envio', jsonb_build_object('transferencia_id', p_t, 'motivo', p_motivo,
    'quantidade', (select sum(quantidade) from public.transferencia_itens where transferencia_id = p_t),
    'programacao_id', (select min(programacao_id) from public.transferencia_itens where transferencia_id = p_t)));
end $$;
revoke execute on function public._cancelar_envio(bigint, text) from public, anon, authenticated;

-- CANCELAR ENVIO (Pesagem › Mais ações): só envio da pesagem ainda não recebido; os baldes voltam para "na pesagem"
--   p: { transferencia_id, motivo, operador_id, pin }
create or replace function public.cancelar_envio_mistura(p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare v_t bigint := (p->>'transferencia_id')::bigint;
begin
  if not (public.pode('saida_receita') or public.pode('programacao')) then
    raise exception 'Sem permissão para esta ação.' using errcode = '42501';
  end if;
  perform public._operador_acao(p, 'pesagem');
  if length(btrim(coalesce(p->>'motivo', ''))) < 3 then raise exception 'Escreva o motivo.'; end if;
  if length(p->>'motivo') > 300 then raise exception 'Motivo muito longo (máximo 300 letras).'; end if;
  if not exists (select 1 from public.misturas_lotes where transferencia_id = v_t and situacao in ('agendado', 'enviado')) then
    raise exception 'Este envio não é de bases da pesagem (ou já foi recebido).';
  end if;
  perform public._cancelar_envio(v_t, btrim(p->>'motivo'));
end $$;
revoke execute on function public.cancelar_envio_mistura(jsonb) from public, anon;
grant execute on function public.cancelar_envio_mistura(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6. RECEBER: envio agendado só a partir da data; lotes acompanham; devolução e divergência
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receber_transferencia(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare t public.transferencias; it record; v_rec numeric; v_q2 numeric; v_dif numeric; v_nova bigint; v_tem_dif boolean := false;
        v_oper bigint := (p->>'operador_id')::bigint; v_j jsonb;
        v_pes bigint := public._local_tipo('pesagem'); v_mac bigint := public._local_tipo('maceiras');
        v_devol boolean; v_mist boolean; l record; v_falta numeric; v_id bigint; v_recebido_tot numeric := 0; v_env_tot numeric := 0;
begin
  select * into t from public.transferencias where id = (p->>'id')::bigint for update;
  if not found then raise exception 'Transferência não encontrada.'; end if;
  perform public._exigir_local(t.destino_id);
  if v_oper is not null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  if v_oper is not null then perform set_config('artas.operador', v_oper::text, true); end if;
  if t.situacao <> 'enviada' then raise exception 'Esta transferência está % (só dá para receber o que foi enviado).', t.situacao; end if;
  -- v2.43: envio agendado só pode ser recebido a partir das 00:00 (Brasília) da data de produção
  if t.liberar_em is not null and t.liberar_em > public._hoje() then
    raise exception 'Este envio é para a produção de % (%): só pode ser recebido a partir das 00:00 desse dia.',
      to_char(t.liberar_em, 'DD/MM'), (array['domingo','segunda','terça','quarta','quinta','sexta','sábado'])[extract(dow from t.liberar_em)::int + 1];
  end if;
  v_devol := (t.origem_id = v_mac and t.destino_id = v_pes);
  v_mist := (t.origem_id = v_pes and t.destino_id = v_mac);
  for it in select * from public.transferencia_itens where transferencia_id = t.id loop
    select x into v_j from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) x where (x->>'item_id')::bigint = it.id;
    v_rec := coalesce((v_j->>'recebido')::numeric, it.quantidade);
    v_q2 := coalesce((v_j->>'qtd2')::numeric, it.qtd2);
    if v_rec < 0 then raise exception 'Quantidade recebida não pode ser negativa.'; end if;
    if v_rec > it.quantidade + 0.0001 then raise exception 'Recebido maior que o enviado: confira (para sobras, use ajuste no destino).'; end if;
    update public.transferencia_itens set recebido = v_rec, qtd2_recebido = v_q2 where id = it.id;
    v_recebido_tot := v_recebido_tot + v_rec; v_env_tot := v_env_tot + it.quantidade;
    if v_rec > 0 then
      perform public._mov_local(it.produto_id, t.destino_id, v_rec, 0, v_q2, 0,
        jsonb_build_object('transferencia_id', t.id, 'etapa', 'recebimento', 'requisicao_id', t.requisicao_id, 'operador_id', v_oper,
                           'programacao_id', it.programacao_id,
                           'observacao', format('Recebido de %s', public._nome_local(t.origem_id))));
    end if;
    v_dif := round(it.quantidade - v_rec, 4);
    if v_dif > 0 then
      if not v_tem_dif then
        insert into public.transferencias (origem_id, destino_id, situacao, requisicao_id, anterior_id, observacao, separado_por)
        values (t.origem_id, t.destino_id, 'separada', t.requisicao_id, t.id,
                format('Diferença do recebimento da transferência nº %s: voltou para separado na origem (enviar de novo ou cancelar).', t.id), auth.uid())
        returning id into v_nova;
        v_tem_dif := true;
      end if;
      insert into public.transferencia_itens (transferencia_id, produto_id, quantidade, qtd2, requisicao_item_id, programacao_id)
      values (v_nova, it.produto_id, v_dif, case when it.qtd2 is not null then greatest(it.qtd2 - coalesce(v_q2,0), 0) end,
              it.requisicao_item_id, it.programacao_id);
      perform public._mov_local(it.produto_id, t.origem_id, 0, v_dif, 0, case when it.qtd2 is not null then greatest(it.qtd2 - coalesce(v_q2,0), 0) end,
        jsonb_build_object('transferencia_id', v_nova, 'etapa', 'diferenca_volta', 'programacao_id', it.programacao_id,
                           'observacao', format('Diferença do recebimento nº %s voltou para separado', t.id)));
    end if;
  end loop;
  if v_tem_dif and public._texto(p,'observacao') is null then
    raise exception 'Chegou menos do que foi enviado: escreva uma observação (o que aconteceu).';
  end if;
  update public.transferencias set situacao = 'recebida', recebido_por = auth.uid(), recebido_em = now(),
         recebido_obs = public._texto(p,'observacao'), operador_id = coalesce(v_oper, operador_id)
   where id = t.id;

  -- v2.43: os LOTES de mistura acompanham o recebimento (o que não chegou fica em "divergência")
  if v_mist or v_devol then
    v_falta := v_env_tot - v_recebido_tot;
    for l in select * from public.misturas_lotes where transferencia_id = t.id and situacao in ('agendado','enviado','devolvendo')
              order by pesado_em desc, id desc for update loop
      if v_falta > 0.00005 then
        v_id := public._lote_dividir(l.id, least(l.quantidade, v_falta));
        update public.misturas_lotes set situacao = 'divergencia', transferencia_id = v_nova, atualizado_em = now() where id = v_id;
        v_falta := v_falta - least(l.quantidade, v_falta);
      end if;
    end loop;
    update public.misturas_lotes set situacao = case when v_devol then 'pesagem' else 'recebido' end, atualizado_em = now()
     where transferencia_id = t.id and situacao in ('agendado','enviado','devolvendo');
    perform public._diario(case when v_devol then 'recebeu_devolucao' else 'recebeu' end,
      jsonb_build_object('transferencia_id', t.id, 'quantidade', v_recebido_tot, 'origem_id', t.origem_id, 'destino_id', t.destino_id,
        'programacao_id', (select min(programacao_id) from public.transferencia_itens where transferencia_id = t.id),
        'ficha_id', (select min(ficha_id) from public.misturas_lotes where transferencia_id = t.id)));
    if v_tem_dif then
      perform public._diario('divergencia', jsonb_build_object('transferencia_id', t.id, 'quantidade', v_env_tot - v_recebido_tot,
        'de', public._fmt(v_env_tot), 'para', public._fmt(v_recebido_tot), 'motivo', public._texto(p,'observacao'),
        'origem_id', t.origem_id, 'destino_id', t.destino_id,
        'programacao_id', (select min(programacao_id) from public.transferencia_itens where transferencia_id = t.id)));
      perform public._avisar_engenharia('divergencia', format('%s: enviadas %s, recebidas %s bases (%s → %s). %s',
        case when v_devol then 'Devolução da masseira' else 'Envio da pesagem' end, public._fmt(v_env_tot), public._fmt(v_recebido_tot),
        public._nome_local(t.origem_id), public._nome_local(t.destino_id), coalesce(public._texto(p,'observacao'), '')),
        (select min(programacao_id) from public.transferencia_itens where transferencia_id = t.id));
    end if;
  end if;
  return v_nova;
end $function$;
revoke execute on function public.receber_transferencia(jsonb) from public, anon;
grant execute on function public.receber_transferencia(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 7. USAR baldes "Sem programação" numa programação (sem baixar matéria-prima de novo)
--    p: { programacao_id, quantidade, operador_id, pin }  · os mais antigos primeiro
-- ---------------------------------------------------------------------
create or replace function public.usar_mistura(p jsonb)
returns numeric language plpgsql security definer set search_path = public, pg_temp as $$
declare v_prog public.programacoes; v_q numeric := (p->>'quantidade')::numeric; v_disp numeric; v_falta numeric;
        l record; v_resto numeric; v_t numeric; v_id bigint; v_ids bigint[] := '{}';
begin
  perform public._exigir('saida_receita');
  perform public._operador_acao(p, 'pesagem');
  select * into v_prog from public.programacoes where id = (p->>'programacao_id')::bigint for update;
  if not found or v_prog.situacao <> 'ativa' or v_prog.finalizada_em is not null then raise exception 'Programação não encontrada, cancelada ou finalizada.'; end if;
  if v_prog.data < public._hoje() then raise exception 'Esta programação é de um dia que já passou.'; end if;
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantas bases vai usar.'; end if;
  select coalesce(sum(quantidade), 0) into v_disp from public.misturas_lotes
   where situacao = 'pesagem' and programacao_id is null and data_producao is null and not com_problema and ficha_id = v_prog.ficha_id;
  v_falta := greatest(v_prog.quantidade - public._pesado_prog(v_prog.id), 0);
  -- segurança alimentar (revisão dos prints): balde que voltou COM PROBLEMA nunca é reaproveitado
  if p ? 'lotes' and exists (select 1 from public.misturas_lotes where id in (select (jsonb_array_elements_text(p->'lotes'))::bigint) and com_problema) then
    raise exception 'Base devolvida com problema não pode ser usada: descarte.';
  end if;
  if v_disp <= 0.00005 and exists (select 1 from public.misturas_lotes where situacao = 'pesagem' and programacao_id is null and com_problema and ficha_id = v_prog.ficha_id) then
    raise exception 'As bases desta massa voltaram com problema e não podem ser usadas: descarte.';
  end if;
  if v_q > v_disp + 0.00005 then raise exception 'Só há % bases desta massa sem programação.', public._fmt(v_disp); end if;
  if v_q > v_falta + 0.00005 then raise exception 'Esta programação só precisa de mais % bases.', public._fmt(v_falta); end if;
  v_resto := v_q;
  for l in select * from public.misturas_lotes
            where situacao = 'pesagem' and programacao_id is null and data_producao is null and not com_problema and ficha_id = v_prog.ficha_id
            order by pesado_em, id for update loop
    exit when v_resto <= 0.00005;
    v_t := least(l.quantidade, v_resto);
    v_id := public._lote_dividir(l.id, v_t);
    update public.misturas_lotes set programacao_id = v_prog.id, data_producao = v_prog.data, do_estoque = true, atualizado_em = now() where id = v_id;
    v_ids := v_ids || v_id;
    v_resto := v_resto - v_t;
  end loop;
  perform public._diario('usou_estoque', jsonb_build_object('programacao_id', v_prog.id, 'ficha_id', v_prog.ficha_id, 'quantidade', v_q,
    'para', to_char(v_prog.data, 'DD/MM/YYYY'), 'detalhe', jsonb_build_object('lotes', to_jsonb(v_ids))));
  return v_q;
end $$;

-- ---------------------------------------------------------------------
-- 8. REMARCAR / ANTECIPAR baldes (na pesagem ou agendados, ainda não recebidos)
--    p: { lotes: [ids], quantidade, destino_id (programação da mesma receita na nova data), motivo, operador_id, pin }
--    A programação antiga DIMINUI na mesma quantidade (chegou a zero = "Cancelada por remarcação"); aviso só à engenharia.
-- ---------------------------------------------------------------------
create or replace function public.remarcar_mistura(p jsonb)
returns numeric language plpgsql security definer set search_path = public, pg_temp as $$
declare v_q numeric := (p->>'quantidade')::numeric; v_dest public.programacoes; v_orig public.programacoes; l record;
        v_lotes bigint[]; v_total numeric := 0; v_prog bigint; v_n int := 0; v_ts bigint[] := '{}'; v_t bigint; v_resto numeric;
        v_x numeric; v_id bigint; v_motivo text := nullif(btrim(coalesce(p->>'motivo', '')), ''); v_falta numeric;
        v_data_ant date; v_reenviar record;
begin
  if not (public.pode('saida_receita') or public.pode('programacao')) then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  perform public._operador_acao(p, case when public.pode('programacao') then null else 'pesagem' end);
  if v_motivo is null or length(v_motivo) < 3 then raise exception 'Informe o motivo.'; end if;
  if length(v_motivo) > 300 then raise exception 'Motivo muito longo (máximo 300 letras).'; end if;
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantas bases.'; end if;
  if jsonb_typeof(coalesce(p->'lotes', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'lotes') > 200 then raise exception 'Lista inválida.'; end if;
  select array_agg((x)::bigint) into v_lotes from jsonb_array_elements_text(p->'lotes') x;
  for l in select * from public.misturas_lotes where id = any(v_lotes) order by pesado_em, id for update loop
    if l.situacao not in ('pesagem','agendado') then raise exception 'Só dá para remarcar bases na pesagem ou agendadas (não recebidas).'; end if;
    if l.programacao_id is null then raise exception 'Bases sem programação: use "Usar" na programação de destino.'; end if;
    if v_n = 0 then v_prog := l.programacao_id; v_data_ant := l.data_producao;
    elsif l.programacao_id <> v_prog then raise exception 'Remarque uma programação por vez.'; end if;
    v_n := v_n + 1; v_total := v_total + l.quantidade;
    if l.situacao = 'agendado' and not (l.transferencia_id = any(v_ts)) then v_ts := v_ts || l.transferencia_id; end if;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma base escolhida.'; end if;
  if v_q > v_total + 0.00005 then raise exception 'Só há % bases aqui.', public._fmt(v_total); end if;
  select * into v_orig from public.programacoes where id = v_prog for update;
  select * into v_dest from public.programacoes where id = (p->>'destino_id')::bigint for update;
  if not found or v_dest.situacao <> 'ativa' or v_dest.finalizada_em is not null then
    raise exception 'Escolha a programação de destino (programe a massa na nova data antes, se ainda não houver).';
  end if;
  if v_dest.id = v_orig.id then raise exception 'Escolha outra data.'; end if;
  if v_dest.ficha_id <> v_orig.ficha_id then raise exception 'A programação de destino precisa ser da mesma massa.'; end if;
  if v_dest.data < public._hoje() then raise exception 'Não dá para remarcar para um dia que já passou.'; end if;
  v_falta := greatest(v_dest.quantidade - public._pesado_prog(v_dest.id), 0);
  if v_q > v_falta + 0.00005 then raise exception 'A programação de % só precisa de mais % bases.', to_char(v_dest.data, 'DD/MM'), public._fmt(v_falta); end if;

  -- agendados: o envio é cancelado; os baldes que não forem remarcados voltam a ser agendados como estavam
  foreach v_t in array v_ts loop perform public._cancelar_envio(v_t, 'Remarcação: ' || v_motivo); end loop;

  v_resto := v_q;
  for l in select * from public.misturas_lotes where id = any(v_lotes) or (lote_pai_id = any(v_lotes) and situacao = 'pesagem')
            order by pesado_em, id for update loop
    exit when v_resto <= 0.00005;
    if l.situacao <> 'pesagem' or l.programacao_id <> v_orig.id then continue; end if;
    v_x := least(l.quantidade, v_resto);
    v_id := public._lote_dividir(l.id, v_x);
    update public.misturas_lotes set programacao_id = v_dest.id, data_producao = v_dest.data, atualizado_em = now() where id = v_id;
    v_resto := v_resto - v_x;
  end loop;

  -- a programação antiga diminui (senão volta a pedir "falta pesar" e produz 2 vezes)
  perform set_config('artas.motivo', 'Remarcação: ' || v_motivo, true);
  perform set_config('artas.motivo_codigo', 'remarcacao', true);
  if v_orig.quantidade - v_q <= 0.00005 then
    update public.programacoes set situacao = 'cancelada', cancelado_motivo = 'Cancelada por remarcação: ' || v_motivo,
           atualizado_em = now(), atualizado_por = auth.uid() where id = v_orig.id;
  else
    update public.programacoes set quantidade = quantidade - v_q, atualizado_em = now(), atualizado_por = auth.uid() where id = v_orig.id;
  end if;
  perform set_config('artas.motivo', '', true);
  perform set_config('artas.motivo_codigo', '', true);

  -- o que sobrou dos envios cancelados volta a ser agendado/enviado como estava
  for v_reenviar in select array_agg(id) ids, sum(quantidade) q from public.misturas_lotes
                     where programacao_id = v_orig.id and situacao = 'pesagem' and id in (
                       select id from public.misturas_lotes where id = any(v_lotes) or lote_pai_id = any(v_lotes))
                       and cardinality(v_ts) > 0 loop
    if v_reenviar.q is not null and v_orig.quantidade - v_q > 0.00005 and v_data_ant >= public._hoje() then
      perform public._enviar_lotes(v_reenviar.ids, v_reenviar.q);
    end if;
  end loop;

  perform public._diario(case when v_dest.data < v_orig.data then 'antecipou' else 'remarcou' end,
    jsonb_build_object('programacao_id', v_orig.id, 'ficha_id', v_orig.ficha_id, 'quantidade', v_q,
      'de', to_char(v_orig.data, 'DD/MM/YYYY'), 'para', to_char(v_dest.data, 'DD/MM/YYYY'), 'motivo', v_motivo,
      'detalhe', jsonb_build_object('destino_programacao_id', v_dest.id)));
  -- a programação de destino também registra que recebeu os baldes (linha do tempo dela)
  perform public._diario(case when v_dest.data < v_orig.data then 'antecipou' else 'remarcou' end,
    jsonb_build_object('programacao_id', v_dest.id, 'ficha_id', v_dest.ficha_id, 'quantidade', v_q,
      'de', to_char(v_orig.data, 'DD/MM/YYYY'), 'para', to_char(v_dest.data, 'DD/MM/YYYY'), 'motivo', v_motivo,
      'detalhe', jsonb_build_object('origem_programacao_id', v_orig.id)));
  perform public._avisar_engenharia('remarcacao', format('%s %s %s de %s: de %s para %s. A programação de %s passou de %s para %s. Motivo: %s',
    case when v_dest.data < v_orig.data then 'Antecipada' else 'Remarcada' end || case when v_q = 1 then '' else 's' end,
    public._fmt(v_q), case when v_q = 1 then 'base' else 'bases' end,
    (select nome from public.fichas_tecnicas where id = v_orig.ficha_id), to_char(v_orig.data, 'DD/MM'), to_char(v_dest.data, 'DD/MM'),
    to_char(v_orig.data, 'DD/MM'), public._fmt(v_orig.quantidade), public._fmt(greatest(v_orig.quantidade - v_q, 0)), v_motivo), v_orig.id);
  return v_q;
end $$;

-- ---------------------------------------------------------------------
-- 9. DEVOLVER da masseira para a pesagem (sobra; motivo obrigatório; permitido para dia anterior)
--    p: { programacao_id, quantidade, motivo_codigo, motivo_texto, operador_id, pin }
-- ---------------------------------------------------------------------
create or replace function public._sobra_prog(p_id bigint)
returns numeric language sql stable security definer set search_path = public, pg_temp as $$
  with mac as (select public._local_tipo('maceiras') id, public._local_tipo('pesagem') pes)
  select greatest(
    coalesce((select sum(coalesce(ti.recebido,0)) from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id, mac
               where ti.programacao_id = p_id and t.origem_id = mac.pes and t.destino_id = mac.id and t.situacao = 'recebida'), 0)
  - coalesce((select sum(ti.quantidade) from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id, mac
               where ti.programacao_id = p_id and t.origem_id = mac.id and t.situacao in ('separada','enviada','recebida')), 0)
  - coalesce((select sum(-m.quantidade) from public.movimentos m, mac where m.tipo = 'perda' and m.local_id = mac.id and m.programacao_id = p_id), 0)
  - coalesce((select count(*) from public.bateladas b where b.programacao_id = p_id and b.situacao <> 'cancelada'), 0), 0)
$$;
revoke execute on function public._sobra_prog(bigint) from public, anon, authenticated;

create or replace function public.devolver_mistura(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_prog public.programacoes; v_q numeric := (p->>'quantidade')::numeric; v_sobra numeric; v_cod text; v_txt text;
        v_mac bigint := public._local_tipo('maceiras'); v_pes bigint := public._local_tipo('pesagem'); v_mis bigint; v_t bigint;
        v_oper bigint; l record; v_resto numeric; v_x numeric; v_id bigint; v_custo numeric;
begin
  perform public._exigir('batelada');
  v_oper := public._operador_acao(p, null);
  if v_oper is null then raise exception 'Escolha o seu nome e digite a senha.'; end if;
  v_cod := public._motivo(p, array['sem_tempo','maquina','pessoal','massa_problema','outro']);
  v_txt := case v_cod when 'sem_tempo' then 'Não houve tempo para produzir' when 'maquina' then 'Máquina parada ou com defeito'
                      when 'pessoal' then 'Faltou pessoal na produção' when 'massa_problema' then 'Massa com problema (contaminada, caiu)'
                      else btrim(p->>'motivo_texto') end;
  if v_cod <> 'outro' and nullif(btrim(coalesce(p->>'motivo_texto','')), '') is not null then v_txt := v_txt || ': ' || btrim(p->>'motivo_texto'); end if;
  select * into v_prog from public.programacoes where id = (p->>'programacao_id')::bigint;
  if not found then raise exception 'Programação não encontrada.'; end if;
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantas bases vai devolver.'; end if;
  v_sobra := public._sobra_prog(v_prog.id);
  if v_q > v_sobra + 0.00005 then raise exception 'Só sobraram % bases desta massa aqui.', public._fmt(v_sobra); end if;
  v_mis := public._mistura_da_ficha(v_prog.ficha_id);
  v_t := public._transf_mistura(v_mac, v_pes, v_mis, v_q, v_prog.id, 'Devolução da masseira: ' || v_txt);
  update public.transferencias set operador_id = v_oper where id = v_t;
  -- os baldes saem da programação (lotes recebidos) e viajam como "devolvendo"
  v_resto := v_q;
  for l in select * from public.misturas_lotes where programacao_id = v_prog.id and situacao = 'recebido' order by pesado_em desc, id desc for update loop
    exit when v_resto <= 0.00005;
    v_x := least(l.quantidade, v_resto);
    v_id := public._lote_dividir(l.id, v_x);
    update public.misturas_lotes set situacao = 'devolvendo', programacao_id = null, data_producao = null, origem = 'devolvida',
           do_estoque = false, devolvido_de_prog = v_prog.id, devolvido_em = now(), com_problema = (v_cod = 'massa_problema'),
           motivo_codigo = v_cod, motivo_texto = left(v_txt, 300), transferencia_id = v_t, atualizado_em = now()
     where id = v_id;
    v_resto := v_resto - v_x;
  end loop;
  if v_resto > 0.00005 then   -- baldes de antes da v2.43 (sem lote): cria o lote com o custo médio da mistura
    select custo_medio into v_custo from public.produtos where id = v_mis;
    insert into public.misturas_lotes (ficha_id, produto_id, quantidade, situacao, origem, devolvido_de_prog, devolvido_em, com_problema,
                                       motivo_codigo, motivo_texto, transferencia_id, custo_unitario, pesado_em)
    values (v_prog.ficha_id, v_mis, v_resto, 'devolvendo', 'devolvida', v_prog.id, now(), v_cod = 'massa_problema', v_cod, left(v_txt, 300), v_t,
            v_custo, now());
  end if;
  perform public._diario('devolveu', jsonb_build_object('programacao_id', v_prog.id, 'ficha_id', v_prog.ficha_id, 'transferencia_id', v_t,
    'quantidade', v_q, 'origem_id', v_mac, 'destino_id', v_pes, 'motivo_codigo', v_cod, 'motivo', v_txt, 'operador_id', v_oper));
  return v_t;
end $$;

-- ---------------------------------------------------------------------
-- 10. DESCARTAR o balde (só na Pesagem): perda com o custo da pesagem original + aviso à engenharia
--     p: { lotes: [ids], quantidade, motivo_codigo, motivo_texto, operador_id, pin }
-- ---------------------------------------------------------------------
create or replace function public.descartar_mistura(p jsonb)
returns numeric language plpgsql security definer set search_path = public, pg_temp as $$
declare v_q numeric := (p->>'quantidade')::numeric; v_cod text; v_txt text; v_lotes bigint[]; l record; v_total numeric := 0;
        v_resto numeric; v_x numeric; v_id bigint; v_custo numeric := 0; v_pes bigint := public._local_tipo('pesagem'); v_oper bigint;
        v_ficha bigint; v_prog bigint; v_mis bigint; v_n int := 0;
begin
  perform public._exigir('saida_receita');
  v_oper := public._operador_acao(p, 'pesagem');
  v_cod := public._motivo(p, array['contaminacao','caiu','sujeira','tempo','outro']);
  v_txt := case v_cod when 'contaminacao' then 'Contaminação' when 'caiu' then 'Caiu ou derramou' when 'sujeira' then 'Sujeira ou corpo estranho'
                      when 'tempo' then 'Passou do tempo de uso' else btrim(p->>'motivo_texto') end;
  if v_cod <> 'outro' and nullif(btrim(coalesce(p->>'motivo_texto','')), '') is not null then v_txt := v_txt || ': ' || btrim(p->>'motivo_texto'); end if;
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantas bases vai descartar.'; end if;
  if jsonb_typeof(coalesce(p->'lotes', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'lotes') > 200 then raise exception 'Lista inválida.'; end if;
  select array_agg((x)::bigint) into v_lotes from jsonb_array_elements_text(p->'lotes') x;
  for l in select * from public.misturas_lotes where id = any(v_lotes) for update loop
    if l.situacao <> 'pesagem' then raise exception 'Só dá para descartar mistura que está na Pesagem.'; end if;
    if v_n = 0 then v_ficha := l.ficha_id; v_mis := l.produto_id; v_prog := l.programacao_id;
    elsif l.ficha_id <> v_ficha then raise exception 'Descarte uma massa por vez.'; end if;
    v_n := v_n + 1; v_total := v_total + l.quantidade;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma base escolhida.'; end if;
  if v_q > v_total + 0.00005 then raise exception 'Só há % bases aqui.', public._fmt(v_total); end if;
  v_resto := v_q;
  for l in select * from public.misturas_lotes where id = any(v_lotes) order by com_problema desc, pesado_em, id loop
    exit when v_resto <= 0.00005;
    v_x := least(l.quantidade, v_resto);
    v_id := public._lote_dividir(l.id, v_x);
    update public.misturas_lotes set situacao = 'descartado', motivo_codigo = v_cod, motivo_texto = left(v_txt, 300), atualizado_em = now() where id = v_id;
    v_custo := v_custo + v_x * coalesce(l.custo_unitario, 0);
    perform public._movimentar(l.produto_id, 'perda', -v_x, null,
      jsonb_build_object('local_id', v_pes, 'motivo', 'Descarte de mistura: ' || v_txt, 'programacao_id', l.programacao_id, 'operador_id', v_oper,
                         'observacao', format('Descarte na pesagem (lote %s)', v_id)));
    perform public._diario('descartou', jsonb_build_object('programacao_id', l.programacao_id, 'ficha_id', l.ficha_id, 'lote_id', v_id,
      'quantidade', v_x, 'origem_id', v_pes, 'motivo_codigo', v_cod, 'motivo', v_txt, 'custo', round(v_x * coalesce(l.custo_unitario, 0), 4),
      'operador_id', v_oper));
    v_resto := v_resto - v_x;
  end loop;
  perform public._avisar_engenharia('descarte', format('%s %s %s de %s na pesagem. Motivo: %s',
    case when v_q = 1 then 'Descartada' else 'Descartadas' end, public._fmt(v_q), case when v_q = 1 then 'base' else 'bases' end, (select nome from public.fichas_tecnicas where id = v_ficha), v_txt), v_prog);
  return v_q;
end $$;

-- ---------------------------------------------------------------------
-- 11. PERDA DA MASSA (na masseira): a batelada que está batendo deu problema. Nada volta ao estoque.
--     p: { batelada_id, motivo_codigo, motivo_texto, operador_id, pin }
-- ---------------------------------------------------------------------
create or replace function public.perder_massa(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare b public.bateladas; v_cod text; v_txt text; v_oper bigint;
begin
  perform public._exigir('batelada');
  v_oper := public._operador_acao(p, null);
  if v_oper is null and not public.pode('finalizar_batelada') then raise exception 'Escolha o seu nome e digite a senha.'; end if;
  v_cod := public._motivo(p, array['ponto','temperatura','maquina','caiu','outro']);
  v_txt := case v_cod when 'ponto' then 'Passou do ponto / fermentou demais' when 'temperatura' then 'Temperatura errada'
                      when 'maquina' then 'Máquina deu problema' when 'caiu' then 'Caiu ou contaminou' else btrim(p->>'motivo_texto') end;
  if v_cod <> 'outro' and nullif(btrim(coalesce(p->>'motivo_texto','')), '') is not null then v_txt := v_txt || ': ' || btrim(p->>'motivo_texto'); end if;
  select * into b from public.bateladas where id = (p->>'batelada_id')::bigint for update;
  if not found then raise exception 'Batelada não encontrada.'; end if;
  if b.situacao <> 'em_producao' then raise exception 'Só dá para registrar perda de massa de uma batelada que está batendo.'; end if;
  update public.bateladas set perdida = true, perda_motivo_codigo = v_cod, perda_motivo = left(v_txt, 300) where id = b.id;
  perform public._finalizar_bateladas(jsonb_build_object('itens', jsonb_build_array(jsonb_build_object('id', b.id, 'quantidade', 0))), v_oper);
  update public.bateladas set observacao = left(concat_ws(' | ', observacao, 'Massa perdida: ' || v_txt), 1000) where id = b.id;
  perform public._avisar_engenharia('perda_massa', format('Massa perdida na masseira: %s (batelada nº %s). Motivo: %s',
    (select nome from public.fichas_tecnicas where id = b.ficha_id), b.id, v_txt), b.programacao_id);
  return b.id;
end $$;

-- ---------------------------------------------------------------------
-- 12. CANCELAR PROGRAMAÇÃO: baldes na pesagem e agendados (não recebidos) viram "Sem programação"
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cancelar_programacao(p_id bigint, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_t bigint;
begin
  perform public._exigir('programacao');
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo do cancelamento.'; end if;
  update public.programacoes set situacao = 'cancelada', cancelado_motivo = btrim(p_motivo),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_id and situacao = 'ativa' and finalizada_em is null;
  if not found then raise exception 'Programação não encontrada, já cancelada ou já finalizada.'; end if;
  -- v2.43: envios agendados ou a caminho (não recebidos) são cancelados e os baldes voltam para a Pesagem
  for v_t in select distinct transferencia_id from public.misturas_lotes
              where programacao_id = p_id and situacao in ('agendado','enviado') and transferencia_id is not null loop
    perform public._cancelar_envio(v_t, 'Programação cancelada: ' || btrim(p_motivo));
  end loop;
  update public.misturas_lotes set programacao_id = null, data_producao = null, do_estoque = false, atualizado_em = now()
   where programacao_id = p_id and situacao = 'pesagem';
  -- os já recebidos na masseira voltam pela devolução (aparecem como sobra no tablet da masseira)
end $function$;
revoke execute on function public.cancelar_programacao(bigint, text) from public, anon;
grant execute on function public.cancelar_programacao(bigint, text) to authenticated;

-- ---------------------------------------------------------------------
-- 13. "PESADO" PELOS LOTES nas funções da programação
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.salvar_programacao(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_old public.programacoes; v_feito numeric := 0;
        v_qtd numeric := (p->>'quantidade')::numeric; v_data date := (p->>'data')::date;
        v_ficha bigint := (p->>'ficha_id')::bigint; v_itens jsonb := null; itj jsonb;
        v_mac bigint := (p->>'maceira_id')::bigint; v_op bigint := (p->>'operador_id')::bigint; v_pri int := (p->>'prioridade')::int;
begin
  perform public._exigir('programacao');
  if v_data is null then raise exception 'Informe o dia da produção.'; end if;
  if coalesce(v_qtd, 0) <= 0 then raise exception 'Informe quantas receitas programar.'; end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Receita não encontrada ou inativa.';
  end if;
  if v_mac is null and v_id is null then   -- sugestão: primeira maceira da linha da receita
    select m.id into v_mac from public.maceiras m join public.fichas_tecnicas f on f.id = v_ficha
     where m.ativa and f.linha_id = any(m.linhas) order by m.ordem, m.id limit 1;
  end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) > 0 then
    v_itens := '[]'::jsonb;
    for itj in select * from jsonb_array_elements(p->'itens') loop
      if coalesce((itj->>'quantidade')::numeric, 0) <= 0 then continue; end if;
      if not exists (select 1 from public.produtos where id = (itj->>'produto_id')::bigint and categoria = 'materia_prima') then
        raise exception 'A receita só aceita matéria-prima.';
      end if;
      perform public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
      v_itens := v_itens || jsonb_build_array(jsonb_build_object('produto_id', (itj->>'produto_id')::bigint,
        'quantidade', (itj->>'quantidade')::numeric, 'unidade', itj->>'unidade'));
    end loop;
    if jsonb_array_length(v_itens) = 0 then raise exception 'A receita alterada precisa de pelo menos 1 ingrediente.'; end if;
  end if;

  if v_id is null then
    if v_pri is null then
      select coalesce(max(prioridade), 0) + 1 into v_pri from public.programacoes
       where data = v_data and situacao = 'ativa' and maceira_id is not distinct from v_mac;
    end if;
    insert into public.programacoes (data, ficha_id, quantidade, itens_alterados, observacao, criado_por, atualizado_em, atualizado_por,
                                     maceira_id, operador_id, prioridade)
    values (v_data, v_ficha, v_qtd, v_itens, public._texto(p,'observacao'), auth.uid(), now(), auth.uid(), v_mac, v_op, v_pri)
    returning id into v_id;
    return v_id;
  end if;

  select * into v_old from public.programacoes where id = v_id for update;
  if not found then raise exception 'Programação não encontrada.'; end if;
  if v_old.situacao <> 'ativa' then raise exception 'Esta programação foi cancelada.'; end if;
  if v_old.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
  v_feito := public._pesado_prog(v_id);   -- v2.43: baldes pesados ou usados do estoque (pelos lotes)
  if v_feito > 0 and (v_data <> v_old.data or v_ficha <> v_old.ficha_id) then
    raise exception 'Já houve pesagem nesta programação: o dia e a receita não podem mudar. Programe o restante em outro dia.';
  end if;
  if v_qtd < v_feito then
    raise exception 'Já foram pesadas % receitas desta programação; a quantidade não pode ficar menor.', public._fmt(v_feito);
  end if;
  update public.programacoes set data = v_data, ficha_id = v_ficha, quantidade = v_qtd, itens_alterados = v_itens,
    observacao = public._texto(p,'observacao'), maceira_id = case when p ? 'maceira_id' then v_mac else maceira_id end,
    operador_id = case when p ? 'operador_id' then v_op else operador_id end, prioridade = coalesce(v_pri, prioridade),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = v_id;
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.finalizar_programacao(p_id bigint, p_obs text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v public.programacoes; v_feito numeric; v_abertas int;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' then raise exception 'Programação não encontrada ou cancelada.'; end if;
  if v.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
  select count(*) into v_abertas from public.bateladas where programacao_id = p_id and situacao = 'em_producao';
  if v_abertas > 0 then raise exception 'Há % batelada(s) em produção: finalize-as antes de fechar a programação.', v_abertas; end if;
  select greatest(public._pesado_prog(p_id),
                  coalesce((select count(*) from public.bateladas where programacao_id = p_id and situacao = 'finalizada'), 0))
    into v_feito;
  if v_feito < v.quantidade - 0.0005 and nullif(btrim(coalesce(p_obs,'')), '') is null then
    raise exception 'Foram feitas % de % receitas: explique a diferença na observação.', public._fmt(v_feito), public._fmt(v.quantidade);
  end if;
  update public.programacoes set finalizada_em = now(), finalizada_por = auth.uid(),
    finalizada_obs = nullif(btrim(coalesce(p_obs,'')), ''), atualizado_em = now(), atualizado_por = auth.uid()
  where id = p_id;
end $function$;

CREATE OR REPLACE FUNCTION public.programacao_dia_resumo(p_data date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public._exigir('programacao');
  if p_data is null then raise exception 'Informe o dia.'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', g.id, 'ficha', f.nome, 'codigo', f.codigo, 'programado', g.quantidade,
      'feito', greatest(public._pesado_prog(g.id),
                        coalesce((select count(*) from public.bateladas where programacao_id = g.id and situacao = 'finalizada'), 0)),
      'batendo', (select count(*) from public.bateladas where programacao_id = g.id and situacao = 'em_producao'),
      'sobra', public._sobra_prog(g.id))   -- v2.43: baldes recebidos na masseira e não batidos nem devolvidos
      order by f.nome, g.id)
    from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
   where g.data = p_data and g.situacao = 'ativa' and g.finalizada_em is null), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.finalizar_dia(p_data date, p_obs text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
    select greatest(public._pesado_prog(v_g.id),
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
end $function$;

CREATE OR REPLACE FUNCTION public.previsao_producao(p_de date, p_ate date)
 RETURNS TABLE(data date, ficha_id bigint, codigo text, nome text, produto_final text, receitas numeric, receitas_pesadas numeric, rendimento_qtd numeric, rendimento_unidade text, previsto numeric, finalizada boolean, produzido numeric, bateladas_finalizadas numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  perform public._exigir('previsao_producao');
  if p_de is null or p_ate is null or p_ate < p_de then raise exception 'Período inválido.'; end if;
  if p_ate - p_de > 400 then raise exception 'Período máximo: 400 dias.'; end if;
  return query
  select pg.data, f.id, f.codigo, f.nome, f.produto_final,
         sum(pg.quantidade)::numeric,
         coalesce(sum(public._pesado_prog(pg.id)), 0)::numeric,   -- v2.43: pelos lotes (pesados + do estoque)
         f.rendimento_qtd, f.rendimento_unidade,
         case when f.rendimento_qtd is null then null else round(sum(pg.quantidade) * f.rendimento_qtd, 3) end,
         bool_and(pg.finalizada_em is not null),
         coalesce(sum((select sum(b.quantidade_produzida) from public.bateladas b where b.programacao_id = pg.id and b.situacao = 'finalizada')), 0)::numeric,
         coalesce(sum((select count(*) from public.bateladas b where b.programacao_id = pg.id and b.situacao = 'finalizada')), 0)::numeric
    from public.programacoes pg join public.fichas_tecnicas f on f.id = pg.ficha_id
   where pg.situacao = 'ativa' and pg.data between p_de and p_ate
   group by pg.data, f.id
   order by pg.data, f.nome;
end $function$;

-- ---------------------------------------------------------------------
-- 14. FLUXO DA PRODUÇÃO pelos lotes (+ agendado e do estoque)
-- ---------------------------------------------------------------------
drop function if exists public.fluxo_producao(date, date);
create or replace function public.fluxo_producao(p_de date, p_ate date)
returns table (programacao_id bigint, data date, ficha_id bigint, maceira_id bigint, operador_id bigint, prioridade integer,
               programado numeric, pesado numeric, enviado numeric, recebido numeric, devolvido numeric, perdido numeric,
               iniciado numeric, finalizado numeric, produzido numeric, finalizada boolean,
               a_pesar numeric, na_pesagem numeric, a_caminho numeric, pronto numeric, em_producao numeric,
               primeiro_recebimento timestamptz, ultimo_inicio timestamptz, agendado numeric, do_estoque numeric, perdidas numeric)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_mac bigint := public._local_tipo('maceiras'); v_pes bigint := public._local_tipo('pesagem'); v_hoje date := public._hoje();
begin
  if not (public.acesso_amplo() or public.pode('previsao_producao')) then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  return query
  with pg as (select * from public.programacoes g where g.situacao = 'ativa' and g.data between p_de and p_ate),
  lt as (select l.programacao_id,
                sum(l.quantidade) filter (where l.situacao in ('pesagem','agendado','enviado','recebido','divergencia')) q,
                sum(l.quantidade) filter (where l.situacao = 'pesagem') napes,
                sum(l.quantidade) filter (where l.situacao = 'agendado') agd,
                sum(l.quantidade) filter (where l.situacao in ('pesagem','agendado','enviado','recebido','divergencia') and l.do_estoque) est
           from public.misturas_lotes l where l.programacao_id in (select id from pg) group by 1),
  ti as (select ti.programacao_id,
                sum(ti.quantidade) filter (where t.origem_id = v_pes and t.destino_id = v_mac and t.situacao in ('enviada','recebida')
                                             and (t.liberar_em is null or t.liberar_em <= v_hoje)) env,
                sum(coalesce(ti.recebido,0)) filter (where t.origem_id = v_pes and t.destino_id = v_mac and t.situacao = 'recebida') rec,
                sum(ti.quantidade) filter (where t.origem_id = v_mac and t.situacao in ('separada','enviada','recebida')) dev,
                min(t.recebido_em) filter (where t.destino_id = v_mac and t.situacao = 'recebida') prim
           from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
          where ti.programacao_id in (select id from pg) group by 1),
  per as (select m.programacao_id, sum(-m.quantidade) q from public.movimentos m
           where m.tipo = 'perda' and m.local_id = v_mac and m.programacao_id in (select id from pg) group by 1),
  bt as (select b.programacao_id, count(*) filter (where b.situacao <> 'cancelada') ini,
                count(*) filter (where b.situacao = 'finalizada') fin,
                count(*) filter (where b.situacao = 'finalizada' and b.perdida) perd,
                sum(b.quantidade_produzida) filter (where b.situacao = 'finalizada') prod,
                max(b.iniciada_em) filter (where b.situacao <> 'cancelada') ult
           from public.bateladas b where b.programacao_id in (select id from pg) group by 1)
  select g.id, g.data, g.ficha_id, g.maceira_id, g.operador_id, g.prioridade,
         g.quantidade, coalesce(lt.q,0), coalesce(ti.env,0), coalesce(ti.rec,0), coalesce(ti.dev,0), coalesce(per.q,0),
         coalesce(bt.ini,0)::numeric, coalesce(bt.fin,0)::numeric, coalesce(bt.prod,0), g.finalizada_em is not null,
         greatest(g.quantidade - coalesce(lt.q,0), 0),
         coalesce(lt.napes,0),
         greatest(coalesce(ti.env,0) - coalesce(ti.rec,0), 0),
         greatest(coalesce(ti.rec,0) - coalesce(ti.dev,0) - coalesce(per.q,0) - coalesce(bt.ini,0), 0),
         greatest(coalesce(bt.ini,0) - coalesce(bt.fin,0), 0)::numeric,
         ti.prim, bt.ult, coalesce(lt.agd,0), coalesce(lt.est,0), coalesce(bt.perd,0)::numeric
    from pg g left join lt on lt.programacao_id = g.id left join ti on ti.programacao_id = g.id
    left join per on per.programacao_id = g.id left join bt on bt.programacao_id = g.id
   order by g.data, g.maceira_id nulls last, g.prioridade, g.id;
end $$;
revoke execute on function public.fluxo_producao(date, date) from public, anon;
grant execute on function public.fluxo_producao(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 15. MASSEIRA: "Receber e iniciar" não recebe envio agendado antes da data
-- ---------------------------------------------------------------------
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
              where tr.situacao = 'enviada' and tr.destino_id = v_mac and ti.produto_id = v_mis
                and (tr.liberar_em is null or tr.liberar_em <= public._hoje()) loop   -- v2.43: agendado só na data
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
end $function$;
revoke execute on function public.iniciar_batelada(jsonb) from public, anon;
grant execute on function public.iniciar_batelada(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 16. SOBRAS NA MASSEIRA e ALERTAS (calculados na hora; sem rotina agendada)
-- ---------------------------------------------------------------------
-- baldes recebidos na masseira e não batidos nem devolvidos: dias anteriores ou programação cancelada (últimos 15 dias)
create or replace function public.sobras_masseira()
returns table (programacao_id bigint, data date, ficha_id bigint, situacao text, sobra numeric, recebido_em timestamptz)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_mac bigint := public._local_tipo('maceiras'); v_pes bigint := public._local_tipo('pesagem');
begin
  if not public.acesso_amplo() then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  return query
  select g.id, g.data, g.ficha_id, g.situacao, public._sobra_prog(g.id),
         (select max(t.recebido_em) from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
           where ti.programacao_id = g.id and t.origem_id = v_pes and t.destino_id = v_mac and t.situacao = 'recebida')
    from public.programacoes g
   where g.data >= public._hoje() - 15 and (g.data < public._hoje() or g.situacao = 'cancelada')
     and exists (select 1 from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
                  where ti.programacao_id = g.id and t.destino_id = v_mac and t.situacao = 'recebida')
     and public._sobra_prog(g.id) > 0.00005
   order by g.data, g.id;
end $$;
revoke execute on function public.sobras_masseira() from public, anon;
grant execute on function public.sobras_masseira() to authenticated;

-- alertas da produção para a engenharia e a pesagem
create or replace function public.alertas_producao()
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v_mac bigint := public._local_tipo('maceiras'); v_pes bigint := public._local_tipo('pesagem'); v_hoje date := public._hoje();
begin
  if not public.acesso_amplo() then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  return jsonb_build_object(
    -- fim do dia: mistura de dia que passou parada na pesagem sem envio
    'na_pesagem_atrasada', coalesce((select jsonb_agg(jsonb_build_object('lote_id', l.id, 'ficha_id', l.ficha_id, 'quantidade', l.quantidade,
        'data_producao', l.data_producao, 'programacao_id', l.programacao_id) order by l.data_producao, l.id)
      from public.misturas_lotes l where l.situacao = 'pesagem' and l.data_producao < v_hoje), '[]'::jsonb),
    -- envio liberado e não recebido até o fim do dia
    'nao_recebidas', coalesce((select jsonb_agg(jsonb_build_object('transferencia_id', t.id, 'liberado', coalesce(t.liberar_em, (t.enviado_em at time zone 'America/Sao_Paulo')::date),
        'quantidade', (select sum(quantidade) from public.transferencia_itens where transferencia_id = t.id),
        'programacao_id', (select min(programacao_id) from public.transferencia_itens where transferencia_id = t.id),
        'devolucao', t.origem_id = v_mac) order by t.id)
      from public.transferencias t where t.situacao = 'enviada'
       and ((t.origem_id = v_pes and t.destino_id = v_mac) or (t.origem_id = v_mac and t.destino_id = v_pes))
       and coalesce(t.liberar_em, (t.enviado_em at time zone 'America/Sao_Paulo')::date) < v_hoje), '[]'::jsonb),
    -- sobra nas masseiras (recebido, não batido nem devolvido) de dia que passou
    'sobras', coalesce((select jsonb_agg(jsonb_build_object('programacao_id', s.programacao_id, 'ficha_id', s.ficha_id, 'data', s.data,
        'sobra', s.sobra, 'situacao', s.situacao, 'recebido_em', s.recebido_em) order by s.data)
      from public.sobras_masseira() s where s.data < v_hoje), '[]'::jsonb),
    -- divergências de envio/devolução ainda pendentes
    'divergencias', coalesce((select jsonb_agg(jsonb_build_object('lote_id', l.id, 'ficha_id', l.ficha_id, 'quantidade', l.quantidade,
        'transferencia_id', l.transferencia_id) order by l.id)
      from public.misturas_lotes l where l.situacao = 'divergencia'), '[]'::jsonb),
    -- avisos registrados para a engenharia ainda sem ciente
    'avisos', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'tipo', a.tipo, 'texto', a.texto, 'criado_em', a.criado_em,
        'programacao_id', a.programacao_id) order by a.id desc)
      from public.avisos_producao a where a.setor = 'engenharia' and a.ciente_em is null), '[]'::jsonb));
end $$;
revoke execute on function public.alertas_producao() from public, anon;
grant execute on function public.alertas_producao() to authenticated;

-- engenharia dá ciente dos avisos dela
create or replace function public.ciente_avisos_engenharia(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_n int;
begin
  perform public._exigir('programacao');
  if jsonb_typeof(coalesce(p->'ids', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'ids') > 500 then raise exception 'Lista inválida.'; end if;
  update public.avisos_producao set ciente_em = now(), ciente_por = auth.uid()
   where ciente_em is null and setor = 'engenharia' and id in (select (x)::bigint from jsonb_array_elements_text(p->'ids') x);
  get diagnostics v_n = row_count;
  return v_n;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.enviar_mistura(jsonb)','public.usar_mistura(jsonb)','public.remarcar_mistura(jsonb)',
                           'public.devolver_mistura(jsonb)','public.descartar_mistura(jsonb)','public.perder_massa(jsonb)',
                           'public.ciente_avisos_engenharia(jsonb)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 17. CARGA INICIAL DOS LOTES (só na primeira vez): o que já foi pesado antes da v2.43
--     Saldo da mistura que está na Pesagem = lotes "na pesagem" (das pesagens mais recentes); o resto já seguiu.
-- ---------------------------------------------------------------------
do $$
declare r record; x record; s numeric; v_pes bigint := public._local_tipo('pesagem'); q numeric; v_mis bigint;
begin
  if exists (select 1 from public.misturas_lotes) then return; end if;
  for r in select distinct public._mistura_da_ficha(pr.ficha_id) mis from public.producoes pr
           union select produto_id from public.estoque_local e join public.produtos p on p.id = e.produto_id
                  where e.local_id = v_pes and p.categoria = 'intermediario' and e.disponivel > 0.00005 loop
    s := greatest(coalesce((select disponivel from public.estoque_local where produto_id = r.mis and local_id = v_pes), 0), 0);
    for x in select pr.*, g.data as data_prog from public.producoes pr left join public.programacoes g on g.id = pr.programacao_id
              where public._mistura_da_ficha(pr.ficha_id) = r.mis order by pr.data_hora desc, pr.id desc loop
      q := least(s, x.multiplicador); s := s - q;
      if q > 0.00005 then
        insert into public.misturas_lotes (ficha_id, produto_id, quantidade, situacao, programacao_id, data_producao, pesado_em, producao_id, origem,
                                           troca_ingrediente, custo_unitario)
        values (x.ficha_id, r.mis, q, 'pesagem', x.programacao_id, case when x.programacao_id is not null then x.data_prog end, x.data_hora, x.id, 'legado',
                x.alterada, (select custo_medio from public.produtos where id = r.mis));
      end if;
      if x.multiplicador - q > 0.00005 then
        insert into public.misturas_lotes (ficha_id, produto_id, quantidade, situacao, programacao_id, data_producao, pesado_em, producao_id, origem,
                                           troca_ingrediente, custo_unitario)
        values (x.ficha_id, r.mis, x.multiplicador - q, 'recebido', x.programacao_id, coalesce(x.data_prog, (x.data_hora at time zone 'America/Sao_Paulo')::date),
                x.data_hora, x.id, 'legado', x.alterada, (select custo_medio from public.produtos where id = r.mis));
      end if;
    end loop;
    if s > 0.00005 then   -- saldo na pesagem sem pesagem registrada: "Sem programação"
      insert into public.misturas_lotes (ficha_id, produto_id, quantidade, situacao, pesado_em, origem, custo_unitario)
      select coalesce(p.ficha_id, (select pr.ficha_id from public.producoes pr where public._mistura_da_ficha(pr.ficha_id) = r.mis limit 1)),
             r.mis, s, 'pesagem', now(), 'legado', p.custo_medio
        from public.produtos p where p.id = r.mis and coalesce(p.ficha_id, (select pr.ficha_id from public.producoes pr where public._mistura_da_ficha(pr.ficha_id) = r.mis limit 1)) is not null;
    end if;
  end loop;
end $$;

insert into public.versao_banco (versao, descricao)
values ('2.43.0', 'Pesagem e masseiras: lotes de mistura, envio agendado, usar/remarcar/devolver/descartar, perda da massa e Diário da produção')
on conflict (versao) do nothing;

-- grafia "Masseira" também na função (cargo) dos usuários e nas células (complemento do X1 da v2.42; só textos de tela)
update public.perfis set funcao = replace(replace(funcao, 'Maceira', 'Masseira'), 'maceira', 'masseira') where funcao ilike '%maceira%';
update public.celulas set nome = replace(replace(nome, 'Maceira', 'Masseira'), 'maceira', 'masseira') where nome ilike '%maceira%';

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Tabelas novas com regra de acesso (RLS)' as verificacao,
       case when (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                   where n.nspname = 'public' and c.relname in ('misturas_lotes','producao_diario') and c.relrowsecurity and c.relforcerowsecurity) = 2
            then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Diário só aceita inclusão (gatilho)',
       case when exists (select 1 from pg_trigger where tgrelid = 'public.producao_diario'::regclass and tgname = 'so_inclusao')
             and not has_table_privilege('authenticated', 'public.producao_diario', 'insert')
             and not has_table_privilege('authenticated', 'public.misturas_lotes', 'update') then 'OK' else 'ATENÇÃO' end
union all
select 'Pesar não envia mais sozinho (fica na Pesagem)',
       case when pg_get_functiondef('public.registrar_producao(jsonb)'::regprocedure) not like '%criar_transferencia%'
             and pg_get_functiondef('public.registrar_producao(jsonb)'::regprocedure) like '%misturas_lotes%' then 'OK' else 'ATENÇÃO' end
union all
select 'Envio agendado só é recebido na data (horário de Brasília)',
       case when pg_get_functiondef('public.receber_transferencia(jsonb)'::regprocedure) like '%t.liberar_em > public._hoje()%'
             and pg_get_functiondef('public.iniciar_batelada(jsonb)'::regprocedure) like '%liberar_em%' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções novas protegidas (login + papel)',
       case when (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                   where n.nspname = 'public' and p.proname in ('enviar_mistura','usar_mistura','remarcar_mistura','devolver_mistura',
                     'descartar_mistura','perder_massa','sobras_masseira','alertas_producao','ciente_avisos_engenharia')
                     and p.prosecdef and not has_function_privilege('anon', p.oid, 'execute')) = 9 then 'OK' else 'ATENÇÃO' end
union all
select 'Base devolvida com problema nunca é reaproveitada',
       case when pg_get_functiondef('public.usar_mistura(jsonb)'::regprocedure) like '%not com_problema%'
             and pg_get_functiondef('public.usar_mistura(jsonb)'::regprocedure) like '%com problema não pode ser usada%' then 'OK' else 'ATENÇÃO' end
union all
select 'Funções internas fechadas para usuários',
       case when not has_function_privilege('authenticated', 'public._diario(text,jsonb)', 'execute')
             and not has_function_privilege('authenticated', 'public._lote_dividir(bigint,numeric)', 'execute')
             and not has_function_privilege('authenticated', 'public._enviar_lotes(bigint[],numeric)', 'execute')
             and not has_function_privilege('authenticated', 'public._cancelar_envio(bigint,text)', 'execute')
             and not has_function_privilege('authenticated', 'public._transf_mistura(bigint,bigint,bigint,numeric,bigint,text)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Lotes conferem com o saldo da mistura na Pesagem',
       case when not exists (
         select 1 from public.produtos p
          where p.categoria = 'intermediario'
            and abs(coalesce((select disponivel from public.estoque_local where produto_id = p.id and local_id = public._local_tipo('pesagem')), 0)
                    - coalesce((select sum(quantidade) from public.misturas_lotes where produto_id = p.id and situacao = 'pesagem'), 0)) > 0.001
            and coalesce((select disponivel from public.estoque_local where produto_id = p.id and local_id = public._local_tipo('pesagem')), 0) >= 0)
       then 'OK' else 'ATENÇÃO (conferir)' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.43.0') then 'OK (2.43.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- ATUALIZAÇÃO DO BANCO v2.44 (17/12/2026) · REQUISIÇÃO: SÓ QUEM PEDIU CANCELA
-- Pedido do dono depois do teste: o almoxarifado (quem ATENDE) conseguia cancelar a requisição do PCP; e qualquer
-- pessoa com o papel de pedir conseguia cancelar a de outra pessoa.
-- Regra nova (cancelar_requisicao):
--   • só QUEM FEZ a requisição (solicitante) cancela; o administrador também (emergência: pessoa saiu, erro).
--     O almoxarifado NÃO cancela: se não puder atender, a requisição fica pendente.
--   • "Cancelar" só se NADA foi separado nem enviado.
--   • "Encerrar o que falta" (já chegou uma parte) só se NÃO houver separação/envio em andamento.
-- Continua igual: a separação (antes de enviar) e o envio (antes de receber) são desfeitos por quem atende, em
-- Transferências (cancelar_transferencia); depois de recebida, nada muda.
-- Idempotente; conferência no fim.
-- =====================================================================

create or replace function public.cancelar_requisicao(p_id bigint, p_motivo text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare r public.requisicoes;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  select * into r from public.requisicoes where id = p_id for update;
  if not found then raise exception 'Requisição não encontrada.'; end if;
  if not (r.solicitante_id = auth.uid() or 'admin' = any(public.meus_papeis())) then
    raise exception 'Só quem fez a requisição pode cancelar.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo.'; end if;
  if length(btrim(p_motivo)) > 300 then raise exception 'Motivo muito longo (até 300 letras).'; end if;
  if r.situacao in ('atendida','encerrada','cancelada') then raise exception 'Esta requisição já está %.', r.situacao; end if;
  if exists (select 1 from public.transferencias where requisicao_id = p_id and situacao in ('separada','enviada')) then
    raise exception 'O almoxarifado já separou ou enviou material desta requisição. Espere chegar (ou o almoxarifado desfazer o envio) para cancelar o que falta.';
  end if;
  if exists (select 1 from public.requisicao_itens where requisicao_id = p_id and atendido > 0) then
    -- já chegou uma parte: encerra o que falta
    update public.requisicoes set situacao = 'encerrada', encerrada_em = now(), encerrada_por = auth.uid(), encerrada_motivo = btrim(p_motivo) where id = p_id;
  else
    update public.requisicoes set situacao = 'cancelada', encerrada_em = now(), encerrada_por = auth.uid(), encerrada_motivo = btrim(p_motivo) where id = p_id;
  end if;
end $$;
revoke execute on function public.cancelar_requisicao(bigint, text) from public, anon;
grant execute on function public.cancelar_requisicao(bigint, text) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.44.0', 'Requisição: só quem pediu (ou o administrador) cancela; nunca com separação/envio em andamento')
on conflict (versao) do nothing;

-- CONFERÊNCIA
select 'Cancelar requisição: só quem pediu ou admin' as item,
       case when pg_get_functiondef('public.cancelar_requisicao(bigint,text)'::regprocedure) like '%solicitante_id = auth.uid()%'
             and pg_get_functiondef('public.cancelar_requisicao(bigint,text)'::regprocedure) not like '%_opera_local%' then 'OK' else 'ATENÇÃO' end as situacao
union all
select 'Cancelar requisição: bloqueia com separação/envio em andamento',
       case when pg_get_functiondef('public.cancelar_requisicao(bigint,text)'::regprocedure) like '%situacao in (''separada'',''enviada'')%' then 'OK' else 'ATENÇÃO' end
union all
select 'Cancelar requisição: fechada para quem não tem login',
       case when not has_function_privilege('anon', 'public.cancelar_requisicao(bigint,text)', 'execute')
             and has_function_privilege('authenticated', 'public.cancelar_requisicao(bigint,text)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.44.0') then 'OK (2.44.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- ATUALIZAÇÃO DO BANCO v2.46 (17/12/2026) · DIFERENÇA NÃO RECEBIDA VOLTA PARA "A RECEBER" DA ORIGEM
-- (a v2.45 está reservada para a Decisão 005, em espera; esta não mexe em nada dela)
-- Pedido do dono depois do teste: o PCP recebeu 1 kg de 1,550 kg; a diferença voltava para "Separadas" do almoxarifado.
-- Regra nova (SÓ material de ESTOQUE; pesagem ↔ masseiras continuam como antes):
--   • a diferença vira uma transferência "enviada" do destino para a ORIGEM, marcada como DIFERENÇA, com o motivo
--     escrito por quem recebeu; aparece em "A receber" da origem como "Diferença não recebida";
--   • quem trabalha na origem clica "Receber" (ciência: quem e quando) e TUDO volta para o disponível dela; sem mudar
--     quantidade, sem nova diferença, sem cancelar (se o estoque estiver errado, o acerto é por inventário);
--   • a REQUISIÇÃO continua como estava (atendida): a diferença é só informação; o item da requisição guarda agora o
--     que CHEGOU (requisicao_itens.recebido) para o histórico mostrar pedido × enviado × recebido;
--   • diferenças antigas de estoque que estavam em "Separadas" são convertidas para o fluxo novo.
-- Idempotente; conferência no fim.
-- =====================================================================

alter table public.transferencias add column if not exists diferenca boolean not null default false;
alter table public.requisicao_itens add column if not exists recebido numeric(14,4);

CREATE OR REPLACE FUNCTION public.receber_transferencia(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare t public.transferencias; it record; v_rec numeric; v_q2 numeric; v_dif numeric; v_nova bigint; v_tem_dif boolean := false;
        v_oper bigint := (p->>'operador_id')::bigint; v_j jsonb;
        v_pes bigint := public._local_tipo('pesagem'); v_mac bigint := public._local_tipo('maceiras');
        v_devol boolean; v_mist boolean; l record; v_falta numeric; v_id bigint; v_recebido_tot numeric := 0; v_env_tot numeric := 0;
        v_estoque boolean; v_ant public.transferencias;
begin
  select * into t from public.transferencias where id = (p->>'id')::bigint for update;
  if not found then raise exception 'Transferência não encontrada.'; end if;
  perform public._exigir_local(t.destino_id);
  if v_oper is not null and not public._operador_ok(v_oper, p->>'pin') then raise exception 'Senha do padeiro incorreta.'; end if;
  if v_oper is not null then perform set_config('artas.operador', v_oper::text, true); end if;
  if t.situacao <> 'enviada' then raise exception 'Esta transferência está % (só dá para receber o que foi enviado).', t.situacao; end if;
  -- v2.43: envio agendado só pode ser recebido a partir das 00:00 (Brasília) da data de produção
  if t.liberar_em is not null and t.liberar_em > public._hoje() then
    raise exception 'Este envio é para a produção de % (%): só pode ser recebido a partir das 00:00 desse dia.',
      to_char(t.liberar_em, 'DD/MM'), (array['domingo','segunda','terça','quarta','quinta','sexta','sábado'])[extract(dow from t.liberar_em)::int + 1];
  end if;
  v_devol := (t.origem_id = v_mac and t.destino_id = v_pes);
  v_mist := (t.origem_id = v_pes and t.destino_id = v_mac);
  v_estoque := not (v_mist or v_devol);   -- v2.46: material de estoque (almoxarifado, depósito, PCP...); a produção segue como antes

  -- v2.46: DIFERENÇA NÃO RECEBIDA voltando para a origem: quem recebe só confirma (ciência); volta TUDO para o
  -- disponível do local (se o estoque estiver errado, o acerto é por inventário). Sem quantidade, sem nova diferença.
  if t.diferenca then
    select * into v_ant from public.transferencias where id = t.anterior_id;
    for it in select * from public.transferencia_itens where transferencia_id = t.id loop
      update public.transferencia_itens set recebido = it.quantidade, qtd2_recebido = it.qtd2 where id = it.id;
      perform public._mov_local(it.produto_id, t.destino_id, it.quantidade, 0, it.qtd2, 0,
        jsonb_build_object('transferencia_id', t.id, 'etapa', 'diferenca_recebida',
                           'observacao', format('Diferença não recebida em %s (transferência nº %s) voltou ao estoque', public._nome_local(t.origem_id), t.anterior_id)));
    end loop;
    update public.transferencias set situacao = 'recebida', recebido_por = auth.uid(), recebido_em = now(),
           recebido_obs = coalesce(public._texto(p,'observacao'), 'Ciente da diferença não recebida')
     where id = t.id;
    return null;
  end if;
  for it in select * from public.transferencia_itens where transferencia_id = t.id loop
    select x into v_j from jsonb_array_elements(coalesce(p->'itens','[]'::jsonb)) x where (x->>'item_id')::bigint = it.id;
    v_rec := coalesce((v_j->>'recebido')::numeric, it.quantidade);
    v_q2 := coalesce((v_j->>'qtd2')::numeric, it.qtd2);
    if v_rec < 0 then raise exception 'Quantidade recebida não pode ser negativa.'; end if;
    if v_rec > it.quantidade + 0.0001 then raise exception 'Recebido maior que o enviado: confira (para sobras, use ajuste no destino).'; end if;
    update public.transferencia_itens set recebido = v_rec, qtd2_recebido = v_q2 where id = it.id;
    v_recebido_tot := v_recebido_tot + v_rec; v_env_tot := v_env_tot + it.quantidade;
    -- v2.46: o que CHEGOU fica guardado no item da requisição (histórico: pedido × enviado × recebido)
    if it.requisicao_item_id is not null then
      update public.requisicao_itens set recebido = coalesce(recebido, 0) + v_rec where id = it.requisicao_item_id;
    end if;
    if v_rec > 0 then
      perform public._mov_local(it.produto_id, t.destino_id, v_rec, 0, v_q2, 0,
        jsonb_build_object('transferencia_id', t.id, 'etapa', 'recebimento', 'requisicao_id', t.requisicao_id, 'operador_id', v_oper,
                           'programacao_id', it.programacao_id,
                           'observacao', format('Recebido de %s', public._nome_local(t.origem_id))));
    end if;
    v_dif := round(it.quantidade - v_rec, 4);
    if v_dif > 0 and v_estoque then
      -- v2.46: a diferença NÃO volta para "separado": vai para "A receber" da ORIGEM como "Diferença não recebida".
      -- A requisição continua como estava (atendida): a diferença é só informação no histórico.
      if not v_tem_dif then
        insert into public.transferencias (origem_id, destino_id, situacao, anterior_id, diferenca, observacao,
                                           separado_por, separado_em, enviado_por, enviado_em)
        values (t.destino_id, t.origem_id, 'enviada', t.id, true,
                left(format('Diferença não recebida: %s recebeu menos do que foi enviado na transferência nº %s. Motivo: %s',
                            public._nome_local(t.destino_id), t.id, coalesce(public._texto(p,'observacao'), '(sem motivo)')), 2000),
                auth.uid(), now(), auth.uid(), now())
        returning id into v_nova;
        v_tem_dif := true;
      end if;
      insert into public.transferencia_itens (transferencia_id, produto_id, quantidade, qtd2)
      values (v_nova, it.produto_id, v_dif, case when it.qtd2 is not null then greatest(it.qtd2 - coalesce(v_q2,0), 0) end);
    elsif v_dif > 0 then
      if not v_tem_dif then
        insert into public.transferencias (origem_id, destino_id, situacao, requisicao_id, anterior_id, observacao, separado_por)
        values (t.origem_id, t.destino_id, 'separada', t.requisicao_id, t.id,
                format('Diferença do recebimento da transferência nº %s: voltou para separado na origem (enviar de novo ou cancelar).', t.id), auth.uid())
        returning id into v_nova;
        v_tem_dif := true;
      end if;
      insert into public.transferencia_itens (transferencia_id, produto_id, quantidade, qtd2, requisicao_item_id, programacao_id)
      values (v_nova, it.produto_id, v_dif, case when it.qtd2 is not null then greatest(it.qtd2 - coalesce(v_q2,0), 0) end,
              it.requisicao_item_id, it.programacao_id);
      perform public._mov_local(it.produto_id, t.origem_id, 0, v_dif, 0, case when it.qtd2 is not null then greatest(it.qtd2 - coalesce(v_q2,0), 0) end,
        jsonb_build_object('transferencia_id', v_nova, 'etapa', 'diferenca_volta', 'programacao_id', it.programacao_id,
                           'observacao', format('Diferença do recebimento nº %s voltou para separado', t.id)));
    end if;
  end loop;
  if v_tem_dif and public._texto(p,'observacao') is null then
    raise exception 'Chegou menos do que foi enviado: escreva uma observação (o que aconteceu).';
  end if;
  update public.transferencias set situacao = 'recebida', recebido_por = auth.uid(), recebido_em = now(),
         recebido_obs = public._texto(p,'observacao'), operador_id = coalesce(v_oper, operador_id)
   where id = t.id;

  -- v2.43: os LOTES de mistura acompanham o recebimento (o que não chegou fica em "divergência")
  if v_mist or v_devol then
    v_falta := v_env_tot - v_recebido_tot;
    for l in select * from public.misturas_lotes where transferencia_id = t.id and situacao in ('agendado','enviado','devolvendo')
              order by pesado_em desc, id desc for update loop
      if v_falta > 0.00005 then
        v_id := public._lote_dividir(l.id, least(l.quantidade, v_falta));
        update public.misturas_lotes set situacao = 'divergencia', transferencia_id = v_nova, atualizado_em = now() where id = v_id;
        v_falta := v_falta - least(l.quantidade, v_falta);
      end if;
    end loop;
    update public.misturas_lotes set situacao = case when v_devol then 'pesagem' else 'recebido' end, atualizado_em = now()
     where transferencia_id = t.id and situacao in ('agendado','enviado','devolvendo');
    perform public._diario(case when v_devol then 'recebeu_devolucao' else 'recebeu' end,
      jsonb_build_object('transferencia_id', t.id, 'quantidade', v_recebido_tot, 'origem_id', t.origem_id, 'destino_id', t.destino_id,
        'programacao_id', (select min(programacao_id) from public.transferencia_itens where transferencia_id = t.id),
        'ficha_id', (select min(ficha_id) from public.misturas_lotes where transferencia_id = t.id)));
    if v_tem_dif then
      perform public._diario('divergencia', jsonb_build_object('transferencia_id', t.id, 'quantidade', v_env_tot - v_recebido_tot,
        'de', public._fmt(v_env_tot), 'para', public._fmt(v_recebido_tot), 'motivo', public._texto(p,'observacao'),
        'origem_id', t.origem_id, 'destino_id', t.destino_id,
        'programacao_id', (select min(programacao_id) from public.transferencia_itens where transferencia_id = t.id)));
      perform public._avisar_engenharia('divergencia', format('%s: enviadas %s, recebidas %s bases (%s → %s). %s',
        case when v_devol then 'Devolução da masseira' else 'Envio da pesagem' end, public._fmt(v_env_tot), public._fmt(v_recebido_tot),
        public._nome_local(t.origem_id), public._nome_local(t.destino_id), coalesce(public._texto(p,'observacao'), '')),
        (select min(programacao_id) from public.transferencia_itens where transferencia_id = t.id));
    end if;
  end if;
  return v_nova;
end $function$;

CREATE OR REPLACE FUNCTION public.cancelar_transferencia(p_id bigint, p_motivo text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
-- enviada → volta para separada · separada → volta para o disponível (cancelada)
declare t public.transferencias; it record;
begin
  select * into t from public.transferencias where id = p_id for update;
  if not found then raise exception 'Transferência não encontrada.'; end if;
  perform public._exigir_local(t.origem_id);
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo do cancelamento.'; end if;
  -- v2.46: a diferença não recebida voltando para a origem não se cancela (quem recebe só confirma)
  if t.diferenca then raise exception 'Diferença não recebida não se cancela: o local de origem só confirma o recebimento.'; end if;
  if t.situacao = 'enviada' then
    for it in select * from public.transferencia_itens where transferencia_id = p_id loop
      perform public._mov_local(it.produto_id, t.origem_id, 0, it.quantidade, 0, it.qtd2,
        jsonb_build_object('transferencia_id', p_id, 'etapa', 'cancelamento_envio', 'motivo', btrim(p_motivo), 'programacao_id', it.programacao_id,
                           'observacao', 'Envio cancelado: voltou para separado'));
    end loop;
    update public.transferencias set situacao = 'separada', enviado_por = null, enviado_em = null,
           observacao = left(concat_ws(' | ', observacao, 'Envio cancelado: ' || btrim(p_motivo)), 2000) where id = p_id;
  elsif t.situacao = 'separada' then
    for it in select * from public.transferencia_itens where transferencia_id = p_id loop
      perform public._mov_local(it.produto_id, t.origem_id, it.quantidade, -it.quantidade, it.qtd2, -it.qtd2,
        jsonb_build_object('transferencia_id', p_id, 'etapa', 'cancelamento_separacao', 'motivo', btrim(p_motivo), 'programacao_id', it.programacao_id,
                           'observacao', 'Separação cancelada: voltou para o disponível'));
      if it.requisicao_item_id is not null then
        update public.requisicao_itens set atendido = greatest(atendido - it.quantidade, 0) where id = it.requisicao_item_id;
      end if;
    end loop;
    update public.transferencias set situacao = 'cancelada', cancelado_por = auth.uid(), cancelado_em = now(), cancelado_motivo = btrim(p_motivo)
     where id = p_id;
    if t.requisicao_id is not null then perform public._situacao_requisicao(t.requisicao_id); end if;
  else
    raise exception 'Esta transferência já está % e não pode ser cancelada.', t.situacao;
  end if;
end $function$;


revoke execute on function public.receber_transferencia(jsonb) from public, anon;
grant execute on function public.receber_transferencia(jsonb) to authenticated;
revoke execute on function public.cancelar_transferencia(bigint, text) from public, anon;
grant execute on function public.cancelar_transferencia(bigint, text) to authenticated;

-- o que já chegou nas requisições (histórico)
update public.requisicao_itens ri set recebido = s.tot
  from (select ti.requisicao_item_id, sum(coalesce(ti.recebido, 0)) tot
          from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
         where t.situacao = 'recebida' and ti.requisicao_item_id is not null group by 1) s
 where ri.id = s.requisicao_item_id and ri.recebido is null;

-- diferenças antigas de ESTOQUE paradas em "Separadas" → fluxo novo (sai do separado da origem; vai para "A receber" dela)
do $$
declare t record; it record; v_ant public.transferencias;
begin
  for t in select x.* from public.transferencias x
            where x.situacao = 'separada' and x.anterior_id is not null and not x.diferenca
              and x.observacao like 'Diferença do recebimento da transferência%'
              and not (x.origem_id = public._local_tipo('pesagem') and x.destino_id = public._local_tipo('maceiras'))
              and not (x.origem_id = public._local_tipo('maceiras') and x.destino_id = public._local_tipo('pesagem'))
            for update loop
    select * into v_ant from public.transferencias where id = t.anterior_id;
    for it in select * from public.transferencia_itens where transferencia_id = t.id loop
      perform public._mov_local(it.produto_id, t.origem_id, 0, -it.quantidade, 0, -coalesce(it.qtd2, 0),
        jsonb_build_object('transferencia_id', t.id, 'etapa', 'diferenca_convertida',
                           'observacao', 'Diferença não recebida: saiu de "separado" e foi para "A receber" (v2.46)'));
    end loop;
    update public.transferencia_itens set requisicao_item_id = null where transferencia_id = t.id;
    update public.transferencias
       set origem_id = t.destino_id, destino_id = t.origem_id, situacao = 'enviada', diferenca = true, requisicao_id = null,
           enviado_por = coalesce(v_ant.recebido_por, t.separado_por), enviado_em = coalesce(v_ant.recebido_em, t.separado_em),
           observacao = left(format('Diferença não recebida: %s recebeu menos do que foi enviado na transferência nº %s. Motivo: %s',
                                    public._nome_local(t.destino_id), t.anterior_id, coalesce(v_ant.recebido_obs, '(sem motivo)')), 2000)
     where id = t.id;
    if t.requisicao_id is not null then perform public._situacao_requisicao(t.requisicao_id); end if;
  end loop;
end $$;

insert into public.versao_banco (versao, descricao)
values ('2.46.0', 'Diferença não recebida volta para "A receber" da origem (ciência + volta ao estoque); requisição continua atendida')
on conflict (versao) do nothing;

-- CONFERÊNCIA
select 'Diferença de estoque vai para "A receber" da origem' as item,
       case when pg_get_functiondef('public.receber_transferencia(jsonb)'::regprocedure) like '%v_dif > 0 and v_estoque%'
             and pg_get_functiondef('public.receber_transferencia(jsonb)'::regprocedure) like '%if t.diferenca then%' then 'OK' else 'ATENÇÃO' end as situacao
union all
select 'Diferença não recebida não se cancela',
       case when pg_get_functiondef('public.cancelar_transferencia(bigint,text)'::regprocedure) like '%if t.diferenca then raise%' then 'OK' else 'ATENÇÃO' end
union all
select 'Produção (pesagem ↔ masseiras) com o fluxo de antes',
       case when pg_get_functiondef('public.receber_transferencia(jsonb)'::regprocedure) like '%voltou para separado na origem%' then 'OK' else 'ATENÇÃO' end
union all
select 'Nenhuma diferença de estoque parada em "Separadas"',
       case when not exists (select 1 from public.transferencias x where x.situacao = 'separada' and x.anterior_id is not null and not x.diferenca
              and x.observacao like 'Diferença do recebimento da transferência%'
              and not (x.origem_id = public._local_tipo('pesagem') and x.destino_id = public._local_tipo('maceiras'))
              and not (x.origem_id = public._local_tipo('maceiras') and x.destino_id = public._local_tipo('pesagem'))) then 'OK' else 'ATENÇÃO' end
union all
select 'Funções fechadas para quem não tem login',
       case when not has_function_privilege('anon', 'public.receber_transferencia(jsonb)', 'execute')
             and not has_function_privilege('anon', 'public.cancelar_transferencia(bigint,text)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.46.0') then 'OK (2.46.0)' else 'ATENÇÃO' end;


-- =====================================================================
-- Artas · atualização do banco v2.47 (17/12/2026) · embalagens reais
-- 1) Nomes: sigla "EP" (embalagem de produto) sempre maiúscula e as marcas das embalagens com a 1ª letra maiúscula
--    (Prado, Gold Boys, Delamare, Chechel, Zelena, Schmidt, Guarany, Fornoya, Craft Bun, Suave Sabor, Amarelinha).
-- 2) Custo: produto com custo R$ 0 pega o preço da 1ª compra (não faz média com o zero).
-- 3) Parâmetro usar_minimo = calculado: usa o mínimo informado até ter 30 dias de consumo; depois, o calculado.
-- Idempotente. Conferência no fim.
-- =====================================================================
create or replace function public.nome_padrao(t text)
 returns text language plpgsql immutable set search_path to 'pg_catalog', 'pg_temp'
as $function$
declare
  s text; sg text;
begin
  if t is null then return null; end if;
  s := btrim(regexp_replace(t, '\s+', ' ', 'g'));
  if s = '' then return ''; end if;
  s := upper(left(s, 1)) || lower(substr(s, 2));
  foreach sg in array array['PCP', 'PSS', 'PVC', 'UHT', 'BOPP', 'PEAD', 'PEBD', 'CNPJ', 'CPF', 'LTDA', 'EPI', 'EP'] loop
    s := regexp_replace(s, '\m' || sg || '\M', sg, 'gi');
  end loop;
  -- v2.47: "EP" é prefixo (embalagem de produto): o nome do produto depois dele também começa com maiúscula
  if s ~ '^EP ' then s := 'EP ' || upper(substr(s, 4, 1)) || substr(s, 5); end if;
  -- v2.40 (dono, 02/12/2026): NOMES PRÓPRIOS (marcas) ficam com a 1ª letra maiúscula: "Farinha Nordeste".
  -- v2.47: marcas das embalagens. Marca nova: acrescentar aqui (atualização do banco), a pedido do dono.
  foreach sg in array array['Nordeste', 'Coamo', 'Anniela', 'Realta', 'Maria', 'Inês',
                            'Prado', 'Gold Boys', 'Delamare', 'Chechel', 'Zelena', 'Schmidt', 'Guarany', 'Fornoya',
                            'Craft Bun', 'Suave Sabor', 'Amarelinha'] loop
    s := regexp_replace(s, '\m' || replace(sg, ' ', '\s+') || '\M', sg, 'gi');
  end loop;
  return s;
end $function$;

CREATE OR REPLACE FUNCTION public._movimentar(p_produto bigint, p_tipo text, p_qtd numeric, p_custo numeric, p_extra jsonb DEFAULT '{}'::jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v public.produtos;
  v_custo_mov numeric;
  v_novo_medio numeric;
  v_base numeric;
  v_id bigint;
  v_local bigint;
  v_q2 numeric := (p_extra->>'qtd2')::numeric;
  e public.estoque_local;
begin
  if p_qtd is null or p_qtd = 0 then
    raise exception 'Quantidade zerada não gera movimento.';
  end if;
  select * into v from public.produtos where id = p_produto for update;
  if not found then raise exception 'Produto % não encontrado.', p_produto; end if;
  if not v.controla_estoque then return null; end if;   -- produto sem controle de estoque: não movimenta
  v_local := coalesce((p_extra->>'local_id')::bigint, v.local_padrao_id, public._local_tipo('almoxarifado'));

  insert into public.estoque_local (produto_id, local_id) values (p_produto, v_local) on conflict do nothing;
  select * into e from public.estoque_local where produto_id = p_produto and local_id = v_local for update;

  if coalesce(public._param('permitir_saldo_negativo'), 'sim') = 'nao' and p_qtd < 0
     and (v.saldo + p_qtd < 0 or e.disponivel + p_qtd < 0) then
    raise exception 'Saldo insuficiente de % (%) em %: disponível % %, saída de % %.',
      v.codigo, v.descricao, public._nome_local(v_local), round(e.disponivel, 3), v.unidade_estoque, round(-p_qtd, 3), v.unidade_estoque;
  end if;

  v_novo_medio := v.custo_medio;
  if p_custo is not null and p_custo >= 0 then
    v_custo_mov := p_custo;
    v_base := greatest(v.saldo, 0);
    if v_base + p_qtd > 0 then
      v_novo_medio := (v_base * v.custo_medio + p_qtd * p_custo) / (v_base + p_qtd);
    end if;
    -- v2.47 (dono, 17/12/2026): produto SEM CUSTO (R$ 0, ex.: embalagem implantada sem preço) pega o preço da 1ª compra
    -- como custo, sem fazer média com o zero
    if v_novo_medio < 0 or (v.saldo <= 0 and p_qtd > 0) or (coalesce(v.custo_medio, 0) = 0 and p_qtd > 0 and p_custo > 0) then
      v_novo_medio := case when p_qtd > 0 then p_custo else v.custo_medio end;
    end if;
  else
    v_custo_mov := v.custo_medio;
  end if;

  update public.produtos
     set saldo = saldo + p_qtd, custo_medio = round(v_novo_medio, 6)
   where id = p_produto;

  -- 2ª medida (bobinas): entra/sai junto; se zerou o kg, zera as bobinas também
  if v_q2 is null and v.unidade2 is not null and p_qtd < 0 and e.qtd2_disponivel > 0 and e.disponivel > 0 then
    v_q2 := -round(e.qtd2_disponivel * least(-p_qtd / e.disponivel, 1), 4);
  end if;
  update public.estoque_local
     set disponivel = disponivel + p_qtd,
         qtd2_disponivel = case when disponivel + p_qtd <= 0.0001 and p_qtd < 0 then 0
                                else greatest(qtd2_disponivel + coalesce(v_q2, 0), 0) end
   where produto_id = p_produto and local_id = v_local;

  insert into public.movimentos (produto_id, tipo, quantidade, qtd_informada, unidade_informada,
      custo_unitario, valor, saldo_apos, motivo, observacao, destino, usuario_id,
      recebimento_id, pedido_item_id, producao_id, inventario_id, corrige_id,
      local_id, qtd_local, disp_delta, sep_delta, saldo_local_apos, qtd2,
      transferencia_id, batelada_id, requisicao_id, programacao_id, operador_id, etapa)
  values (p_produto, p_tipo, p_qtd,
      (p_extra->>'qtd_informada')::numeric, p_extra->>'unidade_informada',
      round(v_custo_mov, 6), round(p_qtd * v_custo_mov, 2), v.saldo + p_qtd,
      public._texto(p_extra, 'motivo'), public._texto(p_extra, 'observacao'),
      public._texto(p_extra, 'destino'), auth.uid(),
      (p_extra->>'recebimento_id')::bigint, (p_extra->>'pedido_item_id')::bigint,
      (p_extra->>'producao_id')::bigint, (p_extra->>'inventario_id')::bigint,
      (p_extra->>'corrige_id')::bigint,
      v_local, p_qtd, p_qtd, 0, e.disponivel + e.separado + p_qtd, v_q2,
      (p_extra->>'transferencia_id')::bigint, (p_extra->>'batelada_id')::bigint,
      (p_extra->>'requisicao_id')::bigint, (p_extra->>'programacao_id')::bigint,
      (p_extra->>'operador_id')::bigint, public._texto(p_extra, 'etapa'))
  returning id into v_id;
  return v_id;
end $function$;

revoke execute on function public._movimentar(bigint, text, numeric, numeric, jsonb) from public, anon, authenticated;

update public.parametros set valor = 'calculado' where chave = 'usar_minimo' and valor is distinct from 'calculado';

insert into public.versao_banco (versao, descricao)
select '2.47.0', 'Embalagens reais: sigla EP e marcas nos nomes; custo pela 1ª compra quando o custo é zero; mínimo calculado após 30 dias'
 where not exists (select 1 from public.versao_banco where versao = '2.47.0');


-- =====================================================================
-- Artas · atualização do banco v2.48 (17/12/2026) · recebimento: "Informar compras" (sem nota) e "Avisei o comprador"
-- 1) Mercadoria SEM NOTA FISCAL: o recebimento fica para o comprador dar ciência, com o aviso
--    "O almoxarifado não soube informar o número da nota. Cheque com o fornecedor." (mesmo com pedido e cadastros certos).
-- 2) Recebimento sem pedido ou com divergência: exige a confirmação "Avisei o comprador e ele autorizou receber".
-- 3) Correção: recebimento SEM PEDIDO e SEM NOTA era recusado pela regra da v2.11 (nota obrigatória sem pedido),
--    embora a tela oferecesse a opção; agora entra quando o motivo foi escrito (como no recebimento com pedido).
-- Só troca a função registrar_recebimento (mesmos privilégios). Idempotente. Conferência no fim.
-- =====================================================================
create or replace function public.registrar_recebimento(p jsonb)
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
    -- v2.48 (dono, 17/12): sem pedido ou com divergência, quem recebe CONFIRMA que avisou o comprador (nada automático)
    if not coalesce((p->>'comprador_avisado')::boolean, false) then
      raise exception 'Você avisou o comprador? Se sim, clique na opção "Avisei o comprador e ele autorizou receber".';
    end if;
    if public._texto(p,'observacao') is null then
      raise exception 'Recebimento com divergência: escreva a ressalva (o que aconteceu e com quem foi combinado).';
    end if;
    update public.recebimentos set divergencia = true, divergencia_detalhe = array_to_string(v_det, E'\n') where id = v_rec;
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
end $function$
;

-- 3) sem pedido: fornecedor obrigatório; nota obrigatória, a não ser que tenha vindo sem nota COM o motivo
create or replace function public._recebimento_sem_pedido_ok()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.pedido_id is null then
    if new.fornecedor_id is null then raise exception 'Escolha o fornecedor (se não estiver cadastrado, toque em "+ Pré-cadastro").'; end if;
    if nullif(btrim(coalesce(new.nota_fiscal, '')), '') is null and coalesce(length(btrim(new.motivo_sem_nota)), 0) < 5 then
      raise exception 'Informe o número da nota fiscal ou, se veio sem nota, toque em "Informar compras" e escreva o motivo.';
    end if;
  end if;
  if new.nota_fiscal is not null and length(new.nota_fiscal) > 60 then raise exception 'Número da nota fiscal muito longo.'; end if;
  return new;
end $$;
revoke execute on function public._recebimento_sem_pedido_ok() from public, anon, authenticated;

revoke execute on function public.registrar_recebimento(jsonb) from public, anon;
grant execute on function public.registrar_recebimento(jsonb) to authenticated;

insert into public.versao_banco (versao, descricao)
select '2.48.0', 'Recebimento: sem nota fiscal avisa o comprador (Informar compras); sem pedido ou com divergência exige "Avisei o comprador"; sem pedido e sem nota aceito com motivo'
 where not exists (select 1 from public.versao_banco where versao = '2.48.0');

-- CONFERÊNCIA (todas as linhas devem dizer OK)
select 'Sem nota avisa o comprador' as verificacao,
       case when pg_get_functiondef('public.registrar_recebimento(jsonb)'::regprocedure) like '%Cheque com o fornecedor%' then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Exige "Avisei o comprador"', case when pg_get_functiondef('public.registrar_recebimento(jsonb)'::regprocedure) like '%Você avisou o comprador?%' then 'OK' else 'ATENÇÃO' end
union all
select 'Continua security definer', case when (select prosecdef from pg_proc where oid = 'public.registrar_recebimento(jsonb)'::regprocedure) then 'OK' else 'ATENÇÃO' end
union all
select 'Fechada para quem não entrou', case when not has_function_privilege('anon', 'public.registrar_recebimento(jsonb)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Sem pedido e sem nota aceito com motivo', case when pg_get_functiondef('public._recebimento_sem_pedido_ok()'::regprocedure) like '%motivo_sem_nota%' then 'OK' else 'ATENÇÃO' end
union all
select 'Versão 2.48.0 registrada', case when exists (select 1 from public.versao_banco where versao = '2.48.0') then 'OK' else 'ATENÇÃO' end;

-- =====================================================================
-- SÓ NO MODO DEMONSTRAÇÃO (v2.49): linhas e masseiras iguais às da fábrica
-- (uma linha por masseira: Pão de forma 1 e 2, Hambúrguer 1 e 2, Hot e bisnaguinha 1 e 2).
-- Não vai para o banco real.
-- =====================================================================
update public.linhas_producao set nome = 'Hot e bisnaguinha' where id = 2;
update public.linhas_producao set ativo = false where id in (4, 5);
update public.fichas_tecnicas set linha_id = 2 where linha_id in (4, 5);
update public.maceiras set nome = 'Pão de forma 1',       linhas = array[1]::bigint[], ordem = 1 where id = 1;
update public.maceiras set nome = 'Pão de forma 2',       linhas = array[1]::bigint[], ordem = 2 where id = 2;
update public.maceiras set nome = 'Hambúrguer 1',         linhas = array[3]::bigint[], ordem = 3 where id = 4;
update public.maceiras set nome = 'Hambúrguer 2',         linhas = array[3]::bigint[], ordem = 4 where id = 5;
update public.maceiras set nome = 'Hot e bisnaguinha 1',  linhas = array[2]::bigint[], ordem = 5 where id = 3;
update public.maceiras set nome = 'Hot e bisnaguinha 2',  linhas = array[2]::bigint[], ordem = 6 where id = 6;
update public.programacoes g set maceira_id = null where g.maceira_id is not null
   and not exists (select 1 from public.maceiras m join public.fichas_tecnicas f on f.id = g.ficha_id where m.id = g.maceira_id and f.linha_id = any(m.linhas));

-- =====================================================================
-- Artas · atualização do banco v2.49 (decisão 005 do chat, 16/12/2026)
-- FILA COMPARTILHADA POR LINHA, PARADAS DE MASSEIRA, MASSA DE OUTRA LINHA e AJUSTES DA PESAGEM.
--
-- Rodar inteiro no SQL Editor do Supabase (pode rodar de novo: é idempotente). No fim, a CONFERÊNCIA deve dizer OK.
-- Nada de cadastro ou movimentação é apagado.
--
-- O que muda:
--  1. Programa-se para a LINHA (programacoes.linha_id): as masseiras da mesma linha puxam a MESMA fila. As programações
--     que já existem recebem a linha da masseira onde estavam (ou, sem masseira, a linha da receita). "Dividir" sai.
--     Cada masseira atende UMA linha só (se houver masseira com 2 linhas, esta atualização PARA sem mudar nada).
--  2. Avisos de mudança da programação e recados vão para a LINHA (as duas masseiras veem).
--  3. paradas_masseira: parada por manutenção ou por falta de carrinho/forma (só inclusão + fechamento; nunca se
--     apaga). Masseira parada não inicia batelada. Campos reservados para o futuro Módulo de Manutenção.
--  4. masseira_emprestimos: "Fazer massa de outra linha" (só inclusão + fechamento). A batelada guarda o empréstimo.
--  5. Pesagem resolve a DIFERENÇA no recebimento (achou os baldes: envia de novo; não achou: aponta perda).
--  6. Mudar o dia das bases (remarcar/antecipar) é só da engenharia.
--  7. Regra C: a baixa dos pós de uma pesagem nunca se corrige (nem pelo administrador): pó misturado não volta.
--  8. NOVAS CORES DAS MASSEIRAS (decisão do chat, 21/12/2026): campo "Tempo máximo de inatividade (min)" no cadastro
--     da masseira (maceiras.inatividade_max_min, padrão 10, de 1 a 240, validado aqui no banco); o fluxo da produção
--     passa a dizer QUANDO cada base chegou na masseira (fluxo_producao.recebimentos), para a contagem da inatividade
--     começar certo; o "Início do turno das masseiras" passa a ser MEIA-NOITE (00:00), decisão do dono em 22/12/2026
--     ("não vamos ficar esse período ocioso"): gravado só na 1ª aplicação desta versão (reaplicar não mexe no valor).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. TRAVA: cada masseira atende UMA linha só (decisão do dono). Se não, PARA aqui sem mudar nada.
-- ---------------------------------------------------------------------
do $$
declare v text;
begin
  select string_agg(format('%s (%s linhas)', nome, cardinality(linhas)), ', ' order by id) into v
    from public.maceiras where cardinality(linhas) > 1;
  if v is not null then
    raise exception 'PAROU (nada foi alterado): estas masseiras têm mais de uma linha no cadastro: %. Cada masseira atende UMA linha só (decisão 005): mostre ao dono, corrija o cadastro e rode de novo.', v;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. CAMPOS E TABELAS NOVAS
-- ---------------------------------------------------------------------
alter table public.programacoes add column if not exists linha_id bigint references public.linhas_producao(id);
create index if not exists programacoes_data_linha on public.programacoes (data, linha_id);
alter table public.avisos_producao add column if not exists linha_id bigint references public.linhas_producao(id);
alter table public.maceiras drop constraint if exists maceiras_uma_linha;
alter table public.maceiras add constraint maceiras_uma_linha check (cardinality(linhas) <= 1);

-- as programações que já existem: a linha da masseira onde estavam; sem masseira, a linha da receita
-- (a linha nova não gera aviso: o gatilho antigo só olha masseira, ordem e quantidade)
update public.programacoes g
   set linha_id = coalesce((select m.linhas[1] from public.maceiras m where m.id = g.maceira_id),
                           (select f.linha_id from public.fichas_tecnicas f where f.id = g.ficha_id))
 where g.linha_id is null;
-- avisos de masseira ainda não vistos: passam a valer para a linha da masseira
update public.avisos_producao a set linha_id = (select m.linhas[1] from public.maceiras m where m.id = a.maceira_id)
 where a.linha_id is null and a.maceira_id is not null and a.ciente_em is null;

alter table public.avisos_producao drop constraint if exists avisos_producao_tipo_check;
alter table public.avisos_producao add constraint avisos_producao_tipo_check
  check (tipo in ('ordem','masseira','nova','retirada','quantidade','recado','urgente','descarte','perda_massa','divergencia','remarcacao',
                  'parada','emprestimo'));

alter table public.producao_diario drop constraint if exists producao_diario_evento_check;
alter table public.producao_diario add constraint producao_diario_evento_check
  check (evento in ('programou','alterou_qtd','alterou_data','cancelou','pesou','usou_estoque',
                    'enviou','agendou','cancelou_envio','recebeu','iniciou_batelada','produziu','devolveu','recebeu_devolucao',
                    'divergencia','descartou','remarcou','antecipou','finalizou','perdeu_massa','cancelou_batelada',
                    'parou','voltou','emprestou','fim_emprestimo','resolveu_diferenca'));

-- PARADAS DE MASSEIRA (manutenção | falta de carrinho ou forma). Só inclusão + fechamento; nunca se apaga.
create table if not exists public.paradas_masseira (
  id                    bigint generated always as identity primary key,
  maceira_id            bigint not null references public.maceiras(id),
  tipo                  text not null check (tipo in ('manutencao','falta_carrinho_forma')),   -- lista que pode crescer
  sabe_motivo           boolean,
  motivo_texto          text check (motivo_texto is null or length(motivo_texto) <= 300),
  inicio                timestamptz not null default now(),
  fim                   timestamptz,
  duracao_min           numeric generated always as (case when fim is null then null
                          else round((extract(epoch from (fim - inicio)) / 60.0)::numeric, 1) end) stored,
  grupo                 uuid,                                    -- a mesma parada em várias masseiras (sem carrinho)
  aberta_operador_id    bigint references public.operadores(id),
  aberta_por            uuid default auth.uid(),
  fechada_operador_id   bigint references public.operadores(id),
  fechada_por           uuid,
  -- reservado para o futuro Módulo de Manutenção (ficam vazios por enquanto)
  chamado_id            bigint,
  status_manutencao     text check (status_manutencao is null or length(status_manutencao) <= 40),
  liberado_por          uuid,
  observacao_manutencao text check (observacao_manutencao is null or length(observacao_manutencao) <= 1000),
  criado_em             timestamptz not null default now(),
  check (fim is null or fim >= inicio)
);
create unique index if not exists paradas_masseira_aberta on public.paradas_masseira (maceira_id) where fim is null;
create index if not exists paradas_masseira_inicio on public.paradas_masseira (inicio);

-- MASSA DE OUTRA LINHA ("Fazer massa de outra linha"). Só inclusão + fechamento; nunca se apaga.
create table if not exists public.masseira_emprestimos (
  id                    bigint generated always as identity primary key,
  maceira_id            bigint not null references public.maceiras(id),        -- quem vai bater
  ficha_id              bigint not null references public.fichas_tecnicas(id), -- a massa (de outra linha)
  linha_id              bigint references public.linhas_producao(id),          -- a linha DONA da massa
  motivo_codigo         text not null check (motivo_codigo in ('quebrou','aumentar','outro')),
  motivo_texto          text check (motivo_texto is null or length(motivo_texto) <= 300),
  inicio                timestamptz not null default now(),
  fim                   timestamptz,
  fim_automatico        boolean not null default false,                        -- acabou a base na fila
  aberto_operador_id    bigint references public.operadores(id),
  aberto_por            uuid default auth.uid(),
  fechado_operador_id   bigint references public.operadores(id),
  fechado_por           uuid,
  criado_em             timestamptz not null default now(),
  check (fim is null or fim >= inicio)
);
create unique index if not exists masseira_emprestimos_aberto on public.masseira_emprestimos (maceira_id) where fim is null;
create index if not exists masseira_emprestimos_inicio on public.masseira_emprestimos (inicio);

alter table public.bateladas add column if not exists emprestimo_id bigint references public.masseira_emprestimos(id);

-- segurança: leitura para a operação; gravação só pelas funções
do $$
declare t text;
begin
  foreach t in array array['paradas_masseira','masseira_emprestimos'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('drop policy if exists leitura on public.%I', t);
    execute format('create policy leitura on public.%I for select to authenticated using (public.acesso_amplo())', t);
  end loop;
end $$;

-- só inclusão + fechamento (uma vez): ninguém altera o que foi registrado nem apaga
create or replace function public._registro_so_fechamento()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if tg_op = 'DELETE' then raise exception 'Este registro não pode ser apagado (só inclusão e fechamento).'; end if;
  if old.fim is not null then raise exception 'Este registro já foi encerrado e não pode mais ser alterado.'; end if;
  if new.fim is null then raise exception 'Só dá para encerrar este registro.'; end if;
  if tg_table_name = 'paradas_masseira' then
    if (to_jsonb(new) - array['fim','duracao_min','fechada_operador_id','fechada_por'])
       is distinct from (to_jsonb(old) - array['fim','duracao_min','fechada_operador_id','fechada_por']) then
      raise exception 'Só dá para encerrar a parada (o que foi registrado não muda).';
    end if;
  else
    if (to_jsonb(new) - array['fim','fim_automatico','fechado_operador_id','fechado_por'])
       is distinct from (to_jsonb(old) - array['fim','fim_automatico','fechado_operador_id','fechado_por']) then
      raise exception 'Só dá para encerrar (o que foi registrado não muda).';
    end if;
  end if;
  return new;
end $$;
revoke execute on function public._registro_so_fechamento() from public, anon, authenticated;
create or replace function public._registro_sem_truncate()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  raise exception 'Este registro não pode ser apagado (só inclusão e fechamento).';
end $$;
revoke execute on function public._registro_sem_truncate() from public, anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['paradas_masseira','masseira_emprestimos'] loop
    execute format('drop trigger if exists so_fechamento on public.%I', t);
    execute format('create trigger so_fechamento before update or delete on public.%I for each row execute function public._registro_so_fechamento()', t);
    execute format('drop trigger if exists sem_truncate on public.%I', t);
    execute format('create trigger sem_truncate before truncate on public.%I for each statement execute function public._registro_sem_truncate()', t);
    execute format('drop trigger if exists aud on public.%I', t);
    execute format('create trigger aud after insert or update or delete on public.%I for each row execute function public.auditar()', t);
  end loop;
end $$;

-- tempo real (as duas masseiras e o PCP veem na hora)
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['paradas_masseira','masseira_emprestimos'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 2. MASSEIRA COM UMA LINHA SÓ (cadastro) + TEMPO MÁXIMO DE INATIVIDADE (novas cores, 21/12)
-- ---------------------------------------------------------------------
alter table public.maceiras add column if not exists inatividade_max_min integer not null default 10;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'maceiras_inatividade_faixa') then
    alter table public.maceiras add constraint maceiras_inatividade_faixa check (inatividade_max_min between 1 and 240);
  end if;
end $$;
comment on column public.maceiras.inatividade_max_min is 'Novas cores (21/12/2026): livre com base na fila por mais que estes minutos = vermelho "Inativa há muito tempo · Inicie". De 1 a 240; padrão 10.';
insert into public.parametros (chave, valor, descricao)
values ('producao_inicio_turno', '00:00', 'Produção: hora em que o turno das masseiras começa. A inatividade da masseira (vermelho "Inativa há muito tempo") nunca é contada antes desta hora.')
on conflict (chave) do update set valor = excluded.valor, descricao = excluded.descricao
 where not exists (select 1 from public.versao_banco where versao = '2.49.0');
create or replace function public.salvar_maceira(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint := (p->>'id')::bigint;
        v_lin bigint[] := coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(p->'linhas') x), '{}');
        v_op bigint[] := coalesce((select array_agg(x::bigint) from jsonb_array_elements_text(p->'operadores') x), '{}');
        v_local bigint := coalesce((p->>'local_id')::bigint, public._local_tipo('maceiras'));
        v_ina integer;
begin
  perform public._exigir('producao_config');
  -- novas cores (21/12): tempo máximo de inatividade, número inteiro de 1 a 240 minutos (vazio = mantém / padrão 10)
  if nullif(btrim(coalesce(p->>'inatividade_max_min','')), '') is not null then
    if (p->>'inatividade_max_min') !~ '^\s*[0-9]{1,3}\s*$' then raise exception 'Tempo máximo de inatividade: use um número inteiro de minutos (1 a 240).'; end if;
    v_ina := btrim(p->>'inatividade_max_min')::integer;
    if v_ina not between 1 and 240 then raise exception 'Tempo máximo de inatividade: de 1 a 240 minutos.'; end if;
  end if;
  if public._texto(p,'nome') is null then raise exception 'Informe o nome da masseira.'; end if;
  if v_local is null then raise exception 'Cadastre antes o local Produção Masseiras.'; end if;
  -- v2.49 (decisão 005): cada masseira atende UMA linha só
  if cardinality(v_lin) > 1 then raise exception 'Cada masseira atende uma linha só: escolha uma.'; end if;
  if cardinality(v_lin) = 1 and not exists (select 1 from public.linhas_producao where id = v_lin[1]) then raise exception 'Linha inválida.'; end if;
  if v_id is null then
    insert into public.maceiras (local_id, nome, capacidade_kg, linhas, operadores, tempo_min, ordem, ativa, inatividade_max_min)
    values (v_local, btrim(p->>'nome'), (p->>'capacidade_kg')::numeric, v_lin, v_op, (p->>'tempo_min')::int,
            coalesce((p->>'ordem')::int, (select coalesce(max(ordem),0)+1 from public.maceiras)), coalesce((p->>'ativa')::boolean, true), coalesce(v_ina, 10))
    returning id into v_id;
  else
    update public.maceiras set local_id = v_local, nome = btrim(p->>'nome'), capacidade_kg = (p->>'capacidade_kg')::numeric,
           linhas = v_lin, operadores = v_op, tempo_min = (p->>'tempo_min')::int,
           ordem = coalesce((p->>'ordem')::int, ordem), ativa = coalesce((p->>'ativa')::boolean, true),
           inatividade_max_min = coalesce(v_ina, inatividade_max_min)
     where id = v_id;
    if not found then raise exception 'Masseira não encontrada.'; end if;
  end if;
  return v_id;
end $$;
revoke execute on function public.salvar_maceira(jsonb) from public, anon;
grant execute on function public.salvar_maceira(jsonb) to authenticated;


-- ---------------------------------------------------------------------
-- 3. PROGRAMAR PARA A LINHA
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.salvar_programacao(p jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_id bigint := (p->>'id')::bigint; v_old public.programacoes; v_feito numeric := 0;
        v_qtd numeric := (p->>'quantidade')::numeric; v_data date := (p->>'data')::date;
        v_ficha bigint := (p->>'ficha_id')::bigint; v_itens jsonb := null; itj jsonb;
        v_lin bigint := (p->>'linha_id')::bigint; v_op bigint := (p->>'operador_id')::bigint; v_pri int := (p->>'prioridade')::int;
begin
  perform public._exigir('programacao');
  if v_data is null then raise exception 'Informe o dia da produção.'; end if;
  if coalesce(v_qtd, 0) <= 0 then raise exception 'Informe quantas receitas programar.'; end if;
  if not exists (select 1 from public.fichas_tecnicas where id = v_ficha and ativo) then
    raise exception 'Receita não encontrada ou inativa.';
  end if;
  -- v2.49 (decisão 005): programa-se para a LINHA (as masseiras da linha puxam a mesma fila); padrão = linha da receita
  if v_lin is null and v_id is null then
    select linha_id into v_lin from public.fichas_tecnicas where id = v_ficha;
  end if;
  if v_lin is not null and not exists (select 1 from public.linhas_producao where id = v_lin) then raise exception 'Linha inválida.'; end if;
  if jsonb_array_length(coalesce(p->'itens','[]'::jsonb)) > 0 then
    v_itens := '[]'::jsonb;
    for itj in select * from jsonb_array_elements(p->'itens') loop
      if coalesce((itj->>'quantidade')::numeric, 0) <= 0 then continue; end if;
      if not exists (select 1 from public.produtos where id = (itj->>'produto_id')::bigint and categoria = 'materia_prima') then
        raise exception 'A receita só aceita matéria-prima.';
      end if;
      perform public._fator((itj->>'produto_id')::bigint, itj->>'unidade');
      v_itens := v_itens || jsonb_build_array(jsonb_build_object('produto_id', (itj->>'produto_id')::bigint,
        'quantidade', (itj->>'quantidade')::numeric, 'unidade', itj->>'unidade'));
    end loop;
    if jsonb_array_length(v_itens) = 0 then raise exception 'A receita alterada precisa de pelo menos 1 ingrediente.'; end if;
  end if;

  if v_id is null then
    if v_pri is null then
      select coalesce(max(prioridade), 0) + 1 into v_pri from public.programacoes
       where data = v_data and situacao = 'ativa' and linha_id is not distinct from v_lin;
    end if;
    insert into public.programacoes (data, ficha_id, quantidade, itens_alterados, observacao, criado_por, atualizado_em, atualizado_por,
                                     linha_id, operador_id, prioridade)
    values (v_data, v_ficha, v_qtd, v_itens, public._texto(p,'observacao'), auth.uid(), now(), auth.uid(), v_lin, v_op, v_pri)
    returning id into v_id;
    return v_id;
  end if;

  select * into v_old from public.programacoes where id = v_id for update;
  if not found then raise exception 'Programação não encontrada.'; end if;
  if v_old.situacao <> 'ativa' then raise exception 'Esta programação foi cancelada.'; end if;
  if v_old.finalizada_em is not null then raise exception 'Esta programação já foi finalizada.'; end if;
  v_feito := public._pesado_prog(v_id);   -- v2.43: baldes pesados ou usados do estoque (pelos lotes)
  if v_feito > 0 and (v_data <> v_old.data or v_ficha <> v_old.ficha_id) then
    raise exception 'Já houve pesagem nesta programação: o dia e a receita não podem mudar. Programe o restante em outro dia.';
  end if;
  if v_qtd < v_feito then
    raise exception 'Já foram pesadas % receitas desta programação; a quantidade não pode ficar menor.', public._fmt(v_feito);
  end if;
  update public.programacoes set data = v_data, ficha_id = v_ficha, quantidade = v_qtd, itens_alterados = v_itens,
    observacao = public._texto(p,'observacao'), linha_id = case when p ? 'linha_id' then v_lin else linha_id end,
    operador_id = case when p ? 'operador_id' then v_op else operador_id end, prioridade = coalesce(v_pri, prioridade),
    atualizado_em = now(), atualizado_por = auth.uid()
  where id = v_id;
  return v_id;
end $function$;

drop function if exists public.fluxo_producao(date, date);
CREATE OR REPLACE FUNCTION public.fluxo_producao(p_de date, p_ate date)
 RETURNS TABLE(programacao_id bigint, data date, ficha_id bigint, maceira_id bigint, operador_id bigint, prioridade integer, programado numeric, pesado numeric, enviado numeric, recebido numeric, devolvido numeric, perdido numeric, iniciado numeric, finalizado numeric, produzido numeric, finalizada boolean, a_pesar numeric, na_pesagem numeric, a_caminho numeric, pronto numeric, em_producao numeric, primeiro_recebimento timestamp with time zone, ultimo_inicio timestamp with time zone, agendado numeric, do_estoque numeric, perdidas numeric, linha_id bigint, recebimentos jsonb)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_mac bigint := public._local_tipo('maceiras'); v_pes bigint := public._local_tipo('pesagem'); v_hoje date := public._hoje();
begin
  if not (public.acesso_amplo() or public.pode('previsao_producao')) then raise exception 'Sem permissão.' using errcode = '42501'; end if;
  return query
  with pg as (select * from public.programacoes g where g.situacao = 'ativa' and g.data between p_de and p_ate),
  lt as (select l.programacao_id,
                sum(l.quantidade) filter (where l.situacao in ('pesagem','agendado','enviado','recebido','divergencia')) q,
                sum(l.quantidade) filter (where l.situacao = 'pesagem') napes,
                sum(l.quantidade) filter (where l.situacao = 'agendado') agd,
                sum(l.quantidade) filter (where l.situacao in ('pesagem','agendado','enviado','recebido','divergencia') and l.do_estoque) est
           from public.misturas_lotes l where l.programacao_id in (select id from pg) group by 1),
  ti as (select ti.programacao_id,
                sum(ti.quantidade) filter (where t.origem_id = v_pes and t.destino_id = v_mac and t.situacao in ('enviada','recebida')
                                             and (t.liberar_em is null or t.liberar_em <= v_hoje)) env,
                sum(coalesce(ti.recebido,0)) filter (where t.origem_id = v_pes and t.destino_id = v_mac and t.situacao = 'recebida') rec,
                sum(ti.quantidade) filter (where t.origem_id = v_mac and t.situacao in ('separada','enviada','recebida')) dev,
                min(t.recebido_em) filter (where t.destino_id = v_mac and t.situacao = 'recebida') prim
           from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
          where ti.programacao_id in (select id from pg) group by 1),
  -- novas cores (21/12): quando cada base chegou na masseira (para a inatividade começar na chegada, nunca antes)
  rc as (select x.programacao_id, jsonb_agg(jsonb_build_object('em', x.em, 'q', x.q) order by x.em) lista
           from (select ti.programacao_id, t.recebido_em em, sum(coalesce(ti.recebido,0)) q
                   from public.transferencia_itens ti join public.transferencias t on t.id = ti.transferencia_id
                  where ti.programacao_id in (select id from pg) and t.origem_id = v_pes and t.destino_id = v_mac and t.situacao = 'recebida'
                    and t.recebido_em is not null
                  group by 1, 2) x group by 1),
  per as (select m.programacao_id, sum(-m.quantidade) q from public.movimentos m
           where m.tipo = 'perda' and m.local_id = v_mac and m.programacao_id in (select id from pg) group by 1),
  bt as (select b.programacao_id, count(*) filter (where b.situacao <> 'cancelada') ini,
                count(*) filter (where b.situacao = 'finalizada') fin,
                count(*) filter (where b.situacao = 'finalizada' and b.perdida) perd,
                sum(b.quantidade_produzida) filter (where b.situacao = 'finalizada') prod,
                max(b.iniciada_em) filter (where b.situacao <> 'cancelada') ult
           from public.bateladas b where b.programacao_id in (select id from pg) group by 1)
  select g.id, g.data, g.ficha_id, g.maceira_id, g.operador_id, g.prioridade,
         g.quantidade, coalesce(lt.q,0), coalesce(ti.env,0), coalesce(ti.rec,0), coalesce(ti.dev,0), coalesce(per.q,0),
         coalesce(bt.ini,0)::numeric, coalesce(bt.fin,0)::numeric, coalesce(bt.prod,0), g.finalizada_em is not null,
         greatest(g.quantidade - coalesce(lt.q,0), 0),
         coalesce(lt.napes,0),
         greatest(coalesce(ti.env,0) - coalesce(ti.rec,0), 0),
         greatest(coalesce(ti.rec,0) - coalesce(ti.dev,0) - coalesce(per.q,0) - coalesce(bt.ini,0), 0),
         greatest(coalesce(bt.ini,0) - coalesce(bt.fin,0), 0)::numeric,
         ti.prim, bt.ult, coalesce(lt.agd,0), coalesce(lt.est,0), coalesce(bt.perd,0)::numeric, g.linha_id, coalesce(rc.lista, '[]'::jsonb)
    from pg g left join lt on lt.programacao_id = g.id left join ti on ti.programacao_id = g.id left join rc on rc.programacao_id = g.id
    left join per on per.programacao_id = g.id left join bt on bt.programacao_id = g.id
   order by g.data, g.linha_id nulls last, g.prioridade, g.id;
end $function$;
revoke execute on function public.fluxo_producao(date, date) from public, anon;
grant execute on function public.fluxo_producao(date, date) to authenticated;

-- ---------------------------------------------------------------------
-- 4. INICIAR BATELADA: parada, fila da linha e massa de outra linha
-- ---------------------------------------------------------------------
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
        v_m public.maceiras; v_par public.paradas_masseira; v_emp bigint; v_lin_nome text;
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
  select * into v_m from public.maceiras where id = (p->>'maceira_id')::bigint;
  -- v2.49 (decisão 005): masseira PARADA não inicia batelada (a outra da linha segue puxando a fila)
  select * into v_par from public.paradas_masseira where maceira_id = v_m.id and fim is null;
  if found then
    raise exception 'A % está parada (%) desde as %. Quando ela voltar, toque em "%".', v_m.nome,
      case v_par.tipo when 'manutencao' then 'manutenção' else 'sem carrinho ou forma' end,
      to_char(v_par.inicio at time zone 'America/Sao_Paulo', 'HH24:MI'),
      case v_par.tipo when 'manutencao' then 'A máquina voltou a funcionar' else 'Voltar a produzir' end;
  end if;
  -- v2.49: a fila é da LINHA. Massa de outra linha só com "Fazer massa de outra linha" (empréstimo aberto nesta masseira)
  if v_prog.id is not null and v_prog.linha_id is not null and cardinality(v_m.linhas) > 0 and not (v_prog.linha_id = any(v_m.linhas)) then
    select id into v_emp from public.masseira_emprestimos where maceira_id = v_m.id and fim is null and ficha_id = v_prog.ficha_id
       and (inicio at time zone 'America/Sao_Paulo')::date = public._hoje();
    if v_emp is null then
      select nome into v_lin_nome from public.linhas_producao where id = v_prog.linha_id;
      raise exception 'Esta massa é da linha %. Para bater na %, use "Fazer massa de outra linha".', coalesce(v_lin_nome, 'de outra linha'), v_m.nome;
    end if;
  end if;
  v_mis := public._mistura_da_ficha(v_ficha);

  -- "Receber e iniciar": recebe as bases desta receita que estão a caminho
  if coalesce((p->>'receber')::boolean, false) then
    for t in select distinct tr.id from public.transferencias tr join public.transferencia_itens ti on ti.transferencia_id = tr.id
              where tr.situacao = 'enviada' and tr.destino_id = v_mac and ti.produto_id = v_mis
                and (tr.liberar_em is null or tr.liberar_em <= public._hoje()) loop   -- v2.43: agendado só na data
      perform public.receber_transferencia(jsonb_build_object('id', t.id, 'operador_id', v_oper, 'pin', p->>'pin'));
    end loop;
  end if;

  select coalesce(disponivel, 0) into e from public.estoque_local where produto_id = v_mis and local_id = v_mac;
  if coalesce(e, 0) < 0.9999 then
    raise exception 'A base de % ainda não chegou na masseira. Receba da pesagem antes de iniciar.', f.nome;
  end if;

  insert into public.bateladas (programacao_id, ficha_id, maceira_id, operador_id, rendimento_padrao, observacao, emprestimo_id)
  values ((p->>'programacao_id')::bigint, v_ficha, (p->>'maceira_id')::bigint, v_oper, f.rendimento_qtd, public._texto(p,'observacao'), v_emp)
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
  -- v2.49: a massa emprestada terminou (todas as bateladas do dia desta massa na linha dona já iniciadas) = o empréstimo
  -- termina sozinho, em qualquer masseira que esteja com ela (falta de base por um tempo NÃO encerra: é "aguardando a pesagem")
  for t in select e2.id from public.masseira_emprestimos e2 where e2.fim is null and e2.ficha_id = v_ficha
             and not exists (select 1 from public.programacoes g where g.data = public._hoje() and g.ficha_id = e2.ficha_id
                               and g.linha_id = e2.linha_id and g.situacao = 'ativa' and g.finalizada_em is null
                               and (select count(*) from public.bateladas b where b.programacao_id = g.id and b.situacao <> 'cancelada') < ceil(g.quantidade)) loop
    perform public._fechar_emprestimo(t.id, v_oper, true);
  end loop;
  return v_b;
end $function$;
revoke execute on function public.iniciar_batelada(jsonb) from public, anon;
grant execute on function public.iniciar_batelada(jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public._diario_batelada()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_custo numeric;
begin
  if tg_op = 'INSERT' then
    perform public._diario('iniciou_batelada', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
      'batelada_id', new.id, 'operador_id', new.operador_id, 'quantidade', 1, 'destino_id', public._local_tipo('maceiras'),
      'detalhe', jsonb_strip_nulls(jsonb_build_object('maceira_id', new.maceira_id, 'emprestimo_id', new.emprestimo_id,
        'emprestada', case when new.emprestimo_id is not null then true end))));
    return new;
  end if;
  if new.situacao is distinct from old.situacao then
    if new.situacao = 'finalizada' and new.perdida then
      select custo_mistura + custo_maceira into v_custo from public.batelada_custos where batelada_id = new.id;
      perform public._diario('perdeu_massa', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
        'batelada_id', new.id, 'operador_id', coalesce(new.finalizada_operador_id, new.operador_id), 'quantidade', 1,
        'motivo_codigo', new.perda_motivo_codigo, 'motivo', new.perda_motivo, 'custo', v_custo));
    elsif new.situacao = 'finalizada' then
      perform public._diario('produziu', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
        'batelada_id', new.id, 'operador_id', new.finalizada_operador_id, 'quantidade', new.quantidade_produzida,
        'detalhe', jsonb_strip_nulls(jsonb_build_object('maceira_id', new.maceira_id, 'temperatura', new.temperatura_final,
          'emprestada', case when new.emprestimo_id is not null then true end))));
    elsif new.situacao = 'cancelada' then
      perform public._diario('cancelou_batelada', jsonb_build_object('programacao_id', new.programacao_id, 'ficha_id', new.ficha_id,
        'batelada_id', new.id, 'quantidade', 1, 'motivo', new.cancelada_motivo));
    end if;
  end if;
  return new;
end $function$;
revoke execute on function public._diario_batelada() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 5. MUDAR O DIA (remarcar/antecipar): só a engenharia
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.remarcar_mistura(p jsonb)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_q numeric := (p->>'quantidade')::numeric; v_dest public.programacoes; v_orig public.programacoes; l record;
        v_lotes bigint[]; v_total numeric := 0; v_prog bigint; v_n int := 0; v_ts bigint[] := '{}'; v_t bigint; v_resto numeric;
        v_x numeric; v_id bigint; v_motivo text := nullif(btrim(coalesce(p->>'motivo', '')), ''); v_falta numeric;
        v_data_ant date; v_reenviar record;
begin
  -- v2.49 (decisão 005): mudar o dia (remarcar/antecipar) é SÓ da engenharia
  perform public._exigir('programacao');
  perform public._operador_acao(p, null);
  if v_motivo is null or length(v_motivo) < 3 then raise exception 'Informe o motivo.'; end if;
  if length(v_motivo) > 300 then raise exception 'Motivo muito longo (máximo 300 letras).'; end if;
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantas bases.'; end if;
  if jsonb_typeof(coalesce(p->'lotes', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'lotes') > 200 then raise exception 'Lista inválida.'; end if;
  select array_agg((x)::bigint) into v_lotes from jsonb_array_elements_text(p->'lotes') x;
  for l in select * from public.misturas_lotes where id = any(v_lotes) order by pesado_em, id for update loop
    if l.situacao not in ('pesagem','agendado') then raise exception 'Só dá para remarcar bases na pesagem ou agendadas (não recebidas).'; end if;
    if l.programacao_id is null then raise exception 'Bases sem programação: use "Usar" na programação de destino.'; end if;
    if v_n = 0 then v_prog := l.programacao_id; v_data_ant := l.data_producao;
    elsif l.programacao_id <> v_prog then raise exception 'Remarque uma programação por vez.'; end if;
    v_n := v_n + 1; v_total := v_total + l.quantidade;
    if l.situacao = 'agendado' and not (l.transferencia_id = any(v_ts)) then v_ts := v_ts || l.transferencia_id; end if;
  end loop;
  if v_n = 0 then raise exception 'Nenhuma base escolhida.'; end if;
  if v_q > v_total + 0.00005 then raise exception 'Só há % bases aqui.', public._fmt(v_total); end if;
  select * into v_orig from public.programacoes where id = v_prog for update;
  select * into v_dest from public.programacoes where id = (p->>'destino_id')::bigint for update;
  if not found or v_dest.situacao <> 'ativa' or v_dest.finalizada_em is not null then
    raise exception 'Escolha a programação de destino (programe a massa na nova data antes, se ainda não houver).';
  end if;
  if v_dest.id = v_orig.id then raise exception 'Escolha outra data.'; end if;
  if v_dest.ficha_id <> v_orig.ficha_id then raise exception 'A programação de destino precisa ser da mesma massa.'; end if;
  if v_dest.data < public._hoje() then raise exception 'Não dá para remarcar para um dia que já passou.'; end if;
  v_falta := greatest(v_dest.quantidade - public._pesado_prog(v_dest.id), 0);
  if v_q > v_falta + 0.00005 then raise exception 'A programação de % só precisa de mais % bases.', to_char(v_dest.data, 'DD/MM'), public._fmt(v_falta); end if;

  -- agendados: o envio é cancelado; os baldes que não forem remarcados voltam a ser agendados como estavam
  foreach v_t in array v_ts loop perform public._cancelar_envio(v_t, 'Remarcação: ' || v_motivo); end loop;

  v_resto := v_q;
  for l in select * from public.misturas_lotes where id = any(v_lotes) or (lote_pai_id = any(v_lotes) and situacao = 'pesagem')
            order by pesado_em, id for update loop
    exit when v_resto <= 0.00005;
    if l.situacao <> 'pesagem' or l.programacao_id <> v_orig.id then continue; end if;
    v_x := least(l.quantidade, v_resto);
    v_id := public._lote_dividir(l.id, v_x);
    update public.misturas_lotes set programacao_id = v_dest.id, data_producao = v_dest.data, atualizado_em = now() where id = v_id;
    v_resto := v_resto - v_x;
  end loop;

  -- a programação antiga diminui (senão volta a pedir "falta pesar" e produz 2 vezes)
  perform set_config('artas.motivo', 'Remarcação: ' || v_motivo, true);
  perform set_config('artas.motivo_codigo', 'remarcacao', true);
  if v_orig.quantidade - v_q <= 0.00005 then
    update public.programacoes set situacao = 'cancelada', cancelado_motivo = 'Cancelada por remarcação: ' || v_motivo,
           atualizado_em = now(), atualizado_por = auth.uid() where id = v_orig.id;
  else
    update public.programacoes set quantidade = quantidade - v_q, atualizado_em = now(), atualizado_por = auth.uid() where id = v_orig.id;
  end if;
  perform set_config('artas.motivo', '', true);
  perform set_config('artas.motivo_codigo', '', true);

  -- o que sobrou dos envios cancelados volta a ser agendado/enviado como estava
  for v_reenviar in select array_agg(id) ids, sum(quantidade) q from public.misturas_lotes
                     where programacao_id = v_orig.id and situacao = 'pesagem' and id in (
                       select id from public.misturas_lotes where id = any(v_lotes) or lote_pai_id = any(v_lotes))
                       and cardinality(v_ts) > 0 loop
    if v_reenviar.q is not null and v_orig.quantidade - v_q > 0.00005 and v_data_ant >= public._hoje() then
      perform public._enviar_lotes(v_reenviar.ids, v_reenviar.q);
    end if;
  end loop;

  perform public._diario(case when v_dest.data < v_orig.data then 'antecipou' else 'remarcou' end,
    jsonb_build_object('programacao_id', v_orig.id, 'ficha_id', v_orig.ficha_id, 'quantidade', v_q,
      'de', to_char(v_orig.data, 'DD/MM/YYYY'), 'para', to_char(v_dest.data, 'DD/MM/YYYY'), 'motivo', v_motivo,
      'detalhe', jsonb_build_object('destino_programacao_id', v_dest.id)));
  -- a programação de destino também registra que recebeu os baldes (linha do tempo dela)
  perform public._diario(case when v_dest.data < v_orig.data then 'antecipou' else 'remarcou' end,
    jsonb_build_object('programacao_id', v_dest.id, 'ficha_id', v_dest.ficha_id, 'quantidade', v_q,
      'de', to_char(v_orig.data, 'DD/MM/YYYY'), 'para', to_char(v_dest.data, 'DD/MM/YYYY'), 'motivo', v_motivo,
      'detalhe', jsonb_build_object('origem_programacao_id', v_orig.id)));
  perform public._avisar_engenharia('remarcacao', format('%s %s %s de %s: de %s para %s. A programação de %s passou de %s para %s. Motivo: %s',
    case when v_dest.data < v_orig.data then 'Antecipada' else 'Remarcada' end || case when v_q = 1 then '' else 's' end,
    public._fmt(v_q), case when v_q = 1 then 'base' else 'bases' end,
    (select nome from public.fichas_tecnicas where id = v_orig.ficha_id), to_char(v_orig.data, 'DD/MM'), to_char(v_dest.data, 'DD/MM'),
    to_char(v_orig.data, 'DD/MM'), public._fmt(v_orig.quantidade), public._fmt(greatest(v_orig.quantidade - v_q, 0)), v_motivo), v_orig.id);
  return v_q;
end $function$;
revoke execute on function public.remarcar_mistura(jsonb) from public, anon;
grant execute on function public.remarcar_mistura(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 6. REGRA C: base pesada nunca volta a ser matéria-prima
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.corrigir_movimento(p_id bigint, p_quantidade_correta numeric, p_unidade text, p_motivo text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare o public.movimentos; v_prod public.produtos; v_efetiva numeric; v_nova numeric; v_delta numeric;
        v_custo numeric; v_novo bigint; v_proprio boolean; v_mesmo_dia boolean;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  if nullif(btrim(p_motivo), '') is null then raise exception 'Informe o motivo da correção.'; end if;
  select * into o from public.movimentos where id = p_id;
  if not found then raise exception 'Lançamento não encontrado.'; end if;
  if o.tipo = 'correcao' then raise exception 'Corrija o lançamento original, não a correção.'; end if;
  if o.tipo in ('transferencia','entrada_producao') or o.batelada_id is not null then
    if o.tipo = 'transferencia' then
      raise exception 'Transferência não se corrige. Se o destino ainda não recebeu, cancele na tela Transferências (a mercadoria volta para a origem). Depois de recebida e conferida pelo destino, ela não pode mais ser alterada: diferenças se acertam por inventário.';
    end if;
    raise exception 'Este lançamento é automático da produção: corrija pela própria tela de origem.';
  end if;
  -- v2.49 (decisão 005, regra C): a baixa dos pós de uma PESAGEM nunca se corrige, nem pelo administrador
  -- (os pós já foram misturados na base; corrigir devolveria pó ao saldo com o balde ainda existindo)
  if o.producao_id is not null then
    raise exception 'A baixa dos pós de uma pesagem não se corrige: eles já viraram a base. Pesou certo e lançou errado? Faça um AJUSTE DE ESTOQUE do pó em Estoque › Inventário (local Pesagem), com o motivo. Base que não vai ser usada: "Apontar perda" na Pesagem.';
  end if;

  -- REGRA DE PRAZO (v2.18/v2.19): só o ADMINISTRADOR corrige a qualquer momento. Os demais (almoxarifado e quem lançou):
  -- CONSUMO até 1 hora depois do lançamento; os outros só no MESMO DIA (horário de Brasília).
  -- Depois disso, a diferença se acerta por INVENTÁRIO (contagem), nunca por correção.
  v_mesmo_dia := (o.data_hora at time zone 'America/Sao_Paulo')::date = public._hoje();
  v_proprio := o.usuario_id = auth.uid()
               and o.tipo in ('entrada','saida_receita','saida_avulsa','saida_almox','consumo');
  if o.tipo in ('implantacao','inventario') then
    if not ('admin' = any(public.meus_papeis())) then
      raise exception 'Só o administrador corrige implantação de saldo e inventário.' using errcode = '42501';
    end if;
  elsif not ('admin' = any(public.meus_papeis())) then
    if not (public.pode('corrigir') or v_proprio) then
      raise exception 'Sem permissão: você só pode corrigir os seus próprios lançamentos do dia.' using errcode = '42501';
    end if;
    -- consumo (no setor e pela receita da pesagem): só até 1 HORA depois do lançamento
    if o.tipo in ('consumo','saida_receita') and now() - o.data_hora > interval '1 hour' then
      raise exception 'Prazo para correção encerrado. Consumo só pode ser corrigido em até 1 hora depois do lançamento (este foi em %). Para acertar o estoque agora, faça um acerto de inventário (Estoque › Inventário). Dúvidas? Fale com o administrador do sistema.',
        to_char(o.data_hora at time zone 'America/Sao_Paulo', 'DD/MM/YYYY "às" HH24:MI') using errcode = '42501';
    end if;
    if not v_mesmo_dia then
      raise exception 'Prazo para correção encerrado. Este lançamento é de % e só podia ser corrigido no mesmo dia. Para acertar o estoque agora, faça um acerto de inventário (Estoque › Inventário). Dúvidas? Fale com o administrador do sistema.',
        to_char(o.data_hora at time zone 'America/Sao_Paulo', 'DD/MM/YYYY') using errcode = '42501';
    end if;
  end if;

  if p_quantidade_correta is null or p_quantidade_correta < 0 then
    raise exception 'Informe a quantidade correta (zero se o lançamento não deveria existir).';
  end if;
  select * into v_prod from public.produtos where id = o.produto_id;
  select o.quantidade + coalesce(sum(c.quantidade), 0) into v_efetiva
    from public.movimentos c where c.corrige_id = o.id;
  v_nova := sign(o.quantidade) * p_quantidade_correta * public._fator(o.produto_id, p_unidade);
  v_delta := round(v_nova - v_efetiva, 4);
  if v_delta = 0 then raise exception 'A quantidade informada é igual à atual; nada a corrigir.'; end if;

  v_custo := case when o.quantidade > 0 then o.custo_unitario end;
  v_novo := public._movimentar(o.produto_id, 'correcao', v_delta, v_custo,
    jsonb_build_object('corrige_id', o.id, 'motivo', btrim(p_motivo), 'local_id', o.local_id,
      'observacao', format('Corrige lançamento #%s: de %s para %s %s', o.id,
                           public._fmt(abs(v_efetiva)), public._fmt(abs(v_nova)), public._un(v_prod.unidade_estoque, abs(v_nova)))));

  if o.pedido_item_id is not null then
    update public.pedido_itens set qtd_recebida_base = greatest(qtd_recebida_base + v_delta, 0)
     where id = o.pedido_item_id;
    perform public._atualizar_status_pedido((select pedido_id from public.pedido_itens where id = o.pedido_item_id));
  end if;
  return v_novo;
end $function$;
revoke execute on function public.corrigir_movimento(bigint, numeric, text, text) from public, anon;
grant execute on function public.corrigir_movimento(bigint, numeric, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 7. FILA DA LINHA: ordem, urgente, "fora da ordem", avisos e recados por LINHA
-- ---------------------------------------------------------------------
-- texto da ordem atual da fila de uma linha ("Nova ordem: 1º Pão de forma · 2º …")
create or replace function public._texto_ordem_linha(p_linha bigint, p_data date)
returns text language sql stable security definer set search_path = public, pg_temp as $$
  select left('Nova ordem: ' || coalesce(string_agg(s.n || 'º ' || s.nome, ' · ' order by s.n), '–'), 600)
    from (select row_number() over (order by g.prioridade nulls last, g.id) n, f.nome
            from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
           where g.linha_id = p_linha and g.data = p_data and g.situacao = 'ativa' and g.finalizada_em is null
           order by g.prioridade nulls last, g.id limit 8) s
$$;
revoke execute on function public._texto_ordem_linha(bigint, date) from public, anon, authenticated;

create or replace function public._avisar_nova_ordem(p_antes jsonb, p_setor text)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_hoje date := public._hoje(); r record; v_n int := 0; v_txt text; v_prim bigint; v_env boolean;
begin
  for r in
    select distinct g.linha_id lin from public.programacoes g
     where p_setor = 'masseira' and g.id in (select k::bigint from jsonb_object_keys(p_antes) k)
       and g.data = v_hoje and g.linha_id is not null and g.situacao = 'ativa'
    union
    select null::bigint where p_setor = 'pesagem'
  loop
    with mud as (
      select g.id, upper(f.nome) nome,
             case when p_setor = 'pesagem' then g.prioridade_pesagem else g.prioridade end nova,
             (p_antes -> g.id::text ->> 'p')::int velha
        from public.programacoes g join public.fichas_tecnicas f on f.id = g.ficha_id
       where g.id in (select k::bigint from jsonb_object_keys(p_antes) k) and g.data = v_hoje and g.situacao = 'ativa'
         and (p_setor = 'pesagem' or (g.linha_id = r.lin and (p_antes -> g.id::text ->> 'l')::bigint is not distinct from r.lin))),
    m2 as (select * from mud where nova is distinct from velha and velha is not null),
    esc as (
      select * from m2 where nova < velha and (select count(*) from m2 where nova < velha) = 1
      union all
      select * from m2 where nova > velha and (select count(*) from m2 where nova < velha) <> 1 and (select count(*) from m2 where nova > velha) = 1
      union all
      select * from m2 where nova < velha and (select count(*) from m2 where nova < velha) > 1 and (select count(*) from m2 where nova > velha) <> 1)
    select left(string_agg(case when nova = 1 then nome || ' passou para o 1º lugar: PRIORIDADE MÁXIMA.'
                                else nome || ' passou de ' || velha || 'º para ' || nova || 'º lugar.' end, ' ' order by nova), 500),
           min(id), bool_or(public._base_enviada(id))
      into v_txt, v_prim, v_env from esc;
    if v_txt is not null then
      if p_setor = 'pesagem' then
        insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe)
        values ('pesagem', v_prim, 'ordem', v_txt, public._texto_ordem_pesagem(v_hoje));
      else
        insert into public.avisos_producao (linha_id, programacao_id, tipo, texto, detalhe, liberado_em)
        values (r.lin, v_prim, 'ordem', v_txt, public._texto_ordem_linha(r.lin, v_hoje), case when v_env then now() end);
      end if;
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end $$;
revoke execute on function public._avisar_nova_ordem(jsonb, text) from public, anon, authenticated;

-- avisos para o tablet quando a programação de HOJE muda (agora por LINHA: as duas masseiras veem)
create or replace function public._aviso_programacao()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_ficha text; v_lin_old text; v_lin_new text; v_q text; v_lote boolean := coalesce(current_setting('pss.reordenando', true), '') = '1';
        v_env boolean; v_lib timestamptz; v_mov int := 0;
begin
  if new.data is distinct from public._hoje() then return new; end if;              -- só a produção do dia
  select upper(nome) into v_ficha from public.fichas_tecnicas where id = new.ficha_id;
  v_q := trim(to_char(new.quantidade, 'FM999990.##')); v_q := rtrim(v_q, '.');
  v_env := tg_op = 'UPDATE' and public._base_enviada(new.id);
  v_lib := case when v_env then now() end;                                          -- null = guardado até a base sair
  if tg_op = 'INSERT' then
    if new.situacao = 'ativa' then
      if new.linha_id is not null then
        insert into public.avisos_producao (linha_id, programacao_id, tipo, texto, detalhe, liberado_em) values (new.linha_id, new.id, 'nova',
          format('NOVA produção: %s (%s bateladas), em %sº lugar.', v_ficha, v_q, coalesce(new.prioridade::text, '?')),
          public._texto_ordem_linha(new.linha_id, new.data), null);
      end if;
      insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe) values ('pesagem', new.id, 'nova',
        format('NOVA produção para pesar: %s (%s receitas).', v_ficha, v_q), public._texto_ordem_pesagem(new.data));
    end if;
    return new;
  end if;
  if new.finalizada_em is not null and old.finalizada_em is null then return new; end if;   -- finalização não é mudança
  if new.situacao = 'cancelada' and old.situacao is distinct from 'cancelada' then
    if old.linha_id is not null and v_env then
      insert into public.avisos_producao (linha_id, programacao_id, tipo, texto) values (old.linha_id, new.id, 'retirada',
        format('CANCELADA: %s não é mais para fazer.', v_ficha));
    end if;
    insert into public.avisos_producao (setor, programacao_id, tipo, texto) values ('pesagem', new.id, 'retirada',
      format('CANCELADA: %s não é mais para pesar.', v_ficha));
    return new;
  end if;
  if new.situacao <> 'ativa' then return new; end if;
  if new.linha_id is distinct from old.linha_id then
    select nome into v_lin_old from public.linhas_producao where id = old.linha_id;
    select nome into v_lin_new from public.linhas_producao where id = new.linha_id;
    if old.linha_id is not null and v_env then
      insert into public.avisos_producao (linha_id, programacao_id, tipo, texto) values (old.linha_id, new.id, 'masseira',
        format('SAIU desta linha: %s foi para a linha %s.', v_ficha, coalesce(v_lin_new, 'sem linha')));
    end if;
    if not v_env and new.linha_id is not null then   -- avisos guardados da linha antiga passam para a nova
      update public.avisos_producao set linha_id = new.linha_id, maceira_id = null
       where programacao_id = new.id and setor = 'masseira' and liberado_em is null and ciente_em is null;
      get diagnostics v_mov = row_count;
    end if;
    if new.linha_id is not null and (v_env or v_mov = 0) then
      insert into public.avisos_producao (linha_id, programacao_id, tipo, texto, liberado_em) values (new.linha_id, new.id, 'masseira',
        format('VEIO para esta linha: %s (%s bateladas), em %sº lugar%s.', v_ficha, v_q, coalesce(new.prioridade::text, '?'),
               case when v_lin_old is not null then ', vindo da linha ' || v_lin_old else '' end), v_lib);
    end if;
    return new;
  end if;
  if not v_lote and new.linha_id is not null and new.prioridade is distinct from old.prioridade then
    insert into public.avisos_producao (linha_id, programacao_id, tipo, texto, detalhe, liberado_em) values (new.linha_id, new.id, 'ordem',
      case when new.prioridade = 1 then format('%s passou para o 1º lugar: PRIORIDADE MÁXIMA.', v_ficha)
           else format('%s passou de %sº para %sº lugar.', v_ficha, coalesce(old.prioridade::text, '?'), coalesce(new.prioridade::text, '?')) end,
      public._texto_ordem_linha(new.linha_id, new.data), v_lib);
  end if;
  if new.linha_id is not null and new.quantidade is distinct from old.quantidade then
    insert into public.avisos_producao (linha_id, programacao_id, tipo, texto, liberado_em) values (new.linha_id, new.id, 'quantidade',
      format('QUANTIDADE mudou: %s agora são %s bateladas (antes %s).', v_ficha, v_q, rtrim(trim(to_char(old.quantidade, 'FM999990.##')), '.')), v_lib);
  end if;
  return new;
end $$;
revoke execute on function public._aviso_programacao() from public, anon, authenticated;

-- "fora da ordem": a 1ª da fila da LINHA que tem base; massa de outra linha (empréstimo) não conta
create or replace function public._batelada_ordem()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare v_prog public.programacoes; v_esperada bigint; v_mac bigint := public._local_tipo('maceiras');
begin
  if new.programacao_id is null or new.maceira_id is null then return new; end if;
  if new.emprestimo_id is not null then new.fora_da_ordem := false; return new; end if;
  select * into v_prog from public.programacoes where id = new.programacao_id;
  if not found then return new; end if;
  select p.id into v_esperada
    from public.programacoes p
   where p.data = v_prog.data and p.linha_id is not distinct from v_prog.linha_id and p.situacao = 'ativa' and p.finalizada_em is null
     and (select count(*) from public.bateladas b where b.programacao_id = p.id and b.situacao <> 'cancelada') < ceil(p.quantidade)
     and exists (select 1 from public.produtos m join public.estoque_local e on e.produto_id = m.id and e.local_id = v_mac
                  where m.ficha_id = p.ficha_id and m.categoria = 'intermediario' and e.disponivel >= 0.9999)
   order by p.prioridade nulls last, p.id
   limit 1;
  new.fora_da_ordem := v_esperada is not null and v_esperada <> new.programacao_id;
  return new;
end $$;
revoke execute on function public._batelada_ordem() from public, anon, authenticated;

-- QUADRO (PCP): ordem e linha de cada programação. p: [{ id, linha_id, prioridade }]
create or replace function public.reordenar_programacao(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare itj jsonb; v_n int := 0; v_antes jsonb;
begin
  perform public._exigir('programacao');
  if jsonb_typeof(coalesce(p, 'null'::jsonb)) <> 'array' then raise exception 'Lista inválida.'; end if;
  if jsonb_array_length(p) > 500 then raise exception 'Lista grande demais.'; end if;
  select coalesce(jsonb_object_agg(g.id::text, jsonb_build_object('l', g.linha_id, 'p', g.prioridade)), '{}'::jsonb) into v_antes
    from public.programacoes g where g.id in (select (x->>'id')::bigint from jsonb_array_elements(p) x);
  perform set_config('pss.reordenando', '1', true);
  for itj in select * from jsonb_array_elements(p) loop
    if (itj->>'prioridade') is not null and (itj->>'prioridade')::int not between 1 and 9999 then raise exception 'Posição inválida.'; end if;
    if (itj->>'linha_id') is not null and not exists (select 1 from public.linhas_producao where id = (itj->>'linha_id')::bigint) then
      raise exception 'Linha inválida.'; end if;
    update public.programacoes set linha_id = case when itj ? 'linha_id' then (itj->>'linha_id')::bigint else linha_id end,
           prioridade = coalesce((itj->>'prioridade')::int, prioridade),
           operador_id = case when itj ? 'operador_id' then (itj->>'operador_id')::bigint else operador_id end,
           atualizado_em = now(), atualizado_por = auth.uid()
     where id = (itj->>'id')::bigint and situacao = 'ativa' and finalizada_em is null;
    v_n := v_n + found::int;
  end loop;
  perform set_config('pss.reordenando', '', true);
  perform public._avisar_nova_ordem(v_antes, 'masseira');
  return v_n;
end $$;
revoke execute on function public.reordenar_programacao(jsonb) from public, anon;
grant execute on function public.reordenar_programacao(jsonb) to authenticated;

create or replace function public.programacao_urgente(p_id bigint)
returns boolean language plpgsql security definer set search_path = public, pg_temp as $$
declare v public.programacoes; v_nome text;
begin
  perform public._exigir('programacao');
  select * into v from public.programacoes where id = p_id for update;
  if not found or v.situacao <> 'ativa' or v.finalizada_em is not null then raise exception 'Esta produção não está aberta.'; end if;
  select upper(nome) into v_nome from public.fichas_tecnicas where id = v.ficha_id;
  perform set_config('pss.reordenando', '1', true);
  with o as (select g.id, row_number() over (order by case when g.id = p_id then 0 else 1 end, g.prioridade_pesagem nulls last, g.id) n
               from public.programacoes g where g.data = v.data and g.situacao = 'ativa' and g.finalizada_em is null)
  update public.programacoes g set prioridade_pesagem = least(o.n, 9999), atualizado_em = now(), atualizado_por = auth.uid()
    from o where o.id = g.id and g.prioridade_pesagem is distinct from least(o.n, 9999);
  if v.linha_id is not null then
    with o as (select g.id, row_number() over (order by case when g.id = p_id then 0 else 1 end, g.prioridade nulls last, g.id) n
                 from public.programacoes g where g.data = v.data and g.linha_id = v.linha_id and g.situacao = 'ativa' and g.finalizada_em is null)
    update public.programacoes g set prioridade = least(o.n, 9999), atualizado_em = now(), atualizado_por = auth.uid()
      from o where o.id = g.id and g.prioridade is distinct from least(o.n, 9999);
  end if;
  perform set_config('pss.reordenando', '', true);
  if v.data = public._hoje() then
    if v.linha_id is not null then
      insert into public.avisos_producao (linha_id, programacao_id, tipo, texto, detalhe, liberado_em) values (v.linha_id, p_id, 'urgente',
        format('URGENTE: %s passou para o 1º lugar. PRIORIDADE MÁXIMA.', v_nome), public._texto_ordem_linha(v.linha_id, v.data),
        case when public._base_enviada(p_id) then now() end);
    end if;
    insert into public.avisos_producao (setor, programacao_id, tipo, texto, detalhe) values ('pesagem', p_id, 'urgente',
      format('URGENTE: pese %s primeiro. PRIORIDADE MÁXIMA.', v_nome), public._texto_ordem_pesagem(v.data));
  end if;
  return true;
end $$;
revoke execute on function public.programacao_urgente(bigint) from public, anon;
grant execute on function public.programacao_urgente(bigint) to authenticated;

-- recado do engenheiro/gestor: agora para a LINHA (as duas masseiras veem; o padeiro confirma com nome + senha)
drop function if exists public.enviar_recado_producao(bigint, text);
create or replace function public.enviar_recado_producao(p_linha bigint, p_texto text)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_id bigint; v_t text := nullif(btrim(coalesce(p_texto, '')), '');
begin
  perform public._exigir('programacao');
  if v_t is null then raise exception 'Escreva o recado.'; end if;
  if length(v_t) > 300 then raise exception 'Recado muito longo (máximo 300 letras).'; end if;
  if not exists (select 1 from public.linhas_producao where id = p_linha) then raise exception 'Escolha a linha.'; end if;
  insert into public.avisos_producao (linha_id, tipo, texto, liberado_em) values (p_linha, 'recado', 'RECADO: ' || v_t, now()) returning id into v_id;
  return v_id;
end $$;
revoke execute on function public.enviar_recado_producao(bigint, text) from public, anon;
grant execute on function public.enviar_recado_producao(bigint, text) to authenticated;

-- ---------------------------------------------------------------------
-- 8. PARADAS DE MASSEIRA (o padeiro abre e encerra com nome + senha)
--    abrir:   p: { maceiras: [ids], tipo: manutencao | falta_carrinho_forma, sabe_motivo, motivo_texto, operador_id, pin }
--    encerrar: p: { parada_id, operador_id, pin }
-- ---------------------------------------------------------------------
create or replace function public.abrir_parada_masseira(p jsonb)
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint; v_tipo text := p->>'tipo'; v_macs bigint[]; v_m public.maceiras; v_sabe boolean; v_txt text; v_lin bigint;
        v_grupo uuid := gen_random_uuid(); v_n int := 0; v_id bigint; v_par public.paradas_masseira; v_prim boolean := true;
begin
  perform public._exigir('batelada');
  v_oper := public._operador_acao(p, null);
  if v_oper is null then raise exception 'Escolha o seu nome e digite a senha.'; end if;
  if v_tipo is null or v_tipo not in ('manutencao','falta_carrinho_forma') then raise exception 'Tipo de parada inválido.'; end if;
  if jsonb_typeof(coalesce(p->'maceiras', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'maceiras') = 0 then raise exception 'Escolha a masseira.'; end if;
  if jsonb_array_length(p->'maceiras') > 20 then raise exception 'Lista inválida.'; end if;
  select array_agg(distinct (x)::bigint) into v_macs from jsonb_array_elements_text(p->'maceiras') x;
  if v_tipo = 'manutencao' then
    if cardinality(v_macs) <> 1 then raise exception 'A parada para manutenção é de uma masseira por vez.'; end if;
    v_sabe := (p->>'sabe_motivo')::boolean;
    if v_sabe is null then raise exception 'Diga se você sabe o que aconteceu.'; end if;
    v_txt := case when v_sabe then nullif(btrim(coalesce(p->>'motivo_texto', '')), '') end;
    if v_sabe and (v_txt is null or length(v_txt) < 3) then raise exception 'Escreva o que aconteceu.'; end if;
    if length(coalesce(v_txt, '')) > 300 then raise exception 'Texto muito longo (máximo 300 letras).'; end if;
  end if;
  for v_m in select * from public.maceiras where id = any(v_macs) order by ordem, id loop
    if not v_m.ativa then raise exception 'A % está desativada.', v_m.nome; end if;
    if v_prim then v_lin := v_m.linhas[1]; v_prim := false;
    elsif v_m.linhas[1] is distinct from v_lin then raise exception 'Escolha masseiras da mesma linha.'; end if;
    select * into v_par from public.paradas_masseira where maceira_id = v_m.id and fim is null;
    if found then raise exception 'A % já está parada desde as %.', v_m.nome, to_char(v_par.inicio at time zone 'America/Sao_Paulo', 'HH24:MI'); end if;
    insert into public.paradas_masseira (maceira_id, tipo, sabe_motivo, motivo_texto, grupo, aberta_operador_id)
    values (v_m.id, v_tipo, v_sabe, v_txt, v_grupo, v_oper) returning id into v_id;
    perform public._diario('parou', jsonb_build_object('operador_id', v_oper, 'motivo_codigo', v_tipo,
      'motivo', case when v_tipo = 'manutencao' then coalesce('Manutenção: ' || v_txt, 'Manutenção: a máquina parou (não sabe o motivo)')
                     else 'Sem carrinho ou forma' end,
      'detalhe', jsonb_build_object('maceira_id', v_m.id, 'parada_id', v_id, 'tipo', v_tipo)));
    if v_tipo = 'manutencao' then
      perform public._avisar_engenharia('parada', format('%s PARADA para manutenção desde as %s. %s', v_m.nome,
        to_char(now() at time zone 'America/Sao_Paulo', 'HH24:MI'),
        coalesce('O que aconteceu: ' || v_txt, 'O padeiro não sabe o motivo (a máquina parou).')), null);
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n <> cardinality(v_macs) then raise exception 'Masseira não encontrada.'; end if;
  return v_n;
end $$;
revoke execute on function public.abrir_parada_masseira(jsonb) from public, anon;
grant execute on function public.abrir_parada_masseira(jsonb) to authenticated;

create or replace function public.encerrar_parada_masseira(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint; v_par public.paradas_masseira;
begin
  perform public._exigir('batelada');
  v_oper := public._operador_acao(p, null);
  if v_oper is null then raise exception 'Escolha o seu nome e digite a senha.'; end if;
  select * into v_par from public.paradas_masseira where id = (p->>'parada_id')::bigint for update;
  if not found or v_par.fim is not null then raise exception 'Esta parada já foi encerrada (atualize a tela).'; end if;
  update public.paradas_masseira set fim = greatest(now(), inicio), fechada_operador_id = v_oper, fechada_por = auth.uid() where id = v_par.id;
  perform public._diario('voltou', jsonb_build_object('operador_id', v_oper, 'motivo_codigo', v_par.tipo,
    'de', to_char(v_par.inicio at time zone 'America/Sao_Paulo', 'HH24:MI'), 'para', to_char(now() at time zone 'America/Sao_Paulo', 'HH24:MI'),
    'detalhe', jsonb_build_object('maceira_id', v_par.maceira_id, 'parada_id', v_par.id, 'tipo', v_par.tipo,
      'duracao_min', round((extract(epoch from (now() - v_par.inicio)) / 60.0)::numeric, 1))));
  return v_par.id;
end $$;
revoke execute on function public.encerrar_parada_masseira(jsonb) from public, anon;
grant execute on function public.encerrar_parada_masseira(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 9. MASSA DE OUTRA LINHA (o padeiro decide sozinho; fica registrado e a engenharia é avisada)
--    emprestar: p: { maceira_id, ficha_id, motivo_codigo: quebrou | aumentar | outro, motivo_texto, operador_id, pin }
--    parar:     p: { emprestimo_id, operador_id, pin }
-- ---------------------------------------------------------------------
create or replace function public._fechar_emprestimo(p_id bigint, p_oper bigint, p_auto boolean)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare e public.masseira_emprestimos;
begin
  select * into e from public.masseira_emprestimos where id = p_id for update;
  if not found or e.fim is not null then return; end if;
  update public.masseira_emprestimos set fim = greatest(now(), inicio), fim_automatico = coalesce(p_auto, false),
         fechado_operador_id = p_oper, fechado_por = auth.uid() where id = p_id;
  perform public._diario('fim_emprestimo', jsonb_build_object('operador_id', p_oper, 'ficha_id', e.ficha_id,
    'motivo', case when p_auto then 'Acabou a base desta massa na fila' else 'O padeiro parou de fazer esta massa' end,
    'detalhe', jsonb_build_object('maceira_id', e.maceira_id, 'emprestimo_id', e.id, 'linha_id', e.linha_id, 'automatico', coalesce(p_auto, false))));
end $$;
revoke execute on function public._fechar_emprestimo(bigint, bigint, boolean) from public, anon, authenticated;

create or replace function public.emprestar_massa(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint; v_cod text; v_txt text; v_m public.maceiras; v_prog public.programacoes; v_emp public.masseira_emprestimos;
        v_mis bigint; v_disp numeric; v_id bigint; v_ficha bigint := (p->>'ficha_id')::bigint; v_lin_nome text; v_ficha_nome text;
begin
  perform public._exigir('batelada');
  v_oper := public._operador_acao(p, null);
  if v_oper is null then raise exception 'Escolha o seu nome e digite a senha.'; end if;
  v_cod := public._motivo(p, array['quebrou','aumentar','outro']);
  v_txt := case v_cod when 'quebrou' then 'Outra masseira quebrou' when 'aumentar' then 'Aumentar a produção' else btrim(p->>'motivo_texto') end;
  select * into v_m from public.maceiras where id = (p->>'maceira_id')::bigint for update;
  if not found or not v_m.ativa then raise exception 'Escolha a masseira.'; end if;
  if exists (select 1 from public.paradas_masseira where maceira_id = v_m.id and fim is null) then
    raise exception 'A % está parada: encerre a parada antes.', v_m.nome; end if;
  -- empréstimo esquecido aberto de um dia que passou: termina sozinho (cada dia é individual)
  for v_emp in select * from public.masseira_emprestimos where maceira_id = v_m.id and fim is null
                  and (inicio at time zone 'America/Sao_Paulo')::date < public._hoje() loop
    perform public._fechar_emprestimo(v_emp.id, null, true);
  end loop;
  select * into v_emp from public.masseira_emprestimos where maceira_id = v_m.id and fim is null;
  if found then
    raise exception 'A % já está fazendo % de outra linha. Toque em "Parar de fazer esta massa" antes.', v_m.nome,
      (select nome from public.fichas_tecnicas where id = v_emp.ficha_id);
  end if;
  select * into v_prog from public.programacoes g
   where g.data = public._hoje() and g.situacao = 'ativa' and g.finalizada_em is null and g.ficha_id = v_ficha
     and g.linha_id is not null and (cardinality(v_m.linhas) = 0 or not (g.linha_id = any(v_m.linhas)))
   order by g.prioridade nulls last, g.id limit 1;
  if not found then raise exception 'Esta massa não está programada hoje em outra linha.'; end if;
  v_mis := public._mistura_da_ficha(v_ficha);
  select coalesce(disponivel, 0) into v_disp from public.estoque_local where produto_id = v_mis and local_id = public._local_tipo('maceiras');
  if coalesce(v_disp, 0) < 0.9999 then raise exception 'Esta massa ainda não tem base na fila (não chegou da pesagem).'; end if;
  insert into public.masseira_emprestimos (maceira_id, ficha_id, linha_id, motivo_codigo, motivo_texto, aberto_operador_id)
  values (v_m.id, v_ficha, v_prog.linha_id, v_cod, left(v_txt, 300), v_oper) returning id into v_id;
  select nome into v_lin_nome from public.linhas_producao where id = v_prog.linha_id;
  select nome into v_ficha_nome from public.fichas_tecnicas where id = v_ficha;
  perform public._diario('emprestou', jsonb_build_object('operador_id', v_oper, 'programacao_id', v_prog.id, 'ficha_id', v_ficha,
    'motivo_codigo', v_cod, 'motivo', v_txt, 'para', v_m.nome,
    'detalhe', jsonb_build_object('maceira_id', v_m.id, 'emprestimo_id', v_id, 'linha_id', v_prog.linha_id)));
  perform public._avisar_engenharia('emprestimo', format('%s vai bater %s (massa da linha %s). Motivo: %s', v_m.nome, upper(v_ficha_nome),
    coalesce(v_lin_nome, '?'), v_txt), v_prog.id);
  return v_id;
end $$;
revoke execute on function public.emprestar_massa(jsonb) from public, anon;
grant execute on function public.emprestar_massa(jsonb) to authenticated;

create or replace function public.parar_emprestimo(p jsonb)
returns bigint language plpgsql security definer set search_path = public, pg_temp as $$
declare v_oper bigint; e public.masseira_emprestimos;
begin
  perform public._exigir('batelada');
  v_oper := public._operador_acao(p, null);
  if v_oper is null then raise exception 'Escolha o seu nome e digite a senha.'; end if;
  select * into e from public.masseira_emprestimos where id = (p->>'emprestimo_id')::bigint;
  if not found or e.fim is not null then raise exception 'Esta massa já saiu da fila desta masseira (atualize a tela).'; end if;
  perform public._fechar_emprestimo(e.id, v_oper, false);
  return e.id;
end $$;
revoke execute on function public.parar_emprestimo(jsonb) from public, anon;
grant execute on function public.parar_emprestimo(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 10. DIFERENÇA NO RECEBIMENTO (envio da pesagem que não chegou inteiro): a PESAGEM resolve
--     p: { transferencia_id (a da diferença), acao: reenviar | perda, motivo_codigo, motivo_texto (perda), operador_id, pin }
--     Os baldes voltam a ficar "na pesagem"; reenviar = sai de novo (se a data de produção já passou, fica na pesagem
--     esperando a engenharia remarcar); perda = descarte com custo e aviso à engenharia. Nada volta a ser pó.
-- ---------------------------------------------------------------------
create or replace function public.resolver_diferenca_mistura(p jsonb)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare t public.transferencias; v_oper bigint; v_acao text := p->>'acao'; v_lotes bigint[]; v_q numeric; it record;
        v_pes bigint := public._local_tipo('pesagem'); v_mac bigint := public._local_tipo('maceiras');
        v_data date; v_prog bigint; v_ficha bigint; v_prob boolean;
begin
  perform public._exigir('saida_receita');
  v_oper := public._operador_acao(p, 'pesagem');
  if v_acao is null or v_acao not in ('reenviar','perda') then raise exception 'Escolha o que fazer: enviar de novo ou apontar perda.'; end if;
  select * into t from public.transferencias where id = (p->>'transferencia_id')::bigint for update;
  if not found or t.situacao <> 'separada' then raise exception 'Esta diferença já foi resolvida (atualize a tela).'; end if;
  if t.origem_id is distinct from v_pes or t.destino_id is distinct from v_mac then
    raise exception 'Esta diferença não é de um envio da pesagem: a engenharia confere.'; end if;
  select array_agg(id order by id), sum(quantidade), min(data_producao), min(programacao_id), min(ficha_id), bool_or(com_problema)
    into v_lotes, v_q, v_data, v_prog, v_ficha, v_prob
    from public.misturas_lotes where transferencia_id = t.id and situacao = 'divergencia';
  if v_lotes is null then raise exception 'Esta diferença já foi resolvida (atualize a tela).'; end if;
  -- os baldes voltam a ficar na Pesagem (separado → disponível) e o envio da diferença é encerrado
  for it in select * from public.transferencia_itens where transferencia_id = t.id loop
    perform public._mov_local(it.produto_id, t.origem_id, it.quantidade, -it.quantidade, it.qtd2, -it.qtd2,
      jsonb_build_object('transferencia_id', t.id, 'etapa', 'diferenca_resolvida', 'programacao_id', it.programacao_id, 'operador_id', v_oper,
                         'observacao', 'Diferença do recebimento resolvida na pesagem: balde de volta na Pesagem'));
  end loop;
  update public.transferencias set situacao = 'cancelada', cancelado_por = auth.uid(), cancelado_em = now(),
         cancelado_motivo = case v_acao when 'reenviar' then 'Diferença resolvida: baldes achados na pesagem' else 'Diferença resolvida: perda apontada' end
   where id = t.id;
  update public.misturas_lotes set situacao = 'pesagem', transferencia_id = null, atualizado_em = now() where id = any(v_lotes);
  perform public._diario('resolveu_diferenca', jsonb_build_object('operador_id', v_oper, 'transferencia_id', t.id, 'programacao_id', v_prog,
    'ficha_id', v_ficha, 'quantidade', v_q, 'para', case v_acao when 'reenviar' then 'enviar de novo' else 'apontar perda' end,
    'detalhe', jsonb_build_object('lotes', to_jsonb(v_lotes))));
  if v_acao = 'perda' then
    perform public.descartar_mistura(jsonb_build_object('lotes', to_jsonb(v_lotes), 'quantidade', v_q, 'motivo_codigo', p->>'motivo_codigo',
      'motivo_texto', p->>'motivo_texto', 'operador_id', p->>'operador_id', 'pin', p->>'pin'));
    return 'perda';
  end if;
  if not coalesce(v_prob, false) and v_data is not null and v_data >= public._hoje()
     and (v_prog is null or exists (select 1 from public.programacoes where id = v_prog and situacao = 'ativa' and finalizada_em is null)) then
    perform public._enviar_lotes(v_lotes, v_q);
    return 'enviado';
  end if;
  return 'na_pesagem';   -- dia que passou (ou programação fechada): espera a engenharia remarcar
end $$;
revoke execute on function public.resolver_diferenca_mistura(jsonb) from public, anon;
grant execute on function public.resolver_diferenca_mistura(jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- 11. RETIRADO: "Dividir" (a fila é da linha) e o texto da ordem por masseira
-- ---------------------------------------------------------------------
drop function if exists public.dividir_programacao(bigint, numeric, bigint);
drop function if exists public._texto_ordem_masseira(bigint, date);

insert into public.versao_banco (versao, descricao)
values ('2.49.0', 'Fila compartilhada por linha, paradas de masseira, massa de outra linha, diferença resolvida na pesagem, mudar o dia só engenharia, baixa dos pós nunca corrigida')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Cada masseira com uma linha só' as verificacao,
       case when not exists (select 1 from public.maceiras where cardinality(linhas) > 1)
             and exists (select 1 from pg_constraint where conname = 'maceiras_uma_linha') then 'OK' else 'ATENÇÃO' end as resultado
union all
select 'Programações abertas com linha (sem linha = coluna "Sem linha" do PCP)',
       case when count(*) filter (where linha_id is null) = 0 then 'OK (' || count(*) || ')'
            else 'OK, mas ' || count(*) filter (where linha_id is null) || ' sem linha: o PCP define' end
  from public.programacoes where situacao = 'ativa' and finalizada_em is null
union all
select 'Tabelas novas com regra de acesso (RLS)',
       case when (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                   where n.nspname = 'public' and c.relname in ('paradas_masseira','masseira_emprestimos') and c.relrowsecurity and c.relforcerowsecurity) = 2
             and not has_table_privilege('authenticated', 'public.paradas_masseira', 'insert')
             and not has_table_privilege('authenticated', 'public.masseira_emprestimos', 'update')
             and not has_table_privilege('anon', 'public.paradas_masseira', 'select') then 'OK' else 'ATENÇÃO' end
union all
select 'Paradas e empréstimos: só inclusão e fechamento (gatilhos)',
       case when (select count(*) from pg_trigger where tgname in ('so_fechamento','sem_truncate')
                   and tgrelid in ('public.paradas_masseira'::regclass, 'public.masseira_emprestimos'::regclass)) = 4 then 'OK' else 'ATENÇÃO' end
union all
select 'Campos reservados do Módulo de Manutenção',
       case when (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'paradas_masseira'
                   and column_name in ('chamado_id','status_manutencao','liberado_por','observacao_manutencao')) = 4 then 'OK' else 'ATENÇÃO' end
union all
select 'Masseira parada não inicia batelada; massa de outra linha só com empréstimo',
       case when pg_get_functiondef('public.iniciar_batelada(jsonb)'::regprocedure) like '%paradas_masseira%'
             and pg_get_functiondef('public.iniciar_batelada(jsonb)'::regprocedure) like '%masseira_emprestimos%' then 'OK' else 'ATENÇÃO' end
union all
select 'Mudar o dia das bases só pela engenharia',
       case when pg_get_functiondef('public.remarcar_mistura(jsonb)'::regprocedure) like '%_exigir(''programacao'')%' then 'OK' else 'ATENÇÃO' end
union all
select 'Baixa dos pós da pesagem nunca é corrigida (regra C)',
       case when pg_get_functiondef('public.corrigir_movimento(bigint,numeric,text,text)'::regprocedure) like '%o.producao_id is not null%' then 'OK' else 'ATENÇÃO' end
union all
select '"Dividir" retirado',
       case when to_regprocedure('public.dividir_programacao(bigint,numeric,bigint)') is null then 'OK' else 'ATENÇÃO' end
union all
select 'Funções novas protegidas (login + papel)',
       case when (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                   where n.nspname = 'public' and p.proname in ('abrir_parada_masseira','encerrar_parada_masseira','emprestar_massa','parar_emprestimo',
                     'resolver_diferenca_mistura','enviar_recado_producao','reordenar_programacao')
                     and p.prosecdef and not has_function_privilege('anon', p.oid, 'execute')) = 7 then 'OK' else 'ATENÇÃO' end
union all
select 'Funções internas fechadas para usuários',
       case when not has_function_privilege('authenticated', 'public._fechar_emprestimo(bigint,bigint,boolean)', 'execute')
             and not has_function_privilege('authenticated', 'public._texto_ordem_linha(bigint,date)', 'execute')
             and not has_function_privilege('authenticated', 'public._registro_so_fechamento()', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Novas cores: tempo máximo de inatividade na masseira (1 a 240, padrão 10)',
       case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'maceiras' and column_name = 'inatividade_max_min' and column_default like '10%')
             and exists (select 1 from pg_constraint where conname = 'maceiras_inatividade_faixa')
             and pg_get_functiondef('public.salvar_maceira(jsonb)'::regprocedure) like '%inatividade_max_min%' then 'OK' else 'ATENÇÃO' end
union all
select 'Novas cores: fluxo da produção diz quando cada base chegou',
       case when pg_get_function_result('public.fluxo_producao(date,date)'::regprocedure) like '%recebimentos jsonb%' then 'OK' else 'ATENÇÃO' end
union all
select 'Início do turno das masseiras = 00:00 (dono, 22/12/2026)',
       case when (select valor from public.parametros where chave = 'producao_inicio_turno') = '00:00' then 'OK (00:00)'
            else 'ATENÇÃO (' || coalesce((select valor from public.parametros where chave = 'producao_inicio_turno'), 'sem valor') || ')' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.49.0') then 'OK (2.49.0)' else 'ATENÇÃO' end;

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
