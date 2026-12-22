-- =====================================================================
-- Artas · ZERAR A BASE DE TESTES = VOLTAR AO PONTO DE PARTIDA DAS DEMONSTRAÇÕES (CLAUDE.md › LIMPEZA)
-- Uso: o Claude roda este arquivo inteiro pela Management API quando o dono pedir ("volta como estava antes",
-- "zerar a base de testes"). Sem dados nem nomes: o ponto de partida e os usuários protegidos ficam no próprio banco
-- (schema demo_base, fora da API do site: demo_base.estoque/produtos/movimentos_base/inventarios_base/info).
-- Apaga o operacional feito depois do ponto de partida (lançamentos de estoque, programações, pesagens, bateladas,
-- transferências, requisições, recebimentos, inventários, avisos da produção e, desde a v2.43, as bases pesadas
-- `misturas_lotes` e o Diário da produção `producao_diario`; desde a v2.49, as paradas de masseira `paradas_masseira` e
-- as massas de outra linha `masseira_emprestimos`) e recoloca saldos e custos do ponto de
-- partida (schema demo_base). NUNCA mexe em: cadastros, usuários, padeiros, pedidos de compra, frota, ERP, auditoria.
-- PARA sem apagar nada se houver registro de usuário PROTEGIDO (demo_base.info › usuarios_protegidos). Cópia de tudo em backup_demo_<data>.
-- v2.47 (dono, 17/12/2026): as EMBALAGENS viraram dado real (planilha de 16/12): a limpeza NÃO mexe nelas (saldos, lançamentos,
-- requisições e transferências que tenham embalagem ficam). Só a matéria-prima e o resto voltam ao ponto de partida.
-- 22/12/2026 (dono): também ficam os PRODUTOS REAIS listados no banco (demo_base.info › produtos_reais, códigos separados
-- por vírgula; hoje as 4 matérias-primas do PCP: Sunset, Gergelim branco, Gergelim preto, Fubá), igual às embalagens.
-- =====================================================================
begin;
-- produtos que a limpeza NUNCA toca: embalagens (v2.47) + produtos reais da lista do banco (22/12/2026)
create temp table _fica_emb on commit drop as select id from public.produtos where categoria = 'embalagem'
   or codigo = any(string_to_array(replace(coalesce((select valor from demo_base.info where chave = 'produtos_reais'), ''), ' ', ''), ','));
do $$
declare iv uuid[] := string_to_array((select valor from demo_base.info where chave = 'usuarios_protegidos'), ',')::uuid[]; n int; bk text := 'backup_demo_' || to_char(now() at time zone 'America/Sao_Paulo', 'YYYYMMDD_HH24MI');
begin
  if to_regclass('demo_base.estoque') is null then raise exception 'PARE: ponto de partida (demo_base) não existe.'; end if;
  if iv is null then raise exception 'PARE: lista de usuários protegidos (demo_base.info) não existe.'; end if;
  select (select count(*) from public.movimentos where id not in (select id from demo_base.movimentos_base) and usuario_id = any(iv)
            and produto_id not in (select id from _fica_emb))
       + (select count(*) from public.programacoes where criado_por = any(iv))
       + (select count(*) from public.producoes where usuario_id = any(iv))
       + (select count(*) from public.bateladas where usuario_id = any(iv))
       + (select count(*) from public.transferencias t where (t.enviado_por = any(iv) or t.recebido_por = any(iv))
            and not exists (select 1 from public.transferencia_itens i join public.produtos p on p.id = i.produto_id where i.transferencia_id = t.id and p.id in (select id from _fica_emb)))
       + (select count(*) from public.requisicoes r where r.solicitante_id = any(iv)
            and not exists (select 1 from public.requisicao_itens i join public.produtos p on p.id = i.produto_id where i.requisicao_id = r.id and p.id in (select id from _fica_emb)))
       + (select count(*) from public.recebimentos r where (r.usuario_id = any(iv) or r.ciente_por = any(iv)
            or r.pedido_id in (select id from public.pedidos where comprador_id = any(iv)))
            and not exists (select 1 from public.movimentos m join public.produtos p on p.id = m.produto_id where m.recebimento_id = r.id and p.id in (select id from _fica_emb)))
       + (select count(*) from public.inventarios where id not in (select id from demo_base.inventarios_base) and usuario_id = any(iv))
       + (select count(*) from public.avisos_producao where criado_por = any(iv))
       + (select count(*) from public.producao_diario where usuario_id = any(iv))
    into n;
  if to_regclass('public.paradas_masseira') is not null then   -- v2.49
    execute 'select (select count(*) from public.paradas_masseira where aberta_por = any($1) or fechada_por = any($1))
                  + (select count(*) from public.masseira_emprestimos where aberto_por = any($1) or fechado_por = any($1)) + $2' into n using iv, n;
  end if;
  if n > 0 then raise exception 'PARE: % registro(s) de usuário protegido no que seria apagado. Nada foi apagado.', n; end if;

  -- cópia de segurança (para desfazer)
  execute format('create schema %I', bk);
  execute format('revoke all on schema %I from public, anon, authenticated', bk);
  execute format('create table %I.movimentos as select * from public.movimentos where id not in (select id from demo_base.movimentos_base)', bk);
  execute format('create table %I.inventario_itens as select * from public.inventario_itens where inventario_id not in (select id from demo_base.inventarios_base)', bk);
  execute format('create table %I.inventarios as select * from public.inventarios where id not in (select id from demo_base.inventarios_base)', bk);
  execute format('create table %I.producao_diario as select * from public.producao_diario', bk);
  execute format('create table %I.misturas_lotes as select * from public.misturas_lotes', bk);
  execute format('create table %I.batelada_custos as select * from public.batelada_custos', bk);
  execute format('create table %I.correcoes_producao as select * from public.correcoes_producao', bk);
  execute format('create table %I.bateladas as select * from public.bateladas', bk);
  if to_regclass('public.paradas_masseira') is not null then   -- v2.49
    execute format('create table %I.paradas_masseira as select * from public.paradas_masseira', bk);
    execute format('create table %I.masseira_emprestimos as select * from public.masseira_emprestimos', bk);
  end if;
  execute format('create table %I.producoes as select * from public.producoes', bk);
  execute format('create table %I.avisos_producao as select * from public.avisos_producao', bk);
  execute format('create table %I.transferencia_itens as select * from public.transferencia_itens', bk);
  execute format('create table %I.transferencias as select * from public.transferencias', bk);
  execute format('create table %I.requisicao_itens as select * from public.requisicao_itens', bk);
  execute format('create table %I.requisicoes as select * from public.requisicoes', bk);
  execute format('create table %I.recebimentos as select * from public.recebimentos', bk);
  execute format('create table %I.programacoes as select * from public.programacoes', bk);
  execute format('create table %I.estoque_local as select * from public.estoque_local', bk);
  execute format('create table %I.produtos_saldo as select id, saldo, custo_medio from public.produtos', bk);

  insert into public.auditoria (data_hora, usuario_id, tabela, registro_id, acao, depois)
  values (now(), null, 'varias', bk, 'LIMPEZA DOS TESTES', jsonb_build_object(
    'o_que', 'Voltar ao ponto de partida das demonstrações (carga 29/11 + ajuste das farinhas 30/11), a pedido do dono',
    'copia_em', bk,
    'movimentos', (select count(*) from public.movimentos where id not in (select id from demo_base.movimentos_base)),
    'programacoes', (select count(*) from public.programacoes), 'producoes', (select count(*) from public.producoes),
    'bateladas', (select count(*) from public.bateladas), 'transferencias', (select count(*) from public.transferencias),
    'requisicoes', (select count(*) from public.requisicoes), 'recebimentos', (select count(*) from public.recebimentos),
    'avisos_producao', (select count(*) from public.avisos_producao),
    'bases', (select count(*) from public.misturas_lotes), 'diario', (select count(*) from public.producao_diario)));
end $$;

-- apagar (proteções desligadas só dentro desta transação)
set local session_replication_role = replica;
-- v2.47: embalagens ficam (o que tem embalagem não é apagado); 22/12/2026: e os produtos reais (_fica_emb, no começo)
create temp table _fica_transf on commit drop as select distinct transferencia_id id from public.transferencia_itens where produto_id in (select id from _fica_emb);
create temp table _fica_rec on commit drop as select distinct recebimento_id id from public.movimentos where recebimento_id is not null and produto_id in (select id from _fica_emb);
create temp table _fica_req on commit drop as select distinct requisicao_id id from public.requisicao_itens where produto_id in (select id from _fica_emb);
delete from public.movimentos where id not in (select id from demo_base.movimentos_base) and produto_id not in (select id from _fica_emb);
delete from public.inventario_itens where inventario_id not in (select id from demo_base.inventarios_base);
delete from public.inventarios where id not in (select id from demo_base.inventarios_base);
delete from public.producao_diario where true;     -- v2.43 (só inclusão: liberado aqui pela proteção desligada)
delete from public.misturas_lotes where true;      -- v2.43 (bases pesadas; apontam para pesagens, programações e transferências)
delete from public.batelada_custos where true;
delete from public.correcoes_producao where true;
delete from public.bateladas where true;
do $$ begin
  if to_regclass('public.paradas_masseira') is not null then   -- v2.49 (só inclusão: liberado aqui pela proteção desligada)
    delete from public.masseira_emprestimos where true;
    delete from public.paradas_masseira where true;
  end if;
end $$;
delete from public.producoes where true;
delete from public.avisos_producao where true;
delete from public.transferencia_itens where transferencia_id not in (select id from _fica_transf);
delete from public.transferencias where id not in (select id from _fica_transf);
delete from public.requisicao_itens where requisicao_id not in (select id from _fica_req);
delete from public.requisicoes where id not in (select id from _fica_req);
delete from public.recebimentos where id not in (select id from _fica_rec);
delete from public.programacoes where true;

-- recolocar saldos e custos do ponto de partida
update public.estoque_local e set disponivel = coalesce(b.disponivel, 0), separado = 0, qtd2_disponivel = 0, qtd2_separado = 0
  from public.estoque_local e2 left join demo_base.estoque b on b.produto_id = e2.produto_id and b.local_id = e2.local_id
 where e.produto_id = e2.produto_id and e.local_id = e2.local_id and e.produto_id not in (select id from _fica_emb);
insert into public.estoque_local (produto_id, local_id, disponivel)
select b.produto_id, b.local_id, b.disponivel from demo_base.estoque b
 where not exists (select 1 from public.estoque_local e where e.produto_id = b.produto_id and e.local_id = b.local_id);
update public.produtos p set saldo = coalesce(b.saldo, 0), custo_medio = coalesce(b.custo_medio, p.custo_medio)
  from public.produtos p2 left join demo_base.produtos b on b.id = p2.id
 where p.id = p2.id and p.id not in (select id from _fica_emb);
set local session_replication_role = origin;
commit;

-- CONFERÊNCIA (todas as linhas devem dizer OK)
select 'Saldos por local iguais ao ponto de partida' as verificacao,
       case when count(*) = 0 then 'OK' else 'ATENÇÃO: ' || count(*) || ' diferença(s)' end as resultado
  from public.estoque_local e full join demo_base.estoque b on b.produto_id = e.produto_id and b.local_id = e.local_id
 where coalesce(e.produto_id, b.produto_id) not in (select id from public.produtos where categoria = 'embalagem' or codigo = any(string_to_array(replace(coalesce((select valor from demo_base.info where chave = 'produtos_reais'), ''), ' ', ''), ',')))
   and (abs(coalesce(e.disponivel, 0) - coalesce(b.disponivel, 0)) > 0.0001 or coalesce(e.separado, 0) <> 0)
union all
select 'Saldo de cada produto = soma dos locais',
       case when count(*) = 0 then 'OK' else 'ATENÇÃO: ' || count(*) end
  from public.produtos p where abs(p.saldo - coalesce((select sum(disponivel + separado) from public.estoque_local e where e.produto_id = p.id), 0)) > 0.0001
union all
select 'Só ficaram os lançamentos do ponto de partida (fora as embalagens e os produtos reais)',
       case when not exists (select 1 from public.movimentos m where m.id not in (select id from demo_base.movimentos_base)
                               and m.produto_id not in (select id from public.produtos where categoria = 'embalagem' or codigo = any(string_to_array(replace(coalesce((select valor from demo_base.info where chave = 'produtos_reais'), ''), ' ', ''), ','))))
            then 'OK' else 'ATENÇÃO: ' || (select count(*) from public.movimentos m where m.id not in (select id from demo_base.movimentos_base)
                               and m.produto_id not in (select id from public.produtos where categoria = 'embalagem' or codigo = any(string_to_array(replace(coalesce((select valor from demo_base.info where chave = 'produtos_reais'), ''), ' ', ''), ',')))) || ' lançamento(s) de teste ficaram' end
union all
select 'Produção (inclusive bases e Diário), transferências (fora as de embalagem) e recebimentos zerados',
       case when (select count(*) from public.programacoes) + (select count(*) from public.producoes) + (select count(*) from public.bateladas)
               + (select count(*) from public.transferencias t where not exists (select 1 from public.transferencia_itens i join public.produtos p on p.id = i.produto_id where i.transferencia_id = t.id and p.id in (select id from public.produtos where categoria = 'embalagem' or codigo = any(string_to_array(replace(coalesce((select valor from demo_base.info where chave = 'produtos_reais'), ''), ' ', ''), ',')))))
               + (select count(*) from public.recebimentos r where not exists (select 1 from public.movimentos m join public.produtos p on p.id = m.produto_id where m.recebimento_id = r.id and p.id in (select id from public.produtos where categoria = 'embalagem' or codigo = any(string_to_array(replace(coalesce((select valor from demo_base.info where chave = 'produtos_reais'), ''), ' ', ''), ',')))))
               + (select count(*) from public.avisos_producao) + (select count(*) from public.misturas_lotes)
               + (select count(*) from public.producao_diario)
               + case when to_regclass('public.paradas_masseira') is null then 0 else (xpath('/row/n/text()', query_to_xml('select count(*) n from public.paradas_masseira', false, true, '')))[1]::text::int end
               + case when to_regclass('public.masseira_emprestimos') is null then 0 else (xpath('/row/n/text()', query_to_xml('select count(*) n from public.masseira_emprestimos', false, true, '')))[1]::text::int end
               = 0 then 'OK' else 'ATENÇÃO' end;
