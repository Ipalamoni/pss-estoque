-- =====================================================================
-- Artas · atualização do banco v2.47 (17/12/2026) · embalagens reais
-- 1) Nomes: sigla "EP" (embalagem de produto) sempre maiúscula e as marcas das embalagens com a 1ª letra maiúscula
--    (Prado, Gold Boys, Delamare, Chechel, Zelena, Schmidt, Guarany, Fornoya, Craft Bun, Suave Sabor, Amarelinha).
-- 2) Custo: produto com custo R$ 0 pega o preço da 1ª compra (não faz média com o zero).
-- 3) Parâmetro usar_minimo = calculado: usa o mínimo informado até ter 30 dias de consumo; depois, o calculado.
-- Idempotente. Conferência no fim.
-- =====================================================================
create or replace function public.nome_padrao(t text)
 returns text language plpgsql immutable set search_path to 'pg_catalog', 'pg_temp'
as $function$
declare
  s text; sg text;
begin
  if t is null then return null; end if;
  s := btrim(regexp_replace(t, '\s+', ' ', 'g'));
  if s = '' then return ''; end if;
  s := upper(left(s, 1)) || lower(substr(s, 2));
  foreach sg in array array['PCP', 'PSS', 'PVC', 'UHT', 'BOPP', 'PEAD', 'PEBD', 'CNPJ', 'CPF', 'LTDA', 'EPI', 'EP'] loop
    s := regexp_replace(s, '\m' || sg || '\M', sg, 'gi');
  end loop;
  -- v2.47: "EP" é prefixo (embalagem de produto): o nome do produto depois dele também começa com maiúscula
  if s ~ '^EP ' then s := 'EP ' || upper(substr(s, 4, 1)) || substr(s, 5); end if;
  -- v2.40 (dono, 02/12/2026): NOMES PRÓPRIOS (marcas) ficam com a 1ª letra maiúscula: "Farinha Nordeste".
  -- v2.47: marcas das embalagens. Marca nova: acrescentar aqui (atualização do banco), a pedido do dono.
  foreach sg in array array['Nordeste', 'Coamo', 'Anniela', 'Realta', 'Maria', 'Inês',
                            'Prado', 'Gold Boys', 'Delamare', 'Chechel', 'Zelena', 'Schmidt', 'Guarany', 'Fornoya',
                            'Craft Bun', 'Suave Sabor', 'Amarelinha'] loop
    s := regexp_replace(s, '\m' || replace(sg, ' ', '\s+') || '\M', sg, 'gi');
  end loop;
  return s;
end $function$;

CREATE OR REPLACE FUNCTION public._movimentar(p_produto bigint, p_tipo text, p_qtd numeric, p_custo numeric, p_extra jsonb DEFAULT '{}'::jsonb)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v public.produtos;
  v_custo_mov numeric;
  v_novo_medio numeric;
  v_base numeric;
  v_id bigint;
  v_local bigint;
  v_q2 numeric := (p_extra->>'qtd2')::numeric;
  e public.estoque_local;
begin
  if p_qtd is null or p_qtd = 0 then
    raise exception 'Quantidade zerada não gera movimento.';
  end if;
  select * into v from public.produtos where id = p_produto for update;
  if not found then raise exception 'Produto % não encontrado.', p_produto; end if;
  if not v.controla_estoque then return null; end if;   -- produto sem controle de estoque: não movimenta
  v_local := coalesce((p_extra->>'local_id')::bigint, v.local_padrao_id, public._local_tipo('almoxarifado'));

  insert into public.estoque_local (produto_id, local_id) values (p_produto, v_local) on conflict do nothing;
  select * into e from public.estoque_local where produto_id = p_produto and local_id = v_local for update;

  if coalesce(public._param('permitir_saldo_negativo'), 'sim') = 'nao' and p_qtd < 0
     and (v.saldo + p_qtd < 0 or e.disponivel + p_qtd < 0) then
    raise exception 'Saldo insuficiente de % (%) em %: disponível % %, saída de % %.',
      v.codigo, v.descricao, public._nome_local(v_local), round(e.disponivel, 3), v.unidade_estoque, round(-p_qtd, 3), v.unidade_estoque;
  end if;

  v_novo_medio := v.custo_medio;
  if p_custo is not null and p_custo >= 0 then
    v_custo_mov := p_custo;
    v_base := greatest(v.saldo, 0);
    if v_base + p_qtd > 0 then
      v_novo_medio := (v_base * v.custo_medio + p_qtd * p_custo) / (v_base + p_qtd);
    end if;
    -- v2.47 (dono, 17/12/2026): produto SEM CUSTO (R$ 0, ex.: embalagem implantada sem preço) pega o preço da 1ª compra
    -- como custo, sem fazer média com o zero
    if v_novo_medio < 0 or (v.saldo <= 0 and p_qtd > 0) or (coalesce(v.custo_medio, 0) = 0 and p_qtd > 0 and p_custo > 0) then
      v_novo_medio := case when p_qtd > 0 then p_custo else v.custo_medio end;
    end if;
  else
    v_custo_mov := v.custo_medio;
  end if;

  update public.produtos
     set saldo = saldo + p_qtd, custo_medio = round(v_novo_medio, 6)
   where id = p_produto;

  -- 2ª medida (bobinas): entra/sai junto; se zerou o kg, zera as bobinas também
  if v_q2 is null and v.unidade2 is not null and p_qtd < 0 and e.qtd2_disponivel > 0 and e.disponivel > 0 then
    v_q2 := -round(e.qtd2_disponivel * least(-p_qtd / e.disponivel, 1), 4);
  end if;
  update public.estoque_local
     set disponivel = disponivel + p_qtd,
         qtd2_disponivel = case when disponivel + p_qtd <= 0.0001 and p_qtd < 0 then 0
                                else greatest(qtd2_disponivel + coalesce(v_q2, 0), 0) end
   where produto_id = p_produto and local_id = v_local;

  insert into public.movimentos (produto_id, tipo, quantidade, qtd_informada, unidade_informada,
      custo_unitario, valor, saldo_apos, motivo, observacao, destino, usuario_id,
      recebimento_id, pedido_item_id, producao_id, inventario_id, corrige_id,
      local_id, qtd_local, disp_delta, sep_delta, saldo_local_apos, qtd2,
      transferencia_id, batelada_id, requisicao_id, programacao_id, operador_id, etapa)
  values (p_produto, p_tipo, p_qtd,
      (p_extra->>'qtd_informada')::numeric, p_extra->>'unidade_informada',
      round(v_custo_mov, 6), round(p_qtd * v_custo_mov, 2), v.saldo + p_qtd,
      public._texto(p_extra, 'motivo'), public._texto(p_extra, 'observacao'),
      public._texto(p_extra, 'destino'), auth.uid(),
      (p_extra->>'recebimento_id')::bigint, (p_extra->>'pedido_item_id')::bigint,
      (p_extra->>'producao_id')::bigint, (p_extra->>'inventario_id')::bigint,
      (p_extra->>'corrige_id')::bigint,
      v_local, p_qtd, p_qtd, 0, e.disponivel + e.separado + p_qtd, v_q2,
      (p_extra->>'transferencia_id')::bigint, (p_extra->>'batelada_id')::bigint,
      (p_extra->>'requisicao_id')::bigint, (p_extra->>'programacao_id')::bigint,
      (p_extra->>'operador_id')::bigint, public._texto(p_extra, 'etapa'))
  returning id into v_id;
  return v_id;
end $function$;

revoke execute on function public._movimentar(bigint, text, numeric, numeric, jsonb) from public, anon, authenticated;

update public.parametros set valor = 'calculado' where chave = 'usar_minimo' and valor is distinct from 'calculado';

insert into public.versao_banco (versao, descricao)
select '2.47.0', 'Embalagens reais: sigla EP e marcas nos nomes; custo pela 1ª compra quando o custo é zero; mínimo calculado após 30 dias'
 where not exists (select 1 from public.versao_banco where versao = '2.47.0');

-- CONFERÊNCIA (todas as linhas devem dizer OK)
select 'Nome com EP e marca' as verificacao,
       case when public.nome_padrao('EP PÃO FORMA TRAD GOLD BOYS 400 GR') = 'EP Pão forma trad Gold Boys 400 gr' then 'OK' else 'ATENÇÃO: ' || public.nome_padrao('EP PÃO FORMA TRAD GOLD BOYS 400 GR') end as resultado
union all
select 'EP não mexe em palavras (ex.: "epa")', case when public.nome_padrao('CAIXA EPA') = 'Caixa epa' then 'OK' else 'ATENÇÃO' end
union all
select 'Custo pela 1ª compra no _movimentar', case when pg_get_functiondef('public._movimentar(bigint,text,numeric,numeric,jsonb)'::regprocedure) like '%coalesce(v.custo_medio, 0) = 0 and p_qtd > 0 and p_custo > 0%' then 'OK' else 'ATENÇÃO' end
union all
select '_movimentar fechado para o site', case when not has_function_privilege('authenticated', 'public._movimentar(bigint,text,numeric,numeric,jsonb)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'usar_minimo = calculado', case when (select valor from public.parametros where chave = 'usar_minimo') = 'calculado' then 'OK' else 'ATENÇÃO' end
union all
select 'Versão 2.47.0 registrada', case when exists (select 1 from public.versao_banco where versao = '2.47.0') then 'OK' else 'ATENÇÃO' end;
