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
