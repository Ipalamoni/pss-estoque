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
