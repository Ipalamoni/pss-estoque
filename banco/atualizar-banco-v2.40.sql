-- =====================================================================
-- Artas · atualização do banco v2.40 · NOMES PRÓPRIOS (MARCAS) COM MAIÚSCULA · idempotente
-- Decisão do dono (02/12/2026): na regra dos nomes de cadastro (produtos, funções, locais, fichas: só a 1ª letra
-- maiúscula), os NOMES PRÓPRIOS das marcas ficam com maiúscula, como as siglas (PCP, PSS…). Lista inicial: as farinhas
-- Nordeste, Coamo, Anniela, Realta e Maria Inês. Marca nova entra na lista com uma atualização do banco.
-- Só muda a função nome_padrao (os nomes já gravados só mudam quando forem salvos de novo). Nenhum dado é apagado.
-- =====================================================================

CREATE OR REPLACE FUNCTION public.nome_padrao(t text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'pg_catalog', 'pg_temp'
AS $function$
declare
  s text; sg text;
begin
  if t is null then return null; end if;
  s := btrim(regexp_replace(t, '\s+', ' ', 'g'));
  if s = '' then return ''; end if;
  s := upper(left(s, 1)) || lower(substr(s, 2));
  foreach sg in array array['PCP', 'PSS', 'PVC', 'UHT', 'BOPP', 'PEAD', 'PEBD', 'CNPJ', 'CPF', 'LTDA', 'EPI'] loop
    s := regexp_replace(s, '\m' || sg || '\M', sg, 'gi');
  end loop;
  -- v2.40 (dono, 02/12/2026): NOMES PRÓPRIOS (marcas) ficam com a 1ª letra maiúscula: "Farinha Nordeste".
  -- Marca nova: acrescentar aqui (atualização do banco), a pedido do dono.
  foreach sg in array array['Nordeste', 'Coamo', 'Anniela', 'Realta', 'Maria', 'Inês'] loop
    s := regexp_replace(s, '\m' || sg || '\M', sg, 'gi');
  end loop;
  return s;
end $function$;

revoke execute on function public.nome_padrao(text) from public, anon, authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.40.0', 'Nomes próprios (marcas) com maiúscula na padronização dos nomes de cadastro')
on conflict (versao) do nothing;

-- ---------------------------------------------------------------------
-- CONFERÊNCIA (todas as linhas devem dizer OK)
-- ---------------------------------------------------------------------
select 'Marca com maiúscula' as verificacao,
       case when public.nome_padrao('FARINHA maria inês') = 'Farinha Maria Inês' and public.nome_padrao('farinha NORDESTE') = 'Farinha Nordeste'
             then 'OK' else 'ATENÇÃO: ' || public.nome_padrao('FARINHA maria inês') end as resultado
union all
select 'Regra antiga continua (resto minúsculo, siglas)',
       case when public.nome_padrao('CAIXA MASTER pss') = 'Caixa master PSS' then 'OK' else 'ATENÇÃO: ' || public.nome_padrao('CAIXA MASTER pss') end
union all
select 'Funções que alguém SEM LOGIN pode executar',
       case when count(*) = 0 then 'OK (nenhuma)' else 'ATENÇÃO: ' || string_agg(p.proname, ', ') end
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
   and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.40.0') then 'OK (2.40.0)' else 'ATENÇÃO' end;
