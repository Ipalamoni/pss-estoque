// =====================================================================
// SÓ NO MODO DEMONSTRAÇÃO (dados fictícios no navegador): monta, de uma vez, uma masseira em cada estado das
// NOVAS CORES (decisão do chat, 21/12/2026), para conferir a tela Produção Masseiras e o Painel de Produção.
// Este arquivo só é carregado quando o app está em modo demonstração (botão na tela Produção Masseiras) e só fala com
// o banco de demonstração do navegador (apiDemo.cenarioDemo). No site oficial ele nunca roda.
//
//  Pão de forma 1 ......... verde    · batendo no tempo (12 min)
//  Pão de forma 2 ......... vermelho · batendo há muito tempo (1h15 · Finalize)
//  Hot e bisnaguinha 1 .... vermelho · inativa há muito tempo (base na fila, livre há mais de 1 h · Inicie)
//  Hot e bisnaguinha 2 .... azul     · livre (acabou uma batelada há 4 min)
//  Hambúrguer 1 ........... amarelo  · parada para manutenção
//  Hambúrguer 2 ........... amarelo  · parada sem carrinho ou forma
//  Hambúrguer 3 ........... cinza    · base chegando · receba (a pesagem enviou 2 bases)
//  Hot dog 1 .............. cinza    · aguardando pesagem (programado, nada pesado)
//  Pão de leite 1 ......... cinza    · aguardando programação (nada programado)
// As três últimas masseiras são criadas pelo botão (só na demonstração). Na demonstração o turno começa 00:00.
// =====================================================================
const prog = (ficha, qual = 'min') => `(select ${qual}(id) from public.programacoes where data = current_date and situacao = 'ativa' and ficha_id = ${ficha})`;
const mac = (nome) => `(select id from public.maceiras where nome = '${nome}')`;
const op = (id) => `'operador_id', ${id}, 'pin', '123456'`;
const abertaDe = (nome) => `(select max(id) from public.bateladas where maceira_id = ${mac(nome)} and situacao = 'em_producao')`;
const novaMasseira = (nome, linha) => `select public.salvar_maceira(jsonb_build_object('nome', '${nome}', 'capacidade_kg', 150, 'linhas', jsonb_build_array(${linha})))
  where not exists (select 1 from public.maceiras where nome = '${nome}')`;

// [login, sql]: login null = dono do banco de demonstração (só para acertar os relógios da foto)
export const PASSOS = [
  [null, `set session_replication_role = replica;
    insert into public.parametros (chave, valor) values ('producao_inicio_turno', '00:00') on conflict (chave) do update set valor = '00:00';
    update public.bateladas set situacao = 'finalizada', iniciada_em = least(iniciada_em, now() - interval '90 minutes'),
           finalizada_em = least(iniciada_em, now() - interval '90 minutes') + interval '24 minutes' where situacao = 'em_producao';
    update public.paradas_masseira set fim = now() - interval '80 minutes' where fim is null;
    update public.masseira_emprestimos set fim = now() - interval '80 minutes' where fim is null;
    update public.programacoes set linha_id = 4 where data = current_date and ficha_id = 4;
    set session_replication_role = origin;`],
  ['ithalo', novaMasseira('Hambúrguer 3', 3)],
  ['ithalo', novaMasseira('Hot dog 1', 4)],
  ['ithalo', novaMasseira('Pão de leite 1', 5)],
  ['maceiras', `select public.iniciar_batelada(jsonb_build_object('programacao_id', ${prog(1)}, 'maceira_id', ${mac('Pão de forma 1')}, ${op(1)}))`],
  ['maceiras', `select public.iniciar_batelada(jsonb_build_object('programacao_id', ${prog(1, 'max')}, 'maceira_id', ${mac('Pão de forma 2')}, ${op(2)}))`],
  ['maceiras', `select public.iniciar_batelada(jsonb_build_object('programacao_id', ${prog(2)}, 'maceira_id', ${mac('Hot e bisnaguinha 2')}, ${op(6)}))`],
  ['maceiras', `select public.finalizar_batelada_padeiro(jsonb_build_object('id', ${abertaDe('Hot e bisnaguinha 2')}, ${op(6)}))`],
  ['maceiras', `select public.abrir_parada_masseira(jsonb_build_object('maceiras', jsonb_build_array(${mac('Hambúrguer 1')}), 'tipo', 'manutencao', 'sabe_motivo', true, 'motivo_texto', 'Correia do motor soltou', ${op(5)}))`],
  ['maceiras', `select public.abrir_parada_masseira(jsonb_build_object('maceiras', jsonb_build_array(${mac('Hambúrguer 2')}), 'tipo', 'falta_carrinho_forma', ${op(5)}))`],
  ['nayara', `select public.registrar_producao(jsonb_build_object('ficha_id', 3, 'multiplicador', 2, 'programacao_id', ${prog(3)}))`],
  ['nayara', `select public.enviar_mistura(jsonb_build_object('lotes', (select jsonb_agg(id) from public.misturas_lotes where programacao_id = ${prog(3)} and situacao = 'pesagem'), 'quantidade', 2))`],
  [null, `set session_replication_role = replica;
    update public.bateladas set iniciada_em = now() - interval '12 minutes' where id = ${abertaDe('Pão de forma 1')};
    update public.bateladas set iniciada_em = now() - interval '75 minutes' where id = ${abertaDe('Pão de forma 2')};
    update public.bateladas set iniciada_em = now() - interval '30 minutes', finalizada_em = now() - interval '4 minutes'
     where id = (select max(id) from public.bateladas where maceira_id = ${mac('Hot e bisnaguinha 2')} and situacao = 'finalizada');
    update public.paradas_masseira set inicio = now() - interval '26 minutes' where maceira_id = ${mac('Hambúrguer 1')} and fim is null;
    update public.paradas_masseira set inicio = now() - interval '9 minutes' where maceira_id = ${mac('Hambúrguer 2')} and fim is null;
    set session_replication_role = origin;`],
];

// roda os passos; devolve a lista de passos que deram erro (vazia = tudo certo)
export async function montarEstados(api) {
  if (api.modo !== 'demo' || typeof api.cenarioDemo !== 'function') throw new Error('Só funciona no modo demonstração.');
  return api.cenarioDemo(PASSOS);
}
