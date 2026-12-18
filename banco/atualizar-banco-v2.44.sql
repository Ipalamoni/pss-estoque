-- =====================================================================
-- ATUALIZAÇÃO DO BANCO v2.44 (17/12/2026) · REQUISIÇÃO: SÓ QUEM PEDIU CANCELA
-- Pedido do dono depois do teste: o almoxarifado (quem ATENDE) conseguia cancelar a requisição do PCP; e qualquer
-- pessoa com o papel de pedir conseguia cancelar a de outra pessoa.
-- Regra nova (cancelar_requisicao):
--   • só QUEM FEZ a requisição (solicitante) cancela; o administrador também (emergência: pessoa saiu, erro).
--     O almoxarifado NÃO cancela: se não puder atender, a requisição fica pendente.
--   • "Cancelar" só se NADA foi separado nem enviado.
--   • "Encerrar o que falta" (já chegou uma parte) só se NÃO houver separação/envio em andamento.
-- Continua igual: a separação (antes de enviar) e o envio (antes de receber) são desfeitos por quem atende, em
-- Transferências (cancelar_transferencia); depois de recebida, nada muda.
-- Idempotente; conferência no fim.
-- =====================================================================

create or replace function public.cancelar_requisicao(p_id bigint, p_motivo text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare r public.requisicoes;
begin
  if not public.usuario_ativo() then raise exception 'Usuário inativo.' using errcode = '42501'; end if;
  select * into r from public.requisicoes where id = p_id for update;
  if not found then raise exception 'Requisição não encontrada.'; end if;
  if not (r.solicitante_id = auth.uid() or 'admin' = any(public.meus_papeis())) then
    raise exception 'Só quem fez a requisição pode cancelar.' using errcode = '42501';
  end if;
  if nullif(btrim(coalesce(p_motivo,'')), '') is null then raise exception 'Informe o motivo.'; end if;
  if length(btrim(p_motivo)) > 300 then raise exception 'Motivo muito longo (até 300 letras).'; end if;
  if r.situacao in ('atendida','encerrada','cancelada') then raise exception 'Esta requisição já está %.', r.situacao; end if;
  if exists (select 1 from public.transferencias where requisicao_id = p_id and situacao in ('separada','enviada')) then
    raise exception 'O almoxarifado já separou ou enviou material desta requisição. Espere chegar (ou o almoxarifado desfazer o envio) para cancelar o que falta.';
  end if;
  if exists (select 1 from public.requisicao_itens where requisicao_id = p_id and atendido > 0) then
    -- já chegou uma parte: encerra o que falta
    update public.requisicoes set situacao = 'encerrada', encerrada_em = now(), encerrada_por = auth.uid(), encerrada_motivo = btrim(p_motivo) where id = p_id;
  else
    update public.requisicoes set situacao = 'cancelada', encerrada_em = now(), encerrada_por = auth.uid(), encerrada_motivo = btrim(p_motivo) where id = p_id;
  end if;
end $$;
revoke execute on function public.cancelar_requisicao(bigint, text) from public, anon;
grant execute on function public.cancelar_requisicao(bigint, text) to authenticated;

insert into public.versao_banco (versao, descricao)
values ('2.44.0', 'Requisição: só quem pediu (ou o administrador) cancela; nunca com separação/envio em andamento')
on conflict (versao) do nothing;

-- CONFERÊNCIA
select 'Cancelar requisição: só quem pediu ou admin' as item,
       case when pg_get_functiondef('public.cancelar_requisicao(bigint,text)'::regprocedure) like '%solicitante_id = auth.uid()%'
             and pg_get_functiondef('public.cancelar_requisicao(bigint,text)'::regprocedure) not like '%_opera_local%' then 'OK' else 'ATENÇÃO' end as situacao
union all
select 'Cancelar requisição: bloqueia com separação/envio em andamento',
       case when pg_get_functiondef('public.cancelar_requisicao(bigint,text)'::regprocedure) like '%situacao in (''separada'',''enviada'')%' then 'OK' else 'ATENÇÃO' end
union all
select 'Cancelar requisição: fechada para quem não tem login',
       case when not has_function_privilege('anon', 'public.cancelar_requisicao(bigint,text)', 'execute')
             and has_function_privilege('authenticated', 'public.cancelar_requisicao(bigint,text)', 'execute') then 'OK' else 'ATENÇÃO' end
union all
select 'Versão do banco', case when exists (select 1 from public.versao_banco where versao = '2.44.0') then 'OK (2.44.0)' else 'ATENÇÃO' end;
