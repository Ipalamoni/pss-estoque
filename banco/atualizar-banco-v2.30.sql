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
