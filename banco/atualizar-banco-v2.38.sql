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
