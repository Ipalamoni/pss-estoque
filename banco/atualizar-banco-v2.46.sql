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
