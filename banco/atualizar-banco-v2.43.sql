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
    if l.situacao <> 'pesagem' then raise exception 'Estes baldes não estão mais na pesagem (atualize a tela).'; end if;
    if l.data_producao is null then raise exception 'Baldes "Sem programação" não podem ser enviados: use-os numa programação primeiro.'; end if;
    if l.com_problema then raise exception 'Mistura devolvida com problema não pode ser enviada: descarte.'; end if;
    if v_n = 0 then v_prog := l.programacao_id; v_data := l.data_producao; v_ficha := l.ficha_id; v_mis := l.produto_id;
    elsif l.programacao_id is distinct from v_prog or l.data_producao <> v_data or l.ficha_id <> v_ficha then
      raise exception 'Envie uma programação por vez.';
    end if;
    v_n := v_n + 1; v_total := v_total + l.quantidade;
  end loop;
  if v_n = 0 then raise exception 'Nenhum balde para enviar.'; end if;
  if coalesce(p_qtd, 0) <= 0 then raise exception 'Informe quantos baldes vão.'; end if;
  if p_qtd > v_total + 0.00005 then raise exception 'Só há % baldes aqui.', public._fmt(v_total); end if;
  if v_data < public._hoje() then
    raise exception 'Estes baldes eram para %, que já passou: remarque para hoje (ou outro dia) antes de enviar.', to_char(v_data, 'DD/MM');
  end if;
  if v_prog is not null and exists (select 1 from public.programacoes where id = v_prog and (situacao <> 'ativa' or finalizada_em is not null)) then
    raise exception 'A programação destes baldes foi cancelada ou finalizada.';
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
  if t.situacao = 'recebida' then raise exception 'Estes baldes já foram recebidos na masseira: só voltam pela devolução.'; end if;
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
    raise exception 'Este envio não é de baldes da pesagem (ou já foi recebido).';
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
      perform public._avisar_engenharia('divergencia', format('%s: enviados %s, recebidos %s baldes (%s → %s). %s',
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
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantos baldes vai usar.'; end if;
  select coalesce(sum(quantidade), 0) into v_disp from public.misturas_lotes
   where situacao = 'pesagem' and programacao_id is null and data_producao is null and not com_problema and ficha_id = v_prog.ficha_id;
  v_falta := greatest(v_prog.quantidade - public._pesado_prog(v_prog.id), 0);
  -- segurança alimentar (revisão dos prints): balde que voltou COM PROBLEMA nunca é reaproveitado
  if p ? 'lotes' and exists (select 1 from public.misturas_lotes where id in (select (jsonb_array_elements_text(p->'lotes'))::bigint) and com_problema) then
    raise exception 'Balde devolvido com problema não pode ser usado: descarte.';
  end if;
  if v_disp <= 0.00005 and exists (select 1 from public.misturas_lotes where situacao = 'pesagem' and programacao_id is null and com_problema and ficha_id = v_prog.ficha_id) then
    raise exception 'Os baldes desta massa voltaram com problema e não podem ser usados: descarte.';
  end if;
  if v_q > v_disp + 0.00005 then raise exception 'Só há % baldes desta massa sem programação.', public._fmt(v_disp); end if;
  if v_q > v_falta + 0.00005 then raise exception 'Esta programação só precisa de mais % baldes.', public._fmt(v_falta); end if;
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
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantos baldes.'; end if;
  if jsonb_typeof(coalesce(p->'lotes', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'lotes') > 200 then raise exception 'Lista inválida.'; end if;
  select array_agg((x)::bigint) into v_lotes from jsonb_array_elements_text(p->'lotes') x;
  for l in select * from public.misturas_lotes where id = any(v_lotes) order by pesado_em, id for update loop
    if l.situacao not in ('pesagem','agendado') then raise exception 'Só dá para remarcar baldes na pesagem ou agendados (não recebidos).'; end if;
    if l.programacao_id is null then raise exception 'Baldes sem programação: use "Usar" na programação de destino.'; end if;
    if v_n = 0 then v_prog := l.programacao_id; v_data_ant := l.data_producao;
    elsif l.programacao_id <> v_prog then raise exception 'Remarque uma programação por vez.'; end if;
    v_n := v_n + 1; v_total := v_total + l.quantidade;
    if l.situacao = 'agendado' and not (l.transferencia_id = any(v_ts)) then v_ts := v_ts || l.transferencia_id; end if;
  end loop;
  if v_n = 0 then raise exception 'Nenhum balde escolhido.'; end if;
  if v_q > v_total + 0.00005 then raise exception 'Só há % baldes aqui.', public._fmt(v_total); end if;
  select * into v_orig from public.programacoes where id = v_prog for update;
  select * into v_dest from public.programacoes where id = (p->>'destino_id')::bigint for update;
  if not found or v_dest.situacao <> 'ativa' or v_dest.finalizada_em is not null then
    raise exception 'Escolha a programação de destino (programe a massa na nova data antes, se ainda não houver).';
  end if;
  if v_dest.id = v_orig.id then raise exception 'Escolha outra data.'; end if;
  if v_dest.ficha_id <> v_orig.ficha_id then raise exception 'A programação de destino precisa ser da mesma massa.'; end if;
  if v_dest.data < public._hoje() then raise exception 'Não dá para remarcar para um dia que já passou.'; end if;
  v_falta := greatest(v_dest.quantidade - public._pesado_prog(v_dest.id), 0);
  if v_q > v_falta + 0.00005 then raise exception 'A programação de % só precisa de mais % baldes.', to_char(v_dest.data, 'DD/MM'), public._fmt(v_falta); end if;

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
    case when v_dest.data < v_orig.data then 'Antecipado' else 'Remarcado' end || case when v_q = 1 then '' else 's' end,
    public._fmt(v_q), case when v_q = 1 then 'balde' else 'baldes' end,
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
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantos baldes vai devolver.'; end if;
  v_sobra := public._sobra_prog(v_prog.id);
  if v_q > v_sobra + 0.00005 then raise exception 'Só sobraram % baldes desta massa aqui.', public._fmt(v_sobra); end if;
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
  if coalesce(v_q, 0) <= 0 then raise exception 'Informe quantos baldes vai descartar.'; end if;
  if jsonb_typeof(coalesce(p->'lotes', 'null'::jsonb)) <> 'array' or jsonb_array_length(p->'lotes') > 200 then raise exception 'Lista inválida.'; end if;
  select array_agg((x)::bigint) into v_lotes from jsonb_array_elements_text(p->'lotes') x;
  for l in select * from public.misturas_lotes where id = any(v_lotes) for update loop
    if l.situacao <> 'pesagem' then raise exception 'Só dá para descartar mistura que está na Pesagem.'; end if;
    if v_n = 0 then v_ficha := l.ficha_id; v_mis := l.produto_id; v_prog := l.programacao_id;
    elsif l.ficha_id <> v_ficha then raise exception 'Descarte uma massa por vez.'; end if;
    v_n := v_n + 1; v_total := v_total + l.quantidade;
  end loop;
  if v_n = 0 then raise exception 'Nenhum balde escolhido.'; end if;
  if v_q > v_total + 0.00005 then raise exception 'Só há % baldes aqui.', public._fmt(v_total); end if;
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
    case when v_q = 1 then 'Descartado' else 'Descartados' end, public._fmt(v_q), case when v_q = 1 then 'balde' else 'baldes' end, (select nome from public.fichas_tecnicas where id = v_ficha), v_txt), v_prog);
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
select 'Balde devolvido com problema nunca é reaproveitado',
       case when pg_get_functiondef('public.usar_mistura(jsonb)'::regprocedure) like '%not com_problema%'
             and pg_get_functiondef('public.usar_mistura(jsonb)'::regprocedure) like '%com problema não pode ser usado%' then 'OK' else 'ATENÇÃO' end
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
