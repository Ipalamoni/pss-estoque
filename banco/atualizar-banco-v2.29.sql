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
