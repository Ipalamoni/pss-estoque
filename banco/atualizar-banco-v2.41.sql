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
