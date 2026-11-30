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
