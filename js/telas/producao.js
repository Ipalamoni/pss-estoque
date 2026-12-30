// =====================================================================
// Produção: PROGRAMAÇÃO (engenharia programa, pesagem dá baixa)
//           e SAÍDAS DA PRODUÇÃO (o que a pesagem tirou do estoque)
// =====================================================================
import { html, useState, useMemo, useEffect, useApp, Campo, Numero, Escolher, QtdUnidade, Etiqueta, Cabecalho, Abas, Vazio, Tabela, Cartao,
  Carregando, Modal, useAcao, confirmar, avisar, n, useHistorico, useFiltroMudou } from '../ui.js';
import { qtd, num, moeda, data, dataHora, hojeISO, somarDias, fator, qu, pl, nomeUsuario, mensagemErro, contem, diaLocal } from '../util.js';
import { Exportar } from '../exportar.js';
import { UltimaAlteracao, HistoricoAuditoria } from '../historico.js';
import { Icone } from '../icones.js';
import { ResumoPrevisao } from './previsao.js';
import { AvisoFinalizar } from '../resumos.js';
export { AvisoFinalizar };   // (mudou para resumos.js)
import { useFluxo, ETAPAS, localTipo, saldoLocal, useEventos, LinhaTempo, fichasProgramaveis } from '../producao-util.js';
import { itensDaPesagem, emCascata } from '../estrutura.js';
import { QuadroMaceiras } from './quadro-maceiras.js';
import { OrdemPesagem, AvisoPesagem } from './ordem-pesagem.js';
import { PainelPesagem } from './pesagem-tablet.js';
import { AlertasProducao, DiarioProgramacao, PopAcima, diaTexto, bases, concorda } from '../misturas.js';

const inicioDia = (iso) => new Date(iso + 'T00:00:00').toISOString();
const virg = (v) => String(Math.round(Number(v) * 10000) / 10000).replace('.', ',');
const rec = (v) => qu(v, 'receita');                        // "1 receita", "2 receitas", "0,5 receita"
const DIAS_SEMANA = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];
const diaSemana = (iso) => DIAS_SEMANA[new Date(iso + 'T12:00:00').getDay()];
const rotuloDia = (iso) => {
  const h = hojeISO();
  const extra = iso === h ? 'hoje' : iso === somarDias(h, 1) ? 'amanhã' : iso === somarDias(h, -1) ? 'ontem' : diaSemana(iso);
  return `${data(iso)} (${extra})`;
};

// Situação de uma linha da programação
function situacao(pg, feito) {
  if (pg.situacao === 'cancelada') return { id: 'cancelada', rotulo: /^Cancelada por remarcação/.test(pg.cancelado_motivo || '') ? 'Cancelada por remarcação' : 'Cancelada', cor: 'cinza' };
  const q = Number(pg.quantidade);
  if (pg.finalizada_em) return feito >= q - 0.0005 ? { id: 'finalizada', rotulo: feito > q + 0.0005 ? 'Finalizada (a mais)' : 'Finalizada', cor: 'verde' }
    : { id: 'finalizada', rotulo: `Finalizada (${num(feito, 3)} de ${num(q, 3)})`, cor: 'azul' };
  if (pg.data < hojeISO()) return { id: 'aguardando', rotulo: feito > 0 ? 'Aguardando finalização' : 'Não iniciada', cor: 'vermelho' };
  if (feito > 0) return { id: 'producao', rotulo: feito >= q - 0.0005 ? 'Pesada · em produção' : 'Em produção', cor: 'laranja' };
  return { id: 'pendente', rotulo: 'A fazer', cor: 'cinza' };
}
// Tabela/Exportar que escondem as colunas de custo de quem não pode ver custo
const ehCusto = (c) => /^Custo/.test(c.titulo || '');
const tirarCusto = (cols) => cols.filter((c) => !ehCusto(c));
function TabelaC({ verCusto, ...p }) { return html`<${Tabela} ...${p} colunas=${verCusto ? p.colunas : tirarCusto(p.colunas)} />`; }
function ExportarC({ verCusto, ...p }) {
  if (verCusto) return html`<${Exportar} ...${p} />`;
  const totais = p.totais ? p.totais.filter((_, i) => !(p.colunas[i] && ehCusto(p.colunas[i]))) : p.totais;
  const abas = p.abas ? () => p.abas().map((a) => ({ ...a, colunas: tirarCusto(a.colunas) })) : undefined;
  return html`<${Exportar} ...${p} colunas=${tirarCusto(p.colunas)} totais=${totais} abas=${abas} />`;
}
const aberta = (pg) => pg.situacao === 'ativa' && !pg.finalizada_em;

// Ingredientes POR 1 RECEITA de uma programação (a alteração programada ou a ficha)
function ingredientes(pg, dados) {
  const mp = dados.mapa.produto;
  if (pg.itens_alterados) return pg.itens_alterados.map((i) => ({ produto_id: i.produto_id, base: Number(i.quantidade) * fator(mp.get(i.produto_id), i.unidade) }));
  if (emCascata(dados, pg.ficha_id)) return itensDaPesagem(dados, pg.ficha_id);   // v2.30: a balança pesa a ficha da BASE
  return dados.fichaItens.filter((i) => i.ficha_id === pg.ficha_id).map((i) => ({ produto_id: i.produto_id, base: Number(i.quantidade) }));
}
function textoAlteracao(pg, dados) {
  if (!pg.itens_alterados) return '';
  const mp = dados.mapa.produto;
  const orig = new Map(dados.fichaItens.filter((i) => i.ficha_id === pg.ficha_id && mp.get(i.produto_id)?.categoria === 'materia_prima').map((i) => [i.produto_id, Number(i.quantidade)]));
  const novo = new Map(); ingredientes(pg, dados).forEach((e) => novo.set(e.produto_id, (novo.get(e.produto_id) || 0) + e.base));
  const out = [];
  for (const [id, q] of orig) { const p = mp.get(id); if (!novo.has(id)) out.push(`retirou ${p?.descricao}`); else if (Math.abs(novo.get(id) - q) > 0.00005) out.push(`${p?.descricao}: ${qtd(q)} → ${qu(novo.get(id), p?.unidade_estoque)}`); }
  for (const [id, q] of novo) if (!orig.has(id)) out.push(`incluiu ${mp.get(id)?.descricao} (${qu(q, mp.get(id)?.unidade_estoque)})`);
  return out.join('; ');
}

// Produções (baixas) ligadas às programações + as do período (para "fora da programação")
export function useProducoes(de, ate, progIds) {
  const { api, dados } = useApp();
  const [lista, setLista] = useState(null);
  const chave = (progIds || []).join(',');
  const mudou = useFiltroMudou([de, ate]);   // programação nova de outra pessoa não pode apagar a tela
  useEffect(() => {
    let vivo = true;
    if (mudou()) setLista(null);
    Promise.all([
      api.listar('producoes', { desde: inicioDia(de), ate: inicioDia(somarDias(ate, 1)) }),
      progIds && progIds.length ? api.listar('producoes', { em: { programacao_id: progIds } }) : Promise.resolve([]),
    ]).then(([a, b]) => { if (!vivo) return; const m = new Map(); [...a, ...b].forEach((x) => m.set(x.id, x)); setLista([...m.values()]); })
      .catch((e) => { avisar(mensagemErro(e), 'erro'); if (vivo) setLista([]); });
    return () => { vivo = false; };
  }, [de, ate, chave, dados.carregadoEm]);
  return lista;
}
export const somaFeito = (prods) => { const m = new Map(); (prods || []).forEach((p) => { if (p.programacao_id) m.set(p.programacao_id, (m.get(p.programacao_id) || 0) + Number(p.multiplicador)); }); return m; };

// =====================================================================
// PROGRAMAÇÃO DE PRODUÇÃO
// =====================================================================
export function TelaProgramacao() {
  const { dados, podeFazer, estadoRota, setEstadoRota } = useApp();
  const [aba, setAba] = useState('dia');
  const [dia, setDia] = useState(estadoRota?.dia || hojeISO());
  useEffect(() => { if (estadoRota) setEstadoRota(null); }, []);
  const engenharia = podeFazer('programacao');
  const pesagem = podeFazer('saida_receita');
  return html`
    <${Cabecalho} titulo="Programação e pesagem"
       ajuda=${engenharia ? 'Programe as receitas por data de produção, a masseira e a ordem. A pesagem pesa os pós e envia as bases no dia certo.' : 'O que o PCP programou. Pese os pós e envie as bases na aba Pesagem.'} />
    <${AvisoPesagem} />
    <${Abas} abas=${[{ id: 'dia', icone: 'programacao', titulo: 'Programação do dia' }, ...(pesagem || engenharia ? [{ id: 'pesagem', icone: 'balanca', titulo: 'Pesagem (bases)' }] : []),
      ...(engenharia ? [{ id: 'quadro', icone: 'masseira', titulo: 'Quadro das masseiras' }] : []), { id: 'periodo', icone: 'relatorios', titulo: 'Programado × produzido (período)' }]} ativa=${aba} aoMudar=${setAba} />
    ${aba === 'pesagem' ? html`<${PainelPesagem} engenharia=${engenharia} alertasEng=${engenharia && html`<${AlertasProducao} engenharia etiquetas />`} />`
      : aba === 'quadro' ? html`<${QuadroMaceiras} dia=${dia} setDia=${setDia} SeletorDia=${SeletorDia} />` : aba === 'dia' ? html`<${ProgramacaoDia} dia=${dia} setDia=${setDia} engenharia=${engenharia} pesagem=${pesagem} />
      ${podeFazer('previsao_producao') && html`<${ResumoPrevisao} dia=${dia} />`}`
      : html`<${ProgramacaoPeriodo} aoAbrirDia=${(d) => { setDia(d); setAba('dia'); }} />`}`;
}

// v2.43: "Programar produção para:" [Hoje] [Amanhã] [Escolher data]; data em destaque (com o dia da semana), cor diferente
// quando não é hoje. As setas ‹ › continuam para consultar outros dias.
function SeletorDia({ dia, setDia, rotulo = 'Programar produção para:' }) {
  const h = hojeISO();
  const am = somarDias(h, 1);
  const [escolher, setEscolher] = useState(dia !== h && dia !== am);
  const cor = dia === h ? 'verde' : dia < h ? 'cinza' : 'amarelo';
  return html`<div class="seletor-dia sd-v2">
    <span class="sd-rotulo">${rotulo}</span>
    <span class="chips grandes" role="group" aria-label="Data de produção">
      <button type="button" class=${'chip' + (dia === h && !escolher ? ' ativo' : '')} aria-pressed=${dia === h && !escolher} onClick=${() => { setEscolher(false); setDia(h); }}>Hoje</button>
      <button type="button" class=${'chip' + (dia === am && !escolher ? ' ativo' : '')} aria-pressed=${dia === am && !escolher} onClick=${() => { setEscolher(false); setDia(am); }}>Amanhã</button>
      <button type="button" class=${'chip' + (escolher ? ' ativo' : '')} aria-pressed=${escolher} onClick=${() => setEscolher(true)}><${Icone} nome="calendario" tam=${16} /> Escolher data</button>
    </span>
    ${escolher && html`<span class="sd-data">
      <button class="btn btn-sec btn-peq" title="Dia anterior" aria-label="Dia anterior" onClick=${() => setDia(somarDias(dia, -1))}>‹</button>
      <input class="entrada" type="date" aria-label="Data de produção" value=${dia} onChange=${(e) => e.target.value && setDia(e.target.value)} />
      <button class="btn btn-sec btn-peq" title="Próximo dia" aria-label="Próximo dia" onClick=${() => setDia(somarDias(dia, 1))}>›</button></span>`}
    <b class=${'dia-rotulo dr-' + cor}>Produção de ${diaTexto(dia)}</b>
  </div>`;
}

function ProgramacaoDia({ dia, setDia, engenharia, pesagem }) {
  const { dados } = useApp();
  const progs = dados.programacoes.filter((p) => p.data === dia);
  const prods = useProducoes(dia, dia, progs.map((p) => p.id));
  const fluxo = useFluxo(dia);
  const fx = new Map((fluxo?.fluxo || []).map((x) => [x.programacao_id, x]));
  const eventos = useEventos(progs.map((p) => p.id));
  const [editar, setEditar] = useState(null);      // {} = nova; pg = editar
  const [baixa, setBaixa] = useState(null);
  const [abertaDet, setAberta] = useState(null);
  const [finalizar, setFinalizar] = useState(null);
  const [verCanceladas, setVerCanceladas] = useState(false);
  if (!prods || !fluxo) return html`<${SeletorDia} dia=${dia} setDia=${setDia} /><${Carregando} />`;

  // v2.43: "pesado" = bases ligadas à programação (pesados aqui ou usados do estoque), pelos lotes
  const feito = (pg) => Number(fx.get(pg.id)?.pesado || 0);
  const ficha = (id) => dados.mapa.ficha.get(id);
  const perfil = (id) => dados.mapa.perfil.get(id);
  const ativas = progs.filter((p) => p.situacao === 'ativa');
  const visiveis = (verCanceladas ? progs : ativas).map((p) => ({ ...p, feito: feito(p), sit: situacao(p, feito(p)) }));
  const tProg = ativas.reduce((s, p) => s + Number(p.quantidade), 0);
  const tFeito = ativas.reduce((s, p) => s + Math.min(feito(p), Number(p.quantidade)), 0);
  const fora = prods.filter((p) => !p.programacao_id && diaLocal(p.data_hora) === dia);
  const atraso = engenharia ? dados.programacoes.filter((p) => aberta(p) && p.data < hojeISO()) : [];
  const pend = (p) => Math.max(Number(p.quantidade) - p.feito, 0);
  const pas = useProdutosComerciais();
  const nomePa = (id) => pas.find((x) => x.id === id)?.nome;
  const temMarcas = (fichaId) => pas.some((x) => x.ativo && x.ficha_id === fichaId);
  const semDestino = engenharia ? ativas.filter((p) => !p.produto_comercial_id && temMarcas(p.ficha_id)) : [];
  const [destino, setDestino] = useState(null);

  const colExp = [
    { titulo: 'Dia', valor: (p) => data(p.data) }, { titulo: 'Código', valor: (p) => ficha(p.ficha_id)?.codigo },
    { titulo: 'Receita', valor: (p) => ficha(p.ficha_id)?.nome, largura: 30 },
    { titulo: 'Programado', valor: (p) => Number(p.quantidade), num: true }, { titulo: 'Produzido', valor: (p) => p.feito, num: true },
    { titulo: 'Pendente', valor: (p) => pend(p), num: true }, { titulo: 'Situação', valor: (p) => p.sit.rotulo },
    { titulo: 'Alteração da receita', valor: (p) => textoAlteracao(p, dados), largura: 45 }, { titulo: 'Observação', valor: (p) => p.observacao, largura: 35 },
    { titulo: 'Programado por', valor: (p) => nomeUsuario(perfil(p.criado_por)) },
  ];
  // Excel com a lista e os ingredientes a pesar (pendentes)
  const abasExcel = () => [
    { nome: 'Programação', colunas: colExp, linhas: visiveis },
    { nome: 'Ingredientes a pesar', linhas: visiveis.filter((p) => p.situacao === 'ativa').flatMap((p) => ingredientes(p, dados).map((i) => ({ p, i, pr: dados.mapa.produto.get(i.produto_id) }))),
      colunas: [{ titulo: 'Receita', valor: (x) => ficha(x.p.ficha_id)?.nome }, { titulo: 'Ingrediente', valor: (x) => x.pr?.descricao },
        { titulo: 'Por receita', valor: (x) => Math.round(x.i.base * 10000) / 10000 }, { titulo: 'Pendente (receitas)', valor: (x) => pend(x.p) },
        { titulo: 'Total pendente', valor: (x) => Math.round(x.i.base * pend(x.p) * 10000) / 10000 }, { titulo: 'Unid.', valor: (x) => x.pr?.unidade_estoque }] },
  ];

  return html`
    <${SeletorDia} dia=${dia} setDia=${setDia} />
    ${atraso.length > 0 && html`<${AvisoFinalizar} progs=${atraso} />`}
    <${AlertasProducao} engenharia=${engenharia} />
    ${semDestino.length > 0 && html`<div class="avisos-linha" role="status"><div class="aviso-chip">
      <${Icone} nome="produtos-comerciais" tam=${18} /><span>${pl(semDestino.length, 'lançamento sem marca definida', 'lançamentos sem marca definida')} (${rec(semDestino.reduce((s, p) => s + Number(p.quantidade), 0))})</span>
      <button type="button" class="btn btn-destaque btn-peq" onClick=${() => setDestino(semDestino[0])}>Definir</button></div></div>`}
    <div class="cartoes">
      <${Cartao} titulo="Programado" valor=${rec(tProg)} sub=${pl(ativas.length, 'linha', 'linhas')} />
      <${Cartao} titulo="Pesado" valor=${rec(tFeito)} sub=${tProg ? `${num((tFeito / tProg) * 100, 0)}% do programado` : '–'} cor=${tProg && tFeito >= tProg ? '' : ''} />
      <${Cartao} titulo="Pendente" valor=${rec(Math.max(tProg - tFeito, 0))} cor=${tProg - tFeito > 0 && dia < hojeISO() ? 'c-vermelho' : tProg - tFeito > 0 ? 'c-laranja' : ''} />
      <${Cartao} titulo="Fora da programação" valor=${rec(fora.reduce((s, p) => s + Number(p.multiplicador), 0))} sub=${pl(fora.length, 'lançamento', 'lançamentos')} />
    </div>
    ${engenharia && dia >= hojeISO() && html`<${OrdemPesagem} dia=${dia} feito=${feito} engenharia=${engenharia} pesagem=${false} aoPesar=${setBaixa} />`}
    ${pesagem && !engenharia && html`<p class="nota">Para pesar, enviar e receber devoluções, use a aba <b>Pesagem (bases)</b>.</p>`}
    ${(pesagem || engenharia) && dia < hojeISO() && html`<p class="nota">Dia que já passou: só consulta. A pesagem e as masseiras não lançam mais neste dia; se faltou produção, aumente a programação de hoje.</p>`}
    ${engenharia && html`<${ProgramarRapido} dia=${dia} aoAlterar=${(f, pa) => setEditar({ data: dia, ficha_id: f || null, produto_comercial_id: pa || null, alterar: true })} />`}
    <div class="titulo-com-acao">
      <h3>Receitas programadas</h3>
      <div class="exportar">
        <label class="check"><input type="checkbox" checked=${verCanceladas} onChange=${(e) => setVerCanceladas(e.target.checked)} /> mostrar canceladas</label>
        <${Exportar} tabela="producao.programacaodia" titulo="Programação de produção" filtros=${rotuloDia(dia)} arquivo=${`programacao-${dia}`} colunas=${colExp} linhas=${visiveis} abas=${abasExcel} />
      </div>
    </div>
    <${Tabela} id="producao.programacaodia" linhas=${visiveis} aoClicar=${setAberta} vazio=${engenharia ? 'Nada programado para este dia. Use o campo acima para programar.' : 'Nada programado para este dia.'}
      classeLinha=${(p) => (p.situacao === 'cancelada' ? 'linha-apagada' : '')}
      colunas=${[
        { chave: 'r', titulo: 'Receita', valor: (p) => ficha(p.ficha_id)?.nome, render: (p) => html`<b>${ficha(p.ficha_id)?.codigo} · ${ficha(p.ficha_id)?.nome}</b>
          ${p.itens_alterados && html` <${Etiqueta} cor="laranja" titulo=${textoAlteracao(p, dados)}>receita alterada</${Etiqueta}>`}
          ${p.observacao && html`<br /><small>${p.observacao}</small>`}` },
        { chave: 'destino', titulo: 'Destino (marca)', valor: (p) => nomePa(p.produto_comercial_id) || 'a definir',
          render: (p) => (p.produto_comercial_id ? nomePa(p.produto_comercial_id) || '–' : html`<${Etiqueta} cor="laranja">a definir</${Etiqueta}>`) },
        { chave: 'mac', titulo: 'Linha', valor: (p) => dados.mapa.linha?.get(p.linha_id)?.nome || '', render: (p) => html`${dados.mapa.linha?.get(p.linha_id)?.nome || html`<${Etiqueta} cor="vermelho">sem linha</${Etiqueta}>`}` },
        { chave: 'padeiro', titulo: 'Padeiro', valor: (p) => dados.mapa.operador.get(p.operador_id)?.nome || '', render: (p) => dados.mapa.operador.get(p.operador_id)?.nome || '–' },
        { chave: 'quantidade', titulo: 'Programado', num: true, valor: (p) => Number(p.quantidade), render: (p) => num(p.quantidade, 3) },
        { chave: 'feito', titulo: 'Pesado', num: true, render: (p) => html`<b>${num(p.feito, 3)}</b>` },
        { chave: 'etapas', titulo: 'Onde está', ordenar: false, render: (p) => html`<${EtapasMini} f=${fx.get(p.id)} />
          <div><${LinhaTempo} p=${p} ev=${eventos.get(p.id)} bateladas=${fluxo?.bateladas || []} /></div>` },
        { chave: 'sit', titulo: 'Situação', valor: (p) => p.sit.rotulo, render: (p) => html`<${Etiqueta} cor=${p.sit.cor}>${p.sit.rotulo}</${Etiqueta}>` },
        { chave: 'acao', titulo: '', ordenar: false, render: (p) => aberta(p) && html`<span class="acoes-linha" onClick=${(e) => e.stopPropagation()}>
          ${pesagem && html`<button class="btn btn-pri btn-peq" onClick=${() => setBaixa(p)}>Pesar</button>`}
          ${engenharia && (p.feito > 0 || p.data < hojeISO()) && html`<button class="btn btn-destaque btn-peq" onClick=${() => setFinalizar(p)}>Finalizar</button>`}
          ${engenharia && html`<button class="btn btn-sec btn-peq" onClick=${() => setEditar(p)}>Editar</button>`}
          ${engenharia && temMarcas(p.ficha_id) && html`<button class="btn btn-sec btn-peq" onClick=${() => setDestino(p)}>${p.produto_comercial_id ? 'Trocar destino' : 'Definir destino'}</button>`}</span>` },
      ]} />
    ${fora.length > 0 && html`<h3>Produções fora da programação</h3>
      <${Tabela} id="producao.programacaodia-2" linhas=${fora} colunas=${[
        { chave: 'data_hora', titulo: 'Hora', render: (p) => dataHora(p.data_hora) },
        { chave: 'r', titulo: 'Receita', valor: (p) => ficha(p.ficha_id)?.nome, render: (p) => html`<b>${ficha(p.ficha_id)?.nome}</b>${p.alterada ? html` <${Etiqueta} cor="laranja">alterada</${Etiqueta}>` : ''}` },
        { chave: 'multiplicador', titulo: 'Quantas', num: true, render: (p) => num(p.multiplicador, 3) },
        { chave: 'u', titulo: 'Pesado por', render: (p) => nomeUsuario(perfil(p.usuario_id)) },
      ]} />`}
    ${editar && html`<${ModalProgramar} pg=${editar.id ? editar : null} inicial=${editar} feito=${editar.id ? feito(editar) : 0} aoFechar=${() => setEditar(null)} />`}
    ${baixa && html`<${ModalBaixa} pg=${baixa} feito=${feito(baixa)} aoFechar=${() => setBaixa(null)} />`}
    ${destino && html`<${DefinirDestino} pg=${destino} pas=${pas} aoFechar=${() => setDestino(null)} />`}
    ${finalizar && html`<${ModalFinalizar} pg=${finalizar} feito=${feito(finalizar)} prods=${prods.filter((x) => x.programacao_id === finalizar.id)} aoFechar=${() => setFinalizar(null)} />`}
    ${abertaDet && html`<${DetalheProgramacao} pg=${abertaDet} prods=${prods.filter((x) => x.programacao_id === abertaDet.id)} feito=${feito(abertaDet)}
      engenharia=${engenharia} pesagem=${pesagem} aoFechar=${() => setAberta(null)} aoFinalizar=${() => { setFinalizar(abertaDet); setAberta(null); }}
      aoBaixa=${() => { setBaixa(abertaDet); setAberta(null); }} aoEditar=${() => { setEditar(abertaDet); setAberta(null); }} />`}`;
}

// v2.29: PRODUTOS COMERCIAIS (PA) para programar pela marca. Quem não vê o cadastro programa só pela massa (PI).
function useProdutosComerciais() {
  const { api, dados, podeFazer } = useApp();
  const [l, setL] = useState([]);
  useEffect(() => {
    if (!podeFazer('produto_comercial_ver')) return undefined;
    let vivo = true;
    api.listar('produtos_comerciais').then((r) => { if (vivo) setL(r); }).catch(() => {});
    return () => { vivo = false; };
  }, [dados.carregadoEm]);
  return l;
}
// estimativa de pacotes: massa em kg × 1000 ÷ peso do pacote (g)
function pacotesEstimados(ficha, pa, receitas) {
  if (!ficha || !pa || !pa.peso_pacote_g || !ficha.rendimento_qtd || !/^kg$/i.test(ficha.rendimento_unidade || '')) return null;
  return Math.floor((Number(ficha.rendimento_qtd) * 1000 * receitas) / Number(pa.peso_pacote_g));
}
// lista única para escolher: as MASSAS (PI, marca a definir) e os PRODUTOS COMERCIAIS (PA, marca certa)
function opcoesProgramar(dados, pas) {
  const fichas = fichasProgramaveis(dados);
  return [
    ...fichas.map((f) => ({ id: 'f' + f.id, ficha_id: f.id, pa: null, rot: `${f.codigo} · ${f.nome}`, det: 'Massa (PI) · marca a definir' })),
    ...pas.filter((p) => p.ativo && p.ficha_id && dados.mapa.ficha.get(p.ficha_id)?.ativo)
      .map((p) => ({ id: 'p' + p.id, ficha_id: p.ficha_id, pa: p.id, rot: `${p.codigo} · ${p.nome}`, det: `Produto (PA) · massa: ${dados.mapa.ficha.get(p.ficha_id)?.nome}` })),
  ];
}
// Programar rápido: o código (ou nome) da massa OU do produto comercial e a quantidade
function ProgramarRapido({ dia, aoAlterar }) {
  const { dados, recarregar, api } = useApp();
  const pas = useProdutosComerciais();
  const [escolha, setEscolha] = useState(null);
  const [q, setQ] = useState('');
  const [ocupado, executar] = useAcao();
  const opcoes = opcoesProgramar(dados, pas);
  const op = opcoes.find((o) => o.id === escolha);
  const fichaId = op?.ficha_id || null;
  const [chave, setChave] = useState(0);
  // v2.43: bases desta massa "Sem programação" na pesagem (a pesagem pode usar em vez de pesar de novo)
  const semProg = fichaId ? (dados.lotes || []).filter((l) => l.situacao === 'pesagem' && !l.programacao_id && !l.data_producao && !l.com_problema && l.ficha_id === fichaId)
    .reduce((t, l) => t + Number(l.quantidade), 0) : 0;
  async function adicionar() {
    if (!op) return avisar('Escolha a massa ou o produto (digite o código, ex.: R001).', 'erro');
    if (!(n(q) > 0)) return avisar('Informe quantas receitas.', 'erro');
    const f = dados.mapa.ficha.get(fichaId);
    const pa = pas.find((x) => x.id === op.pa);
    const r = await executar(() => api.rpc('salvar_programacao', { p: { data: dia, ficha_id: fichaId, quantidade: n(q) } }),
      `Programado: ${rec(n(q))} de ${f.nome}${pa ? ` → ${pa.nome}` : ' (marca a definir)'} para ${data(dia)}.`);
    if (r && op.pa) await executar(() => api.rpc('definir_destino_programacao', { p_id: r, p_produto: op.pa }));
    if (r) { setEscolha(null); setQ(''); setChave((k) => k + 1); await recarregar(); }
  }
  return html`<section class="painel programar">
    <div class="programar-linha" onKeyDown=${(e) => { if (e.key === 'Enter' && fichaId && n(q) > 0) adicionar(); }}>
      <b class="programar-rotulo">Programar para ${diaTexto(dia)}</b>
      <div class="programar-ficha"><${Escolher} key=${chave} itens=${opcoes} valor=${escolha} aoMudar=${setEscolha} placeholder="Código ou nome da massa ou do produto (ex.: R001)"
        rotuloDe=${(o) => o.rot} detalheDe=${(o) => o.det} /></div>
      <div class="programar-qtd"><${Numero} valor=${q} aoMudar=${setQ} placeholder="Receitas" /></div>
      <button class="btn btn-pri" disabled=${ocupado} onClick=${adicionar}><${Icone} nome="mais" tam=${16} /> Programar</button>
      <button class="btn btn-sec" onClick=${() => aoAlterar(fichaId, op?.pa || null)} title="Programar com outra farinha, outro melhorador…">Com alteração da receita…</button>
    </div>
    ${semProg > 0.0001 && html`<p class="cm-aviso-amarelo" role="status"><${Icone} nome="aviso" tam=${18} /> Há <b>${bases(semProg)}</b> desta massa sem programação na pesagem. A pesagem pode usá-las antes de pesar de novo.</p>`}
  </section>`;
}

// v2.29: DESTINO (marca) de uma programação: pode ser definido ou trocado a qualquer momento (não mexe na pesagem
// nem na masseira: a massa é a mesma). Gestor da produção, engenharia e administrador.
function DefinirDestino({ pg, pas, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [pa, setPa] = useState(pg.produto_comercial_id || '');
  const [ocupado, executar] = useAcao();
  const f = dados.mapa.ficha.get(pg.ficha_id);
  const opcoes = pas.filter((x) => x.ficha_id === pg.ficha_id && (x.ativo || x.id === pa));
  const paSel = pas.find((x) => x.id === pa);
  const est = pacotesEstimados(f, paSel, Number(pg.quantidade));
  async function ok() {
    if (await executar(() => api.rpc('definir_destino_programacao', { p_id: pg.id, p_produto: pa || null }), pa ? 'Destino definido.' : 'Destino voltou para "a definir".')) { await recarregar(); aoFechar(); }
  }
  return html`<${Modal} titulo=${`Destino · ${f?.nome}`} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${ok}>Salvar destino</button>`}>
    <p>${rec(Number(pg.quantidade))} de <b>${f?.nome}</b> em ${data(pg.data)}. A pesagem e a masseira não mudam: muda só a marca em que esta massa vai ser embalada.</p>
    <div class="chips grandes">
      <button type="button" class=${'chip' + (!pa ? ' ativo' : '')} aria-pressed=${!pa} onClick=${() => setPa('')}>A definir</button>
      ${opcoes.map((x) => html`<button type="button" class=${'chip' + (pa === x.id ? ' ativo' : '')} aria-pressed=${pa === x.id} onClick=${() => setPa(x.id)}>${x.nome}</button>`)}
    </div>
    ${est !== null && html`<p class="nota">≈ ${num(est, 0)} pacotes de ${num(paSel.peso_pacote_g, 0)} g.</p>`}
  </${Modal}>`;
}

// Criar / editar uma programação (com ou sem alteração de ingredientes)
function ModalProgramar({ pg, inicial, feito, aoFechar }) {
  const { dados, recarregar, api } = useApp();
  const mp = dados.mapa.produto;
  const [dia, setDia] = useState(inicial.data || hojeISO());
  const [fichaId, setFichaId] = useState(inicial.ficha_id || null);
  const [q, setQ] = useState(pg ? virg(pg.quantidade) : '');
  const [obs, setObs] = useState(pg?.observacao || '');
  const [alterar, setAlterar] = useState(!!(pg?.itens_alterados || inicial.alterar));
  // v2.49 (decisão 005): programa-se para a LINHA (as masseiras dela puxam a mesma fila)
  const [mac, setMac] = useState(pg ? pg.linha_id || '' : inicial.linha_id || '');
  const [op, setOp] = useState(pg?.operador_id || '');
  const pas = useProdutosComerciais();
  const [pa, setPa] = useState(pg?.produto_comercial_id || inicial.produto_comercial_id || '');
  const pasDaMassa = pas.filter((x) => x.ficha_id === fichaId && (x.ativo || x.id === pa));
  const paSel = pas.find((x) => x.id === pa);
  const estimativa = pacotesEstimados(dados.mapa.ficha.get(fichaId), paSel, n(q) || 0);
  const daFicha = (id) => dados.fichaItens.filter((i) => i.ficha_id === id && mp.get(i.produto_id)?.categoria === 'materia_prima').map((i) => ({ k: Math.random(), produto_id: i.produto_id, quantidade: virg(i.quantidade), unidade: mp.get(i.produto_id)?.unidade_estoque }));
  const [linhas, setLinhas] = useState(() => (pg?.itens_alterados ? pg.itens_alterados.map((i) => ({ k: Math.random(), produto_id: i.produto_id, quantidade: virg(i.quantidade), unidade: i.unidade }))
    : inicial.ficha_id ? daFicha(inicial.ficha_id) : []));
  const [ocupado, executar] = useAcao();
  const mudar = (k, ch) => setLinhas((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  const travado = feito > 0;
  const prov = { ficha_id: fichaId, itens_alterados: alterar ? linhas.filter((l) => l.produto_id && n(l.quantidade) > 0).map((l) => ({ produto_id: l.produto_id, quantidade: n(l.quantidade), unidade: l.unidade })) : null };
  const resumoAlt = alterar && fichaId ? textoAlteracao(prov, dados) : '';

  async function salvar() {
    if (!fichaId) return avisar('Escolha a receita.', 'erro');
    if (!(n(q) > 0)) return avisar('Informe quantas receitas.', 'erro');
    if (alterar && !resumoAlt) return avisar('Você marcou "alterar a receita" mas não mudou nenhum ingrediente.', 'aviso');
    const r = await executar(() => api.rpc('salvar_programacao', { p: { id: pg?.id || null, data: dia, ficha_id: fichaId, quantidade: n(q), observacao: obs,
      itens: alterar ? prov.itens_alterados : [], ...(mac !== '' || pg ? { linha_id: mac || null } : {}), operador_id: op || null } }), pg ? 'Programação atualizada.' : 'Programação criada.');
    const id = pg?.id || r;
    if (r && (pa || null) !== (pg?.produto_comercial_id || null)) await executar(() => api.rpc('definir_destino_programacao', { p_id: id, p_produto: pa || null }));
    if (r) { await recarregar(); aoFechar(); }
  }
  async function cancelar() {
    let motivo = '';
    const ok = await confirmar({ titulo: 'Cancelar programação', ok: 'Cancelar programação', perigo: true, cancelar: 'Voltar', mensagem: html`
      <p>${feito > 0 ? `Já foram feitas ${rec(feito)}; o restante deixa de ser pendente.` : 'Nada foi produzido ainda.'} A linha continua no histórico como cancelada.</p>
      <${Campo} rotulo="Motivo" obrigatorio><input class="entrada" onInput=${(e) => { motivo = e.target.value; }} placeholder="ex.: pedido do cliente foi cancelado" /></${Campo}>` });
    if (!ok) return;
    const r = await executar(() => api.rpc('cancelar_programacao', { p_id: pg.id, p_motivo: motivo }), 'Programação cancelada.');
    if (r) { await recarregar(); aoFechar(); }
  }
  return html`<${Modal} titulo=${pg ? 'Editar programação' : 'Programar produção'} aoFechar=${aoFechar} largo
    rodape=${html`${pg && html`<button class="btn btn-perigo-sec" onClick=${cancelar}>Cancelar programação</button>`}<span class="espaco"></span>
      <button class="btn btn-sec" onClick=${aoFechar}>Voltar</button>
      <button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>${ocupado ? 'Salvando…' : 'Salvar'}</button>`}>
    ${travado && html`<div class="alerta">Já houve baixa de ${rec(feito)}: dá para aumentar a quantidade ou ajustar a observação. Para mudar o dia, programe o restante em outro dia.</div>`}
    <div class="grade">
      <${Campo} rotulo="Dia da produção" obrigatorio><input class="entrada" type="date" value=${dia} disabled=${travado} onChange=${(e) => setDia(e.target.value)} /></${Campo}>
      <${Campo} rotulo="Massa (nome da produção)" obrigatorio><${Escolher} itens=${fichasProgramaveis(dados)} valor=${fichaId} desabilitado=${travado}
        aoMudar=${(id) => { setFichaId(id); setLinhas(daFicha(id)); if (!pas.some((x) => x.id === pa && x.ficha_id === id)) setPa(''); }} rotuloDe=${(f) => `${f.codigo} · ${f.nome}`} detalheDe=${(f) => f.produto_final || ''} /></${Campo}>
      <${Campo} rotulo="Destino (produto comercial / marca)" ajuda=${estimativa !== null ? `≈ ${num(estimativa, 0)} pacotes de ${num(paSel.peso_pacote_g, 0)} g` : 'Não sabe ainda? Deixe "a definir" e defina depois.'}>
        <select class="entrada" value=${pa} disabled=${!fichaId} onChange=${(e) => setPa(e.target.value ? Number(e.target.value) : '')}>
          <option value="">A definir</option>${pasDaMassa.map((x) => html`<option value=${x.id}>${x.codigo} · ${x.nome}</option>`)}</select></${Campo}>
      <${Campo} rotulo="Quantas receitas" obrigatorio ajuda=${travado ? `mínimo ${num(feito, 3)} (já feitas)` : ''}><${Numero} valor=${q} aoMudar=${setQ} /></${Campo}>
      <${Campo} rotulo="Linha" ajuda=${pg ? 'As masseiras da linha fazem a mesma fila.' : 'Vazio = a linha da receita (ficha técnica).'}><select class="entrada" value=${mac} onChange=${(e) => setMac(e.target.value ? Number(e.target.value) : '')}>
        <option value="">${pg ? 'Sem linha' : `Linha da receita${dados.mapa.linha?.get(dados.mapa.ficha.get(fichaId)?.linha_id) ? ` (${dados.mapa.linha.get(dados.mapa.ficha.get(fichaId).linha_id).nome})` : ''}`}</option>
        ${(dados.linhas || []).filter((l) => l.ativo !== false || l.id === mac).map((l) => html`<option value=${l.id}>${l.nome}${(() => { const ms = dados.maceiras.filter((m) => m.ativa && (m.linhas || [])[0] === l.id).map((m) => m.nome); return ms.length ? ` · ${ms.join(', ')}` : ''; })()}</option>`)}</select></${Campo}>
      <${Campo} rotulo="Padeiro sugerido (opcional)"><select class="entrada" value=${op} onChange=${(e) => setOp(e.target.value ? Number(e.target.value) : '')}>
        <option value="">Qualquer padeiro</option>${dados.operadores.filter((o) => o.ativo).map((o) => html`<option value=${o.id}>${o.nome}</option>`)}</select></${Campo}>
    </div>
    <label class="check destaque"><input type="checkbox" checked=${alterar} disabled=${!fichaId} onChange=${(e) => { setAlterar(e.target.checked); if (e.target.checked && !linhas.length) setLinhas(daFicha(fichaId)); }} />
      Alterar os ingredientes <b>só nesta programação</b> (ex.: só farinha tipo A hoje). A ficha técnica não muda.</label>
    ${alterar && fichaId && html`<p class="nota">Quantidades <b>por 1 receita</b>. A pesagem vai dar baixa com estes ingredientes.</p>
      <div class="linhas-itens">${linhas.map((l) => { const p = mp.get(l.produto_id); return html`<div class="linha-item" key=${l.k}>
        <${Escolher} itens=${dados.produtos.filter((x) => x.ativo && x.categoria === 'materia_prima')} valor=${l.produto_id} rotuloDe=${(x) => `${x.codigo} · ${x.descricao}`}
          detalheDe=${(x) => [x.grupo, x.classificacao && `classificação ${x.classificacao}`, x.marca, `saldo ${qu(dados.mapa.ind.get(x.id)?.saldo || 0, x.unidade_estoque)}`].filter(Boolean).join(' · ')}
          aoMudar=${(id, pr) => mudar(l.k, { produto_id: id, unidade: pr.unidade_estoque })} />
        <${QtdUnidade} produto=${p} valor=${l.quantidade} unidade=${l.unidade} desabilitado=${!p} aoMudar=${(v, u) => mudar(l.k, { quantidade: v, unidade: u })} />
        <button class="btn-icone" title="Retirar" onClick=${() => setLinhas((x) => x.filter((y) => y.k !== l.k))}>✕</button></div>`; })}</div>
      <button class="btn btn-sec btn-peq" onClick=${() => setLinhas((x) => [...x, { k: Math.random(), produto_id: null, quantidade: '', unidade: null }])}>+ Ingrediente</button>
      ${resumoAlt && html`<div class="alerta"><b>Alteração:</b> ${resumoAlt}.</div>`}`}
    <${Campo} rotulo="Observação para a pesagem"><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} placeholder="ex.: pedido extra do atacado" /></${Campo}>
    ${pg && html`<${UltimaAlteracao} reg=${pg} />`}
  </${Modal}>`;
}

// Pesagem: dar baixa de N receitas de uma programação
// operador (v2.28): no tablet da balança, a operadora que pesou (senha de 6 números)
// v2.42 (R15): pesar ACIMA do programado: aviso laranja + motivo obrigatório (devolve o motivo ou false)
// v2.42 (R15): acima do programado pede o motivo; o pop-up (PopAcima, misturas.js) segue a paleta e tem os motivos em
// botões. useAcima(): [pedir(programado, pesado, agora) → Promise<motivo|null>, elemento do pop-up para desenhar]
function useAcima() {
  const [pend, setPend] = useState(null);
  const pedir = (programado, pesado, agora) => new Promise((resolve) => setPend({ programado, pesado, agora, resolve }));
  const el = pend && html`<${PopAcima} programado=${pend.programado} pesado=${pend.pesado} agora=${pend.agora}
    aoFim=${(v) => { pend.resolve(v); setPend(null); }} />`;
  return [pedir, el];
}

export function ModalBaixa({ pg, feito, aoFechar, operador }) {
  const { dados, recarregar, api } = useApp();
  const [pedirAcima, popAcima] = useAcima();
  const mp = dados.mapa.produto;
  const pend = Math.max(Number(pg.quantidade) - feito, 0);
  const [mult, setMult] = useState(pend >= 1 || pend === 0 ? '1' : virg(pend));
  const [obs, setObs] = useState('');
  const [alterar, setAlterar] = useState(false);
  const pesLocal = localTipo(dados, 'pesagem');
  const ehPesagem = (id) => { const x = mp.get(id); return x && x.categoria === 'materia_prima' && (emCascata(dados, pg.ficha_id) || (x.usado_na || 'pesagem') === 'pesagem') && x.baixa_producao !== false && x.controla_estoque !== false; };
  const base = ingredientes(pg, dados);
  const [linhas, setLinhas] = useState(() => base.map((e) => ({ k: Math.random(), produto_id: e.produto_id, quantidade: virg(e.base), unidade: mp.get(e.produto_id)?.unidade_estoque })));
  const mudar = (k, ch) => setLinhas((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  const [ocupado, executar] = useAcao();
  const f = dados.mapa.ficha.get(pg.ficha_id);
  const m = n(mult) || 0;
  const itensAlt = linhas.filter((l) => l.produto_id && n(l.quantidade) > 0).map((l) => ({ produto_id: l.produto_id, quantidade: n(l.quantidade), unidade: l.unidade }));
  const its = alterar ? itensAlt.map((i) => ({ produto_id: i.produto_id, base: i.quantidade * fator(mp.get(i.produto_id), i.unidade) })) : base;
  // o que mudou em relação ao que a engenharia programou (ou à ficha)
  const resumoAlt = alterar ? textoAlteracao({ ficha_id: pg.ficha_id, itens_alterados: itensAlt }, dados) : '';
  async function confirmarBaixa() {
    if (!(m > 0)) return avisar('Informe quantas receitas foram pesadas.', 'erro');
    if (alterar && !itensAlt.length) return avisar('A receita precisa de pelo menos 1 ingrediente.', 'erro');
    // v2.42 (R15): acima do programado avisa e pede o motivo (o banco também exige)
    let acima;
    if (m > pend + 0.0005) {
      acima = await pedirAcima(Number(pg.quantidade), feito, m);
      if (!acima) return;
    }
    const texto = alterar ? `Alterada na pesagem: ${resumoAlt || 'mesmos ingredientes'}.` : pg.itens_alterados ? `Receita alterada (programação): ${textoAlteracao(pg, dados)}.` : '';
    const r = await executar(() => api.rpc('registrar_producao', { p: { programacao_id: pg.id, ficha_id: pg.ficha_id, multiplicador: m,
      alterada: alterar, itens: alterar ? itensAlt : undefined, observacao: [texto, obs].filter(Boolean).join(' '), motivo_acima: acima,
      ...(operador ? { operador_id: operador.id, pin: operador.pin } : {}) } }),
      `Pesado: ${bases(m)} de ${f.nome_base || f.nome}. ${concorda(m, 'Está', 'Estão')} na aba "Na pesagem": envie quando for a hora.`);
    if (r) { await recarregar(); aoFechar(); }
  }
  return html`<${Modal} titulo=${`Pesar · ${f.codigo} ${f.nome}${operador ? ` · ${operador.nome}` : ''}`} aoFechar=${aoFechar} largo
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button>
      <button class="btn btn-pri" disabled=${ocupado || !(m > 0)} onClick=${confirmarBaixa}>${ocupado ? 'Registrando…' : `Pesar ${rec(m)}`}</button>`}>
    <p>Programado <b>${rec(Number(pg.quantidade))}</b> · pesado <b>${rec(feito)}</b> · falta <b>${rec(pend)}</b></p>
    ${pg.itens_alterados && html`<div class="alerta"><b>Receita alterada pela engenharia nesta programação:</b> ${textoAlteracao(pg, dados)}.</div>`}
    ${pg.observacao && html`<p class="nota">Engenharia: ${pg.observacao}</p>`}
    <div class="multiplicador">
      <span>Quantas receitas vai pesar agora?</span>
      <div class="mult-controles">
        <button class="btn btn-sec btn-quadrado" onClick=${() => setMult(virg(Math.max(m - 1, 0)))}>−</button>
        <${Numero} valor=${mult} aoMudar=${setMult} classe="mult" />
        <button class="btn btn-sec btn-quadrado" onClick=${() => setMult(virg(m + 1))}>+</button>
        ${pend > 0 && html`<button class="btn btn-sec btn-peq" onClick=${() => setMult(virg(pend))}>Tudo que falta (${num(pend, 3)})</button>`}
      </div>
    </div>
    <label class="check destaque"><input type="checkbox" checked=${alterar} onChange=${(e) => setAlterar(e.target.checked)} />
      Trocar ingredientes <b>só nesta pesagem</b> (ex.: acabou a farinha tipo A, usar a B; outro melhorador). A ficha técnica e o resto da programação não mudam.</label>
    ${alterar && html`<p class="nota">Quantidades <b>por 1 receita</b>. Ex.: programado 5 → pese 1 com a troca agora e as outras 4 depois, com ou sem troca.</p>
      <div class="linhas-itens">${linhas.map((l) => { const p = mp.get(l.produto_id); return html`<div class="linha-item" key=${l.k}>
        <${Escolher} itens=${dados.produtos.filter((x) => x.ativo && x.categoria === 'materia_prima')} valor=${l.produto_id} rotuloDe=${(x) => `${x.codigo} · ${x.descricao}`}
          detalheDe=${(x) => [x.grupo, x.classificacao && `classificação ${x.classificacao}`, x.marca, `saldo ${qu(dados.mapa.ind.get(x.id)?.saldo || 0, x.unidade_estoque)}`].filter(Boolean).join(' · ')}
          aoMudar=${(id, pr) => mudar(l.k, { produto_id: id, unidade: pr.unidade_estoque })} />
        <${QtdUnidade} produto=${p} valor=${l.quantidade} unidade=${l.unidade} desabilitado=${!p} aoMudar=${(v, u) => mudar(l.k, { quantidade: v, unidade: u })} />
        <button class="btn-icone" title="Retirar" onClick=${() => setLinhas((x) => x.filter((y) => y.k !== l.k))}>✕</button></div>`; })}</div>
      <button class="btn btn-sec btn-peq" onClick=${() => setLinhas((x) => [...x, { k: Math.random(), produto_id: null, quantidade: '', unidade: null }])}>+ Ingrediente</button>
      ${resumoAlt && html`<div class="alerta"><b>Troca:</b> ${resumoAlt}.</div>`}`}
    <h4 class="titulo-secao">Pós a pesar</h4>
    <div class="tabela-rolagem"><table class="tabela"><thead><tr><th>Ingrediente</th><th class="n">Por receita</th><th class="n">Total (× ${num(m, 3)})</th><th class="n">Na pesagem</th></tr></thead>
      <tbody>${its.filter((e) => ehPesagem(e.produto_id)).map((e) => { const p = mp.get(e.produto_id); const sl = pesLocal ? saldoLocal(dados, e.produto_id, pesLocal.id).disponivel : (dados.mapa.ind.get(e.produto_id)?.saldo || 0);
        const total = e.base * m; const falta = total > sl + 0.0001;
        return html`<tr><td data-rotulo="Ingrediente"><b>${p?.descricao}</b></td><td class="n" data-rotulo="Por receita">${qu(e.base, p?.unidade_estoque)}</td>
          <td class="n" data-rotulo="Total"><b>${qu(total, p?.unidade_estoque)}</b></td>
          <td class=${'n' + (falta ? ' texto-vermelho' : '')} data-rotulo="Na pesagem">${qu(sl, p?.unidade_estoque)}${falta ? ' ⚠' : ''}</td></tr>`; })}</tbody></table></div>
    ${its.some((e) => !ehPesagem(e.produto_id)) && html`<p class="nota">Ficam para a masseira (não pesa aqui): ${its.filter((e) => !ehPesagem(e.produto_id)).map((e) => `${mp.get(e.produto_id)?.descricao} ${qu(e.base * m, mp.get(e.produto_id)?.unidade_estoque)}`).join(' · ')}.</p>`}
    <p class="nota"><${Icone} nome="balde" tam=${16} /> Depois de pesar, as bases ficam na pesagem (produção de <b>${diaTexto(pg.data)}</b>). O envio é pelo botão <b>Enviar</b>.</p>
    <${Campo} rotulo="Observação (opcional)"><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} /></${Campo}>
    ${popAcima}
  </${Modal}>`;
}

// Engenharia: confere com a pesagem e finaliza a produção programada
function ModalFinalizar({ pg, feito, prods, aoFechar }) {
  const { dados, recarregar, api, ir } = useApp();
  const [obs, setObs] = useState('');
  const [ocupado, executar] = useAcao();
  const f = dados.mapa.ficha.get(pg.ficha_id);
  const q = Number(pg.quantidade);
  const diferenca = feito < q - 0.0005;
  async function ok() {
    if (diferenca && !obs.trim()) return avisar('Foi feito menos que o programado: explique a diferença na observação.', 'erro');
    const r = await executar(() => api.rpc('finalizar_programacao', { p_id: pg.id, p_obs: obs }), `Produção finalizada: ${f.nome} de ${data(pg.data)}.`);
    if (r !== null) { await recarregar(); aoFechar(); }
  }
  return html`<${Modal} titulo=${`Finalizar produção · ${f.codigo} ${f.nome} · ${data(pg.data)}`} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${ok}>${ocupado ? 'Finalizando…' : 'Confirmar: produção finalizada'}</button>`}>
    <div class="info-grade">
      <div><small>Programado</small><b>${rec(q)}</b></div>
      <div><small>Pesado</small><b>${rec(feito)}</b></div>
      <div><small>Diferença</small><b class=${diferenca ? 'texto-vermelho' : ''}>${rec(Math.max(q - feito, 0))}</b></div>
    </div>
    ${prods.length > 0 && html`<p class="nota">Baixas: ${prods.map((x) => `${num(x.multiplicador, 3)} por ${dados.mapa.perfil.get(x.usuario_id)?.nome || '?'} às ${dataHora(x.data_hora).slice(-5)}${x.alterada ? ' (alterada)' : ''}`).join(' · ')}</p>`}
    ${diferenca ? html`<div class="alerta">Foi pesado menos que o programado. A diferença fica registrada no histórico; se precisar, programe o restante em outro dia.</div>`
      : html`<div class="alerta alerta-ok">Tudo que foi programado foi pesado.</div>`}
    <${Campo} rotulo=${diferenca ? 'Observação (obrigatória)' : 'Observação (opcional)'}><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} placeholder="ex.: conferido com a Nayara; faltou forno" /></${Campo}>
    <p class="nota">Depois de finalizada, a programação não recebe mais pesagens nem alterações. As bateladas em produção precisam ser finalizadas antes (tela <a href="#" onClick=${(e) => { e.preventDefault(); aoFechar(); ir && ir('finalizar'); }}>Finalizar bateladas</a>).</p>
  </${Modal}>`;
}

function DetalheProgramacao({ pg, prods, feito, engenharia, pesagem, aoFechar, aoBaixa, aoEditar, aoFinalizar }) {
  const { dados } = useApp();
  const f = dados.mapa.ficha.get(pg.ficha_id);
  const perfil = (id) => dados.mapa.perfil.get(id);
  const sit = situacao(pg, feito);
  const pend = Math.max(Number(pg.quantidade) - feito, 0);
  const its = ingredientes(pg, dados);
  return html`<${Modal} titulo=${`${f?.codigo} · ${f?.nome} · ${data(pg.data)}`} aoFechar=${aoFechar} largo
    rodape=${html`<span class="espaco"></span>${engenharia && aberta(pg) && html`<button class="btn btn-sec" onClick=${aoEditar}>Editar</button>`}
      ${engenharia && aberta(pg) && (feito > 0 || pg.data < hojeISO()) && html`<button class="btn btn-destaque" onClick=${aoFinalizar}>Finalizar produção</button>`}
      ${pesagem && aberta(pg) && pg.data >= hojeISO() && html`<button class="btn btn-pri" onClick=${aoBaixa}>Pesar</button>`}`}>
    <div class="info-grade">
      <div><small>Programado</small><b>${rec(Number(pg.quantidade))}</b></div>
      <div><small>Pesado</small><b>${rec(feito)}</b></div>
      <div><small>Pendente</small><b>${rec(pend)}</b></div>
      <div><small>Situação</small><span><${Etiqueta} cor=${sit.cor}>${sit.rotulo}</${Etiqueta}></span></div>
      <div><small>Programado por</small><b>${nomeUsuario(perfil(pg.criado_por))}</b></div>
    </div>
    ${pg.situacao === 'cancelada' && html`<div class="alerta">Cancelada: ${pg.cancelado_motivo}</div>`}
    ${pg.finalizada_em && html`<div class="alerta alerta-ok">Finalizada por <b>${nomeUsuario(perfil(pg.finalizada_por))}</b> em ${dataHora(pg.finalizada_em)}${pg.finalizada_obs ? ` · ${pg.finalizada_obs}` : ''}.</div>`}
    ${pg.itens_alterados && html`<div class="alerta"><b>Receita alterada só nesta programação:</b> ${textoAlteracao(pg, dados)}.</div>`}
    ${pg.observacao && html`<p class="nota">${pg.observacao}</p>`}
    <h3>Linha do tempo</h3>
    <${DiarioProgramacao} programacaoId=${pg.id} />
    <h3>Ingredientes</h3>
    <${Tabela} linhas=${its.map((e, i) => ({ ...e, id: i }))} colunas=${[
      { chave: 'p', titulo: 'Ingrediente', render: (e) => dados.mapa.produto.get(e.produto_id)?.descricao },
      { chave: 'base', titulo: 'Por receita', num: true, render: (e) => qu(e.base, dados.mapa.produto.get(e.produto_id)?.unidade_estoque) },
      { chave: 't', titulo: 'Total programado', num: true, render: (e) => qu(e.base * Number(pg.quantidade), dados.mapa.produto.get(e.produto_id)?.unidade_estoque) },
      { chave: 'f', titulo: 'Falta pesar', num: true, render: (e) => qu(e.base * pend, dados.mapa.produto.get(e.produto_id)?.unidade_estoque) },
    ]} />
    <h3>Baixas da pesagem</h3>
    <${Tabela} linhas=${prods} vazio="Nenhuma baixa ainda." ordemInicial=${{ chave: 'id', dir: 1 }} colunas=${[
      { chave: 'id', titulo: 'Data/hora', valor: (p) => p.id, render: (p) => dataHora(p.data_hora) },
      { chave: 'multiplicador', titulo: 'Receitas', num: true, render: (p) => num(p.multiplicador, 3) },
      { chave: 'u', titulo: 'Pesado por', render: (p) => nomeUsuario(perfil(p.usuario_id)) },
      { chave: 'observacao', titulo: 'Observação', render: (p) => html`<small>${p.observacao || ''}</small>` },
    ]} />
    <${UltimaAlteracao} reg=${pg} />
    <${HistoricoAuditoria} tabela="programacoes" id=${pg.id} />
  </${Modal}>`;
}

// Pesagem: manda para as maceiras as bases pesadas que ficaram na pesagem
// v2.29: BALANÇA SOMADA. Vários lançamentos da MESMA massa no mesmo dia (ex.: 50 São Sebastião + 100 a definir) aparecem
// para a balança como uma linha só ("150 bases"). Ao pesar N, o sistema distribui pelos lançamentos na ordem da pesagem
// (um registro por lançamento, cada um com a operadora). O que passar do total vai para o último lançamento.
export function ModalBaixaGrupo({ linhas, feito, operador, aoFechar, aoTrocar }) {
  const { dados, recarregar, api } = useApp();
  const [pedirAcima, popAcima] = useAcima();
  const mp = dados.mapa.produto;
  const pg = linhas[0];
  const f = dados.mapa.ficha.get(pg.ficha_id);
  const faltaDe = (x) => Math.max(Number(x.quantidade) - feito(x), 0);
  const total = linhas.reduce((t, x) => t + faltaDe(x), 0);
  const [mult, setMult] = useState('1');
  const [obs, setObs] = useState('');
  const [ocupado, executar] = useAcao();
  const m = n(mult) || 0;
  const pesLocal = localTipo(dados, 'pesagem');
  const ehPesagem = (id) => { const x = mp.get(id); return x && x.categoria === 'materia_prima' && (emCascata(dados, pg.ficha_id) || (x.usado_na || 'pesagem') === 'pesagem') && x.baixa_producao !== false && x.controla_estoque !== false; };
  const its = ingredientes(pg, dados);
  async function confirmarBaixa() {
    if (!(m > 0)) return avisar('Informe quantas bases foram pesadas.', 'erro');
    let acima;   // v2.42 (R15)
    if (m > total + 0.0005) {
      acima = await pedirAcima(linhas.reduce((t, x) => t + Number(x.quantidade), 0), linhas.reduce((t, x) => t + feito(x), 0), m);
      if (!acima) return;
    }
    let resto = m; const partes = [];   // distribui pelos lançamentos, na ordem da pesagem
    linhas.forEach((x, i) => { if (resto <= 0.00001) return; const q = i === linhas.length - 1 ? resto : Math.min(resto, faltaDe(x)); if (q > 0.00001) { partes.push([x, q]); resto -= q; } });
    let ok = true;
    for (const [x, q] of partes) {
      const r = await executar(() => api.rpc('registrar_producao', { p: { programacao_id: x.id, ficha_id: x.ficha_id, multiplicador: Math.round(q * 10000) / 10000,
        alterada: false, observacao: obs || undefined, motivo_acima: acima, ...(operador ? { operador_id: operador.id, pin: operador.pin } : {}) } }));
      if (r === null) { ok = false; break; }
    }
    await recarregar();
    if (ok) { avisar(`Pesado: ${bases(m)} de ${f.nome_base || f.nome}. ${concorda(m, 'Está', 'Estão')} na aba "Na pesagem": envie quando for a hora.`); aoFechar(); }
  }
  return html`<${Modal} titulo=${`Pesar · ${f.nome_base || f.nome}${operador ? ` · ${operador.nome}` : ''}`} aoFechar=${aoFechar} largo
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button>
      <button class="btn btn-pri" disabled=${ocupado || !(m > 0)} onClick=${confirmarBaixa}>${ocupado ? 'Registrando…' : `Pesar ${rec(m)}`}</button>`}>
    <p>Falta pesar <b>${rec(total)}</b> desta base.</p>
    <div class="multiplicador">
      <span>Quantas bases vai pesar agora?</span>
      <div class="mult-controles">
        <button class="btn btn-sec btn-quadrado" onClick=${() => setMult(virg(Math.max(m - 1, 0)))}>−</button>
        <${Numero} valor=${mult} aoMudar=${setMult} classe="mult" />
        <button class="btn btn-sec btn-quadrado" onClick=${() => setMult(virg(m + 1))}>+</button>
        ${total > 0 && html`<button class="btn btn-sec btn-peq" onClick=${() => setMult(virg(total))}>Tudo que falta (${num(total, 3)})</button>`}
      </div>
    </div>
    <h4 class="titulo-secao">Pós a pesar</h4>
    <div class="tabela-rolagem"><table class="tabela"><thead><tr><th>Ingrediente</th><th class="n">Por base</th><th class="n">Total (× ${num(m, 3)})</th><th class="n">Na pesagem</th></tr></thead>
      <tbody>${its.filter((e) => ehPesagem(e.produto_id)).map((e) => { const p = mp.get(e.produto_id); const sl = pesLocal ? saldoLocal(dados, e.produto_id, pesLocal.id).disponivel : (dados.mapa.ind.get(e.produto_id)?.saldo || 0);
        const t = e.base * m; const falta = t > sl + 0.0001;
        return html`<tr><td data-rotulo="Ingrediente"><b>${p?.descricao}</b></td><td class="n" data-rotulo="Por base">${qu(e.base, p?.unidade_estoque)}</td>
          <td class="n" data-rotulo="Total"><b>${qu(t, p?.unidade_estoque)}</b></td>
          <td class=${'n' + (falta ? ' texto-vermelho' : '')} data-rotulo="Na pesagem">${qu(sl, p?.unidade_estoque)}${falta ? ' ⚠' : ''}</td></tr>`; })}</tbody></table></div>
    <p class="nota"><${Icone} nome="balde" tam=${16} /> As bases ficam na pesagem (produção de <b>${diaTexto(pg.data)}</b>). O envio é pelo botão <b>Enviar</b>.</p>
    <${Campo} rotulo="Observação (opcional)"><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} /></${Campo}>
    <p class="nota">Precisa trocar um ingrediente? <button class="btn-link" onClick=${aoTrocar}>Pesar com troca de ingrediente</button></p>
    ${popAcima}
  </${Modal}>`;
}

// Etapas da programação em miniatura (a pesar → finalizado)
function EtapasMini({ f }) {
  if (!f) return html`<small class="texto-cinza">–</small>`;
  const vis = ETAPAS.filter((e) => Number(f[e.id]) > 0.0001);
  if (!vis.length) return html`<small class="texto-cinza">–</small>`;
  return html`<span class="etapas-mini">${vis.map((e) => html`<span class="em-chip" style=${`--c:${e.cor}`} title=${e.titulo}>${num(f[e.id], Number(f[e.id]) % 1 ? 1 : 0)} ${e.curto || e.titulo}</span>`)}</span>`;
}

// Programado × produzido em um período (com exportação)
function ProgramacaoPeriodo({ aoAbrirDia }) {
  const { dados } = useApp();
  const h = hojeISO();
  const [de, setDe] = useState(h);
  useHistorico(de);
  const [ate, setAte] = useState(somarDias(h, 1));
  const progs = dados.programacoes.filter((p) => p.data >= de && p.data <= ate && p.situacao === 'ativa');
  const fluxo = useFluxo(de, ate);
  const filtros = (acoes) => html`<div class="filtros filtros-com-acoes">
    <label class="campo-inline">De <input class="entrada" type="date" value=${de} onChange=${(e) => setDe(e.target.value)} /></label>
    <label class="campo-inline">até <input class="entrada" type="date" value=${ate} onChange=${(e) => setAte(e.target.value)} /></label>
    <span class="chips">
      <button class="chip" onClick=${() => { setDe(h); setAte(somarDias(h, 1)); }}>Hoje e amanhã</button>
      <button class="chip" onClick=${() => { setDe(somarDias(h, -6)); setAte(h); }}>Últimos 7 dias</button>
      <button class="chip" onClick=${() => { setDe(h.slice(0, 8) + '01'); setAte(h); }}>Este mês</button>
      <button class="chip" onClick=${() => { setDe(h); setAte(somarDias(h, 6)); }}>Próximos 7 dias</button>
    </span>${acoes && html`<div class="filtros-acoes">${acoes}</div>`}</div>`;
  if (!fluxo) return html`${filtros()}<${Carregando} />`;
  const fm = new Map((fluxo.fluxo || []).map((x) => [x.programacao_id, Number(x.pesado || 0)]));
  const ficha = (id) => dados.mapa.ficha.get(id);
  const linhas = progs.map((p) => ({ ...p, feito: fm.get(p.id) || 0, sit: situacao(p, fm.get(p.id) || 0) })).sort((a, b) => a.data.localeCompare(b.data) || String(ficha(a.ficha_id)?.codigo).localeCompare(String(ficha(b.ficha_id)?.codigo)));
  const pend = (p) => Math.max(Number(p.quantidade) - p.feito, 0);
  const tP = linhas.reduce((s, p) => s + Number(p.quantidade), 0), tF = linhas.reduce((s, p) => s + Math.min(p.feito, Number(p.quantidade)), 0);
  const cols = [
    { titulo: 'Dia', valor: (p) => data(p.data) }, { titulo: 'Código', valor: (p) => ficha(p.ficha_id)?.codigo }, { titulo: 'Receita', valor: (p) => ficha(p.ficha_id)?.nome, largura: 30 },
    { titulo: 'Programado', valor: (p) => Number(p.quantidade), num: true }, { titulo: 'Produzido', valor: (p) => p.feito, num: true },
    { titulo: 'Pendente', valor: pend, num: true }, { titulo: 'Situação', valor: (p) => p.sit.rotulo },
    { titulo: 'Alteração', valor: (p) => (p.itens_alterados ? 'sim' : '') }, { titulo: 'Observação', valor: (p) => p.observacao, largura: 35 },
  ];
  return html`${filtros(html`<${Exportar} tabela="producao.programacaoperiodo" titulo="Programação de produção" filtros=${`${data(de)} a ${data(ate)}`} arquivo=${`programacao-${de}-a-${ate}`} colunas=${cols} linhas=${linhas}
      totais=${['TOTAL', '', '', num(tP, 3), num(tF, 3), num(Math.max(tP - tF, 0), 3), '', '', '']} />`)}
    <div class="cartoes">
      <${Cartao} titulo="Programado" valor=${rec(tP)} /><${Cartao} titulo="Produzido" valor=${rec(tF)} sub=${tP ? `${num((tF / tP) * 100, 0)}% atendido` : '–'} />
      <${Cartao} titulo="Pendente" valor=${rec(Math.max(tP - tF, 0))} cor=${tP - tF > 0 ? 'c-laranja' : ''} />
    </div>
    <${Tabela} id="producao.programacaoperiodo" linhas=${linhas} aoClicar=${(p) => aoAbrirDia(p.data)} vazio="Nada programado neste período." colunas=${[
      { chave: 'data', titulo: 'Dia', render: (p) => rotuloDia(p.data) },
      { chave: 'r', titulo: 'Receita', valor: (p) => ficha(p.ficha_id)?.nome, render: (p) => html`<b>${ficha(p.ficha_id)?.codigo} · ${ficha(p.ficha_id)?.nome}</b>${p.itens_alterados ? html` <${Etiqueta} cor="laranja">alterada</${Etiqueta}>` : ''}` },
      { chave: 'quantidade', titulo: 'Programado', num: true, valor: (p) => Number(p.quantidade), render: (p) => num(p.quantidade, 3) },
      { chave: 'feito', titulo: 'Produzido', num: true, render: (p) => num(p.feito, 3) },
      { chave: 'pend', titulo: 'Pendente', num: true, valor: pend, render: (p) => num(pend(p), 3) },
      { chave: 'sit', titulo: 'Situação', valor: (p) => p.sit.rotulo, render: (p) => html`<${Etiqueta} cor=${p.sit.cor}>${p.sit.rotulo}</${Etiqueta}>` },
    ]} />`;
}

// =====================================================================
// SAÍDAS DA PRODUÇÃO (só o que a pesagem tirou: receitas e avulsas)
// =====================================================================
export function TelaSaidasProducao() {
  const { dados, api } = useApp();
  const h = hojeISO();
  const [de, setDe] = useState(h);
  useHistorico(de);
  const [ate, setAte] = useState(h);
  const [aba, setAba] = useState('resumo');
  const [movs, setMovs] = useState(null);
  const prods = useProducoes(de, ate, null);
  const mudou = useFiltroMudou([de, ate]);
  useEffect(() => {
    let vivo = true; if (mudou()) setMovs(null);
    api.listar('movimentos', { desde: inicioDia(de), ate: inicioDia(somarDias(ate, 1)), em: { tipo: ['saida_receita', 'saida_avulsa', 'correcao'] } })
      .then((l) => vivo && setMovs(l)).catch((e) => { avisar(mensagemErro(e), 'erro'); if (vivo) setMovs([]); });
    return () => { vivo = false; };
  }, [de, ate, dados.carregadoEm]);

  const barra = (acoes) => html`<div class="filtros filtros-com-acoes">
    <label class="campo-inline">De <input class="entrada" type="date" value=${de} onChange=${(e) => setDe(e.target.value)} /></label>
    <label class="campo-inline">até <input class="entrada" type="date" value=${ate} onChange=${(e) => setAte(e.target.value)} /></label>
    <span class="chips">
      <button class=${'chip' + (de === h && ate === h ? ' ativo' : '')} aria-pressed=${!!(de === h && ate === h)} onClick=${() => { setDe(h); setAte(h); }}>Hoje</button>
      <button class="chip" onClick=${() => { setDe(somarDias(h, -1)); setAte(somarDias(h, -1)); }}>Ontem</button>
      <button class="chip" onClick=${() => { setDe(somarDias(h, -6)); setAte(h); }}>7 dias</button>
      <button class="chip" onClick=${() => { setDe(h.slice(0, 8) + '01'); setAte(h); }}>Este mês</button>
    </span>${acoes && html`<div class="filtros-acoes">${acoes}</div>`}</div>`;
  const corpo = !prods || !movs ? html`${barra()}<${Carregando} />` : html`<${SaidasProducaoConteudo} barra=${barra} aba=${aba} de=${de} ate=${ate} prods=${prods.filter((p) => diaLocal(p.data_hora) >= de && diaLocal(p.data_hora) <= ate)} movs=${movs} />`;
  return html`
    <${Cabecalho} titulo="Saídas da produção"  ajuda="Só o que saiu na pesagem para produzir: receitas feitas e saídas avulsas de matéria-prima" />
    <${Abas} abas=${[{ id: 'resumo', icone: 'fichas', titulo: 'Resumo por receita' }, { id: 'lancamentos', icone: 'balanca', titulo: 'Receitas pesadas' }, { id: 'avulsas', icone: 'saidas', titulo: 'Saídas avulsas' }, { id: 'consumo', icone: 'balde', titulo: 'Matéria-prima consumida' }]}
      ativa=${aba} aoMudar=${setAba} />
    ${corpo}`;
}

function SaidasProducaoConteudo({ aba, de, ate, prods, movs, barra }) {
  const { dados, podeFazer, papeis } = useApp();
  const verCusto = podeFazer('custos') || papeis.includes('diretoria');   // custo não aparece para engenharia/pesagem
  const [aberta, setAberta] = useState(null);
  const ficha = (id) => dados.mapa.ficha.get(id);
  const perfil = (id) => dados.mapa.perfil.get(id);
  const prod = (id) => dados.mapa.produto.get(id);
  const periodo = de === ate ? data(de) : `${data(de)} a ${data(ate)}`;
  // correções valem junto com o lançamento original
  const porId = new Map(movs.map((m) => [m.id, m]));
  const origem = (m) => (m.tipo === 'correcao' ? porId.get(m.corrige_id) : m);
  const validos = movs.filter((m) => origem(m) && ['saida_receita', 'saida_avulsa'].includes(origem(m).tipo));
  const movsProd = (pid) => validos.filter((m) => origem(m).producao_id === pid);
  const custo = (pid) => -movsProd(pid).reduce((s, m) => s + Number(m.valor), 0);

  if (aba === 'resumo') {
    const g = new Map();
    for (const p of prods) {
      const x = g.get(p.ficha_id) || { id: p.ficha_id, receitas: 0, lanc: 0, alt: 0, custo: 0, prog: 0, foraProg: 0 };
      x.receitas += Number(p.multiplicador); x.lanc += 1; if (p.alterada) x.alt += 1; x.custo += custo(p.id); if (!p.programacao_id) x.foraProg += Number(p.multiplicador);
      g.set(p.ficha_id, x);
    }
    for (const pg of dados.programacoes.filter((p) => p.situacao === 'ativa' && p.data >= de && p.data <= ate)) {
      const x = g.get(pg.ficha_id) || { id: pg.ficha_id, receitas: 0, lanc: 0, alt: 0, custo: 0, prog: 0, foraProg: 0 };
      x.prog += Number(pg.quantidade); g.set(pg.ficha_id, x);
    }
    const linhas = [...g.values()].sort((a, b) => b.receitas - a.receitas);
    const tR = linhas.reduce((s, x) => s + x.receitas, 0), tC = linhas.reduce((s, x) => s + x.custo, 0), tP = linhas.reduce((s, x) => s + x.prog, 0);
    const avulsas = validos.filter((m) => origem(m).tipo === 'saida_avulsa');
    const cols = [{ titulo: 'Código', valor: (x) => ficha(x.id)?.codigo }, { titulo: 'Receita', valor: (x) => ficha(x.id)?.nome, largura: 30 },
      { titulo: 'Receitas feitas', valor: (x) => x.receitas, num: true }, { titulo: 'Programado', valor: (x) => x.prog, num: true },
      { titulo: 'Fora da programação', valor: (x) => x.foraProg, num: true }, { titulo: 'Lançamentos', valor: (x) => x.lanc, num: true },
      { titulo: 'Com alteração', valor: (x) => x.alt, num: true }, { titulo: 'Custo', valor: (x) => Math.round(x.custo * 100) / 100, texto: (x) => moeda(x.custo), num: true }];
    return html`
      ${barra(html`<${ExportarC} verCusto=${verCusto} titulo="Saídas da produção — resumo por receita" filtros=${periodo} arquivo=${`saidas-producao-resumo-${de}-a-${ate}`} colunas=${cols} linhas=${linhas}
        totais=${['TOTAL', '', num(tR, 3), num(tP, 3), '', '', '', moeda(tC)]} />`)}
      <div class="cartoes">
        <${Cartao} titulo="Receitas feitas" valor=${rec(tR)} sub=${pl(prods.length, 'lançamento', 'lançamentos')} />
        <${Cartao} titulo="Programado no período" valor=${rec(tP)} sub=${tP ? `${num((Math.min(tR, tP) / tP) * 100, 0)}% atendido` : '–'} />
        ${verCusto && html`<${Cartao} titulo="Custo da matéria-prima" valor=${moeda(tC)} sub="pelas receitas" />`}
        <${Cartao} titulo="Saídas avulsas" valor=${avulsas.length} sub=${verCusto ? moeda(Math.abs(avulsas.reduce((s, m) => s + Number(m.valor), 0))) : ''} cor=${avulsas.length ? 'c-laranja' : ''} />
      </div>
      <${TabelaC} verCusto=${verCusto} linhas=${linhas} vazio="Nenhuma receita pesada neste período." colunas=${[
        { chave: 'r', titulo: 'Receita', valor: (x) => ficha(x.id)?.nome, render: (x) => html`<b>${ficha(x.id)?.codigo} · ${ficha(x.id)?.nome}</b>` },
        { chave: 'receitas', titulo: 'Feitas', num: true, render: (x) => html`<b>${num(x.receitas, 3)}</b>` },
        { chave: 'prog', titulo: 'Programado', num: true, render: (x) => (x.prog ? num(x.prog, 3) : '–') },
        { chave: 'foraProg', titulo: 'Fora da prog.', num: true, render: (x) => (x.foraProg ? num(x.foraProg, 3) : '–') },
        { chave: 'lanc', titulo: 'Lançamentos', num: true },
        { chave: 'alt', titulo: 'Alteradas', num: true, render: (x) => (x.alt ? html`<${Etiqueta} cor="laranja">${x.alt}</${Etiqueta}>` : '–') },
        { chave: 'custo', titulo: 'Custo', num: true, render: (x) => moeda(x.custo) },
      ]} />`;
  }

  if (aba === 'lancamentos') {
    const cols = [{ titulo: 'Data/hora', valor: (p) => dataHora(p.data_hora) }, { titulo: 'Código', valor: (p) => ficha(p.ficha_id)?.codigo }, { titulo: 'Receita', valor: (p) => ficha(p.ficha_id)?.nome, largura: 30 },
      { titulo: 'Receitas', valor: (p) => Number(p.multiplicador), num: true }, { titulo: 'Alterada', valor: (p) => (p.alterada ? 'sim' : '') },
      { titulo: 'Programação', valor: (p) => (p.programacao_id ? 'sim' : 'fora') }, { titulo: 'Pesado por', valor: (p) => nomeUsuario(perfil(p.usuario_id)), largura: 28 },
      { titulo: 'Custo', valor: (p) => Math.round(custo(p.id) * 100) / 100, texto: (p) => moeda(custo(p.id)), num: true }, { titulo: 'Observação', valor: (p) => p.observacao, largura: 45 }];
    const abas = () => [{ nome: 'Receitas pesadas', colunas: cols, linhas: prods },
      { nome: 'Ingredientes', linhas: prods.flatMap((p) => movsProd(p.id).map((m) => ({ p, m }))), colunas: [
        { titulo: 'Data/hora', valor: (x) => dataHora(x.p.data_hora) }, { titulo: 'Receita', valor: (x) => ficha(x.p.ficha_id)?.nome }, { titulo: 'Ingrediente', valor: (x) => prod(x.m.produto_id)?.descricao },
        { titulo: 'Quantidade', valor: (x) => -Number(x.m.quantidade) }, { titulo: 'Unid.', valor: (x) => prod(x.m.produto_id)?.unidade_estoque },
        { titulo: 'Custo', valor: (x) => -Number(x.m.valor) }, { titulo: 'Tipo', valor: (x) => (x.m.tipo === 'correcao' ? 'correção' : '') }] }];
    return html`
      ${barra(html`<${ExportarC} verCusto=${verCusto} titulo="Receitas pesadas" filtros=${periodo} arquivo=${`receitas-pesadas-${de}-a-${ate}`} colunas=${cols} linhas=${prods} abas=${abas} />`)}
      <${TabelaC} verCusto=${verCusto} linhas=${prods} aoClicar=${setAberta} ordemInicial=${{ chave: 'id', dir: -1 }} vazio="Nenhuma receita pesada neste período." colunas=${[
        { chave: 'id', titulo: 'Data/hora', valor: (p) => p.id, render: (p) => dataHora(p.data_hora) },
        { chave: 'r', titulo: 'Receita', valor: (p) => ficha(p.ficha_id)?.nome, render: (p) => html`<b>${ficha(p.ficha_id)?.codigo} · ${ficha(p.ficha_id)?.nome}</b>
          ${p.alterada ? html` <${Etiqueta} cor="laranja">alterada</${Etiqueta}>` : ''}${!p.programacao_id ? html` <${Etiqueta} cor="cinza">fora da programação</${Etiqueta}>` : ''}` },
        { chave: 'multiplicador', titulo: 'Receitas', num: true, render: (p) => num(p.multiplicador, 3) },
        { chave: 'u', titulo: 'Pesado por', valor: (p) => perfil(p.usuario_id)?.nome, render: (p) => nomeUsuario(perfil(p.usuario_id)) },
        { chave: 'c', titulo: 'Custo', num: true, valor: (p) => custo(p.id), render: (p) => moeda(custo(p.id)) },
      ]} />
      ${aberta && html`<${Modal} titulo=${`${ficha(aberta.ficha_id)?.nome} · ${rec(Number(aberta.multiplicador))} · ${dataHora(aberta.data_hora)}`} aoFechar=${() => setAberta(null)} largo>
        <p>Pesado por <b>${nomeUsuario(perfil(aberta.usuario_id))}</b>${aberta.alterada ? html` · <${Etiqueta} cor="laranja">receita alterada</${Etiqueta}>` : ''}
          ${!aberta.programacao_id ? html` · <${Etiqueta} cor="cinza">fora da programação</${Etiqueta}>` : ''}</p>
        ${aberta.observacao && html`<p class="nota">${aberta.observacao}</p>`}
        <${TabelaC} verCusto=${verCusto} linhas=${movsProd(aberta.id)} colunas=${[
          { chave: 'p', titulo: 'Ingrediente usado', render: (m) => html`${prod(m.produto_id)?.descricao}${m.tipo === 'correcao' ? html` <${Etiqueta} cor="roxo">correção</${Etiqueta}>` : ''}` },
          { chave: 'quantidade', titulo: 'Quantidade', num: true, render: (m) => qu(-m.quantidade, prod(m.produto_id)?.unidade_estoque) },
          { chave: 'valor', titulo: 'Custo', num: true, render: (m) => moeda(-m.valor) },
        ]} />
      </${Modal}>`}`;
  }

  if (aba === 'avulsas') {
    const lista = validos.filter((m) => origem(m).tipo === 'saida_avulsa');
    const cols = [{ titulo: 'Data/hora', valor: (m) => dataHora(m.data_hora) }, { titulo: 'Código', valor: (m) => prod(m.produto_id)?.codigo }, { titulo: 'Produto', valor: (m) => prod(m.produto_id)?.descricao, largura: 32 },
      { titulo: 'Quantidade', valor: (m) => -Number(m.quantidade), num: true }, { titulo: 'Unid.', valor: (m) => prod(m.produto_id)?.unidade_estoque },
      { titulo: 'Custo', valor: (m) => -Number(m.valor), texto: (m) => moeda(-m.valor), num: true }, { titulo: 'Quem', valor: (m) => nomeUsuario(perfil(m.usuario_id)), largura: 28 },
      { titulo: 'Justificativa', valor: (m) => (m.tipo === 'correcao' ? `Correção: ${m.motivo || ''}` : m.observacao), largura: 45 }];
    return html`
      ${barra(html`<${ExportarC} verCusto=${verCusto} titulo="Saídas avulsas da pesagem" filtros=${periodo} arquivo=${`saidas-avulsas-${de}-a-${ate}`} colunas=${cols} linhas=${lista} />`)}
      <${TabelaC} verCusto=${verCusto} linhas=${lista} ordemInicial=${{ chave: 'id', dir: -1 }} vazio="Nenhuma saída avulsa neste período." colunas=${[
        { chave: 'id', titulo: 'Data/hora', valor: (m) => m.id, render: (m) => dataHora(m.data_hora) },
        { chave: 'p', titulo: 'Produto', valor: (m) => prod(m.produto_id)?.descricao, render: (m) => html`<b>${prod(m.produto_id)?.descricao}</b>${m.tipo === 'correcao' ? html` <${Etiqueta} cor="roxo">correção</${Etiqueta}>` : ''}` },
        { chave: 'quantidade', titulo: 'Quantidade', num: true, valor: (m) => -m.quantidade, render: (m) => qu(-m.quantidade, prod(m.produto_id)?.unidade_estoque) },
        { chave: 'valor', titulo: 'Custo', num: true, valor: (m) => -m.valor, render: (m) => moeda(-m.valor) },
        { chave: 'u', titulo: 'Quem', render: (m) => nomeUsuario(perfil(m.usuario_id)) },
        { chave: 'observacao', titulo: 'Justificativa', render: (m) => html`<small class="quebra">${m.tipo === 'correcao' ? `Correção: ${m.motivo || ''}` : m.observacao}</small>` },
      ]} />`;
  }

  // consumo de matéria-prima (receitas + avulsas, já com correções)
  const g = new Map();
  for (const m of validos) {
    const t = origem(m).tipo;
    const x = g.get(m.produto_id) || { id: m.produto_id, receita: 0, avulsa: 0, valor: 0 };
    if (t === 'saida_receita') x.receita += -Number(m.quantidade); else x.avulsa += -Number(m.quantidade);
    x.valor += -Number(m.valor); g.set(m.produto_id, x);
  }
  const linhas = [...g.values()].sort((a, b) => b.valor - a.valor);
  const un = (x) => prod(x.id)?.unidade_estoque;
  const cols = [{ titulo: 'Código', valor: (x) => prod(x.id)?.codigo }, { titulo: 'Matéria-prima', valor: (x) => prod(x.id)?.descricao, largura: 32 },
    { titulo: 'Classificação', valor: (x) => prod(x.id)?.classificacao }, { titulo: 'Pelas receitas', valor: (x) => Math.round(x.receita * 1000) / 1000, num: true },
    { titulo: 'Avulsas', valor: (x) => Math.round(x.avulsa * 1000) / 1000, num: true }, { titulo: 'Total', valor: (x) => Math.round((x.receita + x.avulsa) * 1000) / 1000, num: true },
    { titulo: 'Unid.', valor: un }, { titulo: 'Custo', valor: (x) => Math.round(x.valor * 100) / 100, texto: (x) => moeda(x.valor), num: true }];
  const tV = linhas.reduce((s, x) => s + x.valor, 0);
  return html`
      ${barra(html`<${ExportarC} verCusto=${verCusto} titulo="Matéria-prima consumida na produção" filtros=${periodo} arquivo=${`consumo-producao-${de}-a-${ate}`} colunas=${cols} linhas=${linhas}
      totais=${['TOTAL', '', '', '', '', '', '', moeda(tV)]} />`)}
    <${TabelaC} verCusto=${verCusto} linhas=${linhas} vazio="Nenhum consumo neste período." colunas=${[
      { chave: 'cod', titulo: 'Código', valor: (x) => prod(x.id)?.codigo, render: (x) => prod(x.id)?.codigo }, { chave: 'p', titulo: 'Matéria-prima', valor: (x) => prod(x.id)?.descricao, render: (x) => html`<b>${prod(x.id)?.descricao}</b>`, classe: 'col-desc' }, { chave: 'classif', titulo: 'Classif.', valor: (x) => prod(x.id)?.classificacao || '', render: (x) => prod(x.id)?.classificacao || '–' },
      { chave: 'receita', titulo: 'Pelas receitas', num: true, render: (x) => qu(x.receita, un(x)) },
      { chave: 'avulsa', titulo: 'Avulsas', num: true, render: (x) => (x.avulsa ? qu(x.avulsa, un(x)) : '–') },
      { chave: 't', titulo: 'Total', num: true, valor: (x) => x.receita + x.avulsa, render: (x) => html`<b>${qu(x.receita + x.avulsa, un(x))}</b>` },
      { chave: 'valor', titulo: 'Custo', num: true, render: (x) => moeda(x.valor) },
    ]} />`;
}
