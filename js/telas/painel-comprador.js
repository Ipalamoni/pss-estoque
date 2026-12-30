// =====================================================================
// PAINEL DO COMPRADOR (v2.32) — a mesa de trabalho de quem compra:
//   o que vai faltar, o que já está resolvido (pedido a caminho) e o que está sobrando.
// Números do mesmo cálculo da Posição de estoque (calc.js: consumo médio, prazo real de entrega,
// mínimo, sugestão de compra) + os pedidos em aberto. Não grava nada.
// =====================================================================
import { html, useState, useMemo, useApp, Cabecalho, Cartao, Etiqueta, Tabela, Busca, Filtros, MultiEscolha, casaVarios, Vazio, useFiltroSalvo } from '../ui.js';
import { CATEGORIAS, CATEGORIAS_CADASTRO, num, moeda, data, hojeISO, somarDias, diasEntre, pl, qu, qtdDupla, numeroPedido, contem, veValores, diaLocal } from '../util.js';
import { Exportar } from '../exportar.js';
import { Icone } from '../icones.js';
import { AvisoRecebimentos } from '../resumos.js';

const HORIZONTE_BARRA = 45;     // a barra de cobertura vai de 0 a 45 dias
const SOBRANDO_DIAS = 90;       // mais de 90 dias de estoque = dinheiro parado
const PARADO_DIAS = 60;         // sem saída há mais de 60 dias

// FARINHA: vale o GRUPO do cadastro, exatamente "Farinha" (as farinhas da masseira, Farinha 1 a 5); a descrição
// ("Farinha…") só conta para produto sem grupo. Decisão do dono (30/11): soja e fubá foram para "Ingrediente" e a
// integral para o grupo "Farinha integral" (continua farinha no resto do sistema, só não entra neste bloco).
export const ehFarinha = (p) => p.categoria === 'materia_prima' && (p.grupo ? p.grupo.trim().toLowerCase() === 'farinha' : /^farinha/i.test(p.descricao || ''));

// situação do pedido em relação ao estoque
const PEDIDO = {
  a_tempo:  { cor: 'verde',    icone: '✔', rotulo: 'Pedido a tempo' },
  tarde:    { cor: 'laranja',  icone: '⚠', rotulo: 'Pedido chega tarde' },
  atrasado: { cor: 'vermelho', icone: '✖', rotulo: 'Pedido atrasado' },
  sem_data: { cor: 'azul',     icone: '?', rotulo: 'Pedido sem previsão' },
  sem:      { cor: 'vermelho', icone: '✖', rotulo: 'Sem pedido' },
};
const RISCO = {
  zerado: { cor: 'vermelho-escuro', rotulo: 'Zerado' },
  abaixo: { cor: 'laranja', rotulo: 'Abaixo do mínimo' },
  falta:  { cor: 'vermelho', rotulo: 'Vai acabar antes de chegar' },
  ok:     { cor: 'verde', rotulo: 'OK' },
  sem_minimo: { cor: 'cinza', rotulo: 'Sem mínimo' },
};
const SINAIS = [
  ['acao', 'Tudo que pede ação'], ['zerado_sem', 'Zerados sem pedido'], ['zerado_com', 'Zerados com pedido'],
  ['abaixo_sem', 'Abaixo do mínimo sem pedido'], ['abaixo_com', 'Abaixo do mínimo com pedido'], ['falta', 'Vai faltar antes de chegar'],
  ['atrasado', 'Com pedido atrasado'],
];

const curta = (v) => { const a = Math.abs(v); return a >= 1e6 ? `R$ ${num(v / 1e6, 1)} mi` : a >= 1e4 ? `R$ ${num(v / 1e3, 0)} mil` : a >= 1e3 ? `R$ ${num(v / 1e3, 1)} mil` : `R$ ${num(v, 0)}`; };
const dias = (v) => (v === null || v === undefined ? '–' : v >= 999 ? '999+' : num(v, v < 10 ? 1 : 0));

// ---------------------------------------------------------------------
export function calcularComprador(dados, hoje = hojeISO()) {
  // pedidos em aberto, item a item, por produto (o que ainda falta chegar)
  const pend = new Map();
  const pedidosAbertos = dados.pedidos.filter((p) => p.status === 'aberto' || p.status === 'parcial');
  for (const pe of pedidosAbertos) {
    const itens = dados.mapa?.itensPedido ? (dados.mapa.itensPedido.get(pe.id) || []) : dados.pedidoItens.filter((i) => i.pedido_id === pe.id);
    for (const i of itens) {
      const falta = Math.max(0, Number(i.quantidade_base) - Number(i.qtd_recebida_base));
      if (!(falta > 0)) continue;
      const l = pend.get(i.produto_id) || [];
      l.push({ pedido: pe, falta, previsao: pe.previsao_entrega || null, atrasado: !!pe.previsao_entrega && pe.previsao_entrega < hoje });
      pend.set(i.produto_id, l);
    }
  }
  const itens = dados.ind.filter((p) => p.ativo && !p.de_terceiros && p.controla_estoque !== false && CATEGORIAS_CADASTRO.includes(p.categoria)).map((p) => {
    const peds = (pend.get(p.id) || []).sort((a, b) => String(a.previsao || '9999').localeCompare(String(b.previsao || '9999')));
    const prox = peds[0] || null;
    const caminho = peds.reduce((s, x) => s + x.falta, 0);
    const consome = p.media_dia > 0;
    const acabaEm = consome ? somarDias(hoje, Math.max(0, Math.floor(p.cobertura))) : null;
    let pedido = 'sem';
    let diasSemEstoque = 0;
    if (prox) {
      if (!prox.previsao) pedido = 'sem_data';
      else if (prox.atrasado) pedido = 'atrasado';
      else if (acabaEm && prox.previsao > acabaEm) { pedido = 'tarde'; diasSemEstoque = diasEntre(acabaEm, prox.previsao); }
      else pedido = 'a_tempo';
    }
    const zerado = p.saldo <= 0;
    const abaixo = !zerado && p.min_ref !== null && p.saldo <= p.min_ref;
    // vai acabar antes de chegar: o pedido chega tarde, ou não há pedido e o estoque dura menos que o prazo do fornecedor
    const falta = !zerado && consome && (pedido === 'tarde' || pedido === 'atrasado' || (pedido === 'sem' && p.cobertura <= p.prazo));
    const risco = zerado ? 'zerado' : falta ? 'falta' : abaixo ? 'abaixo' : p.min_ref === null ? 'sem_minimo' : 'ok';
    const comPed = pedido !== 'sem';
    // urgência (para ordenar a lista): o que vai parar a produção primeiro
    const urg = zerado ? (comPed && pedido === 'a_tempo' ? 3 : comPed ? 1 : 0) : falta ? 2 : abaixo ? (comPed ? 5 : 4) : 9;
    const parado = p.saldo > 0 && p.dias_historico >= PARADO_DIAS && (!p.ultima_saida || diasEntre(diaLocal(p.ultima_saida), hoje) > PARADO_DIAS);
    const sobrando = p.saldo > 0 && ((consome && p.cobertura > SOBRANDO_DIAS) || parado);
    const consumoValor = p.media_dia * p.custo_medio;
    return { ...p, peds, prox, caminho, acabaEm, pedido, diasSemEstoque, zerado, abaixo, falta, risco, comPed, urg, parado, sobrando, consumoValor,
      acao: zerado || abaixo || falta || pedido === 'atrasado' };
  });

  const contar = (f) => itens.filter(f).length;
  const sinais = {
    zerado_sem: contar((p) => p.zerado && !p.comPed), zerado_com: contar((p) => p.zerado && p.comPed),
    abaixo_sem: contar((p) => p.abaixo && !p.comPed), abaixo_com: contar((p) => p.abaixo && p.comPed),
    falta: contar((p) => p.falta), atrasado: contar((p) => p.pedido === 'atrasado'),
  };
  const atrasados = pedidosAbertos.filter((p) => p.previsao_entrega && p.previsao_entrega < hoje);
  const semana = pedidosAbertos.filter((p) => p.previsao_entrega && p.previsao_entrega >= hoje && p.previsao_entrega <= somarDias(hoje, 7))
    .sort((a, b) => a.previsao_entrega.localeCompare(b.previsao_entrega));

  // FARINHAS
  // v2.39 (pedido do dono): quem tem mais saldo fica mais para cima
  const farinhas = itens.filter(ehFarinha).sort((a, b) => b.saldo - a.saldo || a.descricao.localeCompare(b.descricao, 'pt-BR'));
  const fSaldo = farinhas.reduce((s, p) => s + p.saldo, 0);
  const fMedia = farinhas.reduce((s, p) => s + p.media_dia, 0);
  const fCaminho = farinhas.reduce((s, p) => s + p.caminho, 0);
  const fSacos = farinhas.reduce((s, p) => s + (p.unidade_compra && Number(p.fator_compra) > 0 ? p.saldo / Number(p.fator_compra) : 0), 0);
  const unSaco = [...new Set(farinhas.filter((p) => p.unidade_compra).map((p) => p.unidade_compra))];
  const fMaior = farinhas.reduce((m, p) => Math.max(m, p.saldo, Number(p.estoque_minimo) || 0), 0);
  const farinha = { itens: farinhas, maior: fMaior, saldo: fSaldo, media: fMedia, caminho: fCaminho, sacos: unSaco.length === 1 ? fSacos : null, unSaco: unSaco[0],
    cobertura: fMedia > 0 ? fSaldo / fMedia : null, alerta: farinhas.filter((p) => p.acao).length };

  // RESUMO POR CATEGORIA (matéria-prima e embalagem)
  const cats = ['materia_prima', 'embalagem'].map((id) => {
    const l = itens.filter((p) => p.categoria === id);
    const valor = l.reduce((s, p) => s + p.valor, 0);
    const consumoDia = l.reduce((s, p) => s + p.consumoValor, 0);
    const caminhoValor = l.reduce((s, p) => s + p.caminho * p.custo_medio, 0);
    return { id, rotulo: CATEGORIAS[id], itens: l.length, comSaldo: l.filter((p) => p.saldo > 0).length, valor, consumoDia, caminhoValor,
      cobertura: consumoDia > 0 ? valor / consumoDia : null, alerta: l.filter((p) => p.acao).length, zerados: l.filter((p) => p.zerado).length };
  });

  // PRINCIPAIS: os que mais pesam no consumo (curva A: 80% do consumo em R$); sem consumo ainda, pelo valor em estoque
  const comConsumo = itens.filter((p) => p.consumoValor > 0).sort((a, b) => b.consumoValor - a.consumoValor);
  const totalCons = comConsumo.reduce((s, p) => s + p.consumoValor, 0);
  let acum = 0;
  const principais = comConsumo.length
    ? comConsumo.filter((p) => { const antes = acum; acum += p.consumoValor; return antes / totalCons < 0.8; }).slice(0, 12).map((p) => ({ ...p, part: p.consumoValor / totalCons }))
    : [];
  const sobrando = itens.filter((p) => p.sobrando).sort((a, b) => b.valor - a.valor);
  return { itens, sinais, atrasados, semana, farinha, cats, principais, sobrando, pedidosAbertos };
}

// ---------------------------------------------------------------------
export function TelaPainelComprador() {
  const { dados, ir, papeis } = useApp();
  const vv = veValores(papeis);
  // v2.49.1: filtros lembrados por usuário (busca só enquanto o sistema está aberto)
  const LIMPO = { sinal: 'acao', cats: [], busca: '' };
  const F = useFiltroSalvo('filtro.painel-comprador', { padrao: { ...LIMPO, cats: ['materia_prima', 'embalagem'] }, limpo: LIMPO, memoria: ['busca'],
    validos: { cats: CATEGORIAS_CADASTRO, sinal: SINAIS.map(([id]) => id) } });
  const [sinal, setSinal] = F.campo('sinal');
  const [cats, setCats] = F.campo('cats');
  const [busca, setBusca] = F.campo('busca');
  const c = useMemo(() => calcularComprador(dados), [dados]);
  const hoje = hojeISO();
  const semHistorico = !c.itens.some((p) => p.media_dia > 0);

  const casaSinal = (p) => ({
    acao: p.acao, zerado_sem: p.zerado && !p.comPed, zerado_com: p.zerado && p.comPed, abaixo_sem: p.abaixo && !p.comPed,
    abaixo_com: p.abaixo && p.comPed, falta: p.falta, atrasado: p.pedido === 'atrasado',
  })[sinal];
  const lista = c.itens.filter((p) => casaSinal(p) && casaVarios(cats, p.categoria) && contem(`${p.codigo} ${p.descricao} ${p.marca || ''} ${p.grupo || ''}`, busca))
    .sort((a, b) => a.urg - b.urg || (a.cobertura ?? -1) - (b.cobertura ?? -1) || a.descricao.localeCompare(b.descricao, 'pt-BR'));
  const ver = (s) => { setSinal(s); setBusca(''); setTimeout(() => document.getElementById('lista-acao')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 30); };
  const abrirPedido = (p) => (p.prox ? ir('pedidos', { abrir: p.prox.pedido.id }) : ir('pedidos', { novo: true }));

  const colunas = [
    { chave: 'descricao', titulo: 'Produto', classe: 'col-desc', render: (p) => html`<b>${p.descricao}</b><small class="pc-sub">${p.codigo}${p.grupo ? ` · ${p.grupo}` : ''}${p.classificacao ? ` ${p.classificacao}` : ''}</small>`, exp: (p) => p.descricao, largura: 34 },
    { chave: 'urg', titulo: 'Situação', render: (p) => html`<${Etiqueta} cor=${RISCO[p.risco].cor}>${RISCO[p.risco].rotulo}</${Etiqueta}>`, exp: (p) => RISCO[p.risco].rotulo },
    { chave: 'saldo', titulo: 'Saldo', num: true, render: (p) => qtdDupla(p, p.saldo), exp: (p) => Math.round(p.saldo * 1000) / 1000, txt: (p) => qtdDupla(p, p.saldo) },
    { chave: 'min_ref', titulo: 'Mínimo', num: true, valor: (p) => p.min_ref ?? -1, render: (p) => (p.min_ref === null ? '–' : qu(p.min_ref, p.unidade_estoque, 1)), exp: (p) => p.min_ref ?? '' },
    { chave: 'cobertura', titulo: 'Dura (dias)', num: true, valor: (p) => p.cobertura ?? 9999, render: (p) => (p.cobertura === null ? html`<small>sem consumo</small>` : html`<b>${dias(p.cobertura)}</b>`), exp: (p) => (p.cobertura === null ? '' : Math.round(p.cobertura * 10) / 10) },
    { chave: 'prazo', titulo: 'Prazo de entrega', num: true, render: (p) => pl(Math.round(p.prazo), 'dia', 'dias'), exp: (p) => Math.round(p.prazo) },
    { chave: 'pedido', titulo: 'Pedido', valor: (p) => ['sem', 'atrasado', 'tarde', 'sem_data', 'a_tempo'].indexOf(p.pedido), render: (p) => html`<${SinalPedido} p=${p} />`, exp: (p) => textoPedido(p) },
    { chave: 'sugestao_compra', titulo: 'Sugestão de compra', num: true, valor: (p) => p.sugestao_base, render: (p) => textoSugestao(p) || '–', exp: (p) => textoSugestao(p) },
  ];

  return html`
    <${Cabecalho} titulo="Painel do comprador" nota=${data(hoje)} ajuda="O que vai faltar, o que já está a caminho e o que está sobrando.">
      <${Exportar} tabela="painel-comprador.acao" titulo="Painel do comprador — precisa de ação" arquivo=${`painel-comprador-${hoje}`}
        filtros=${SINAIS.find((s) => s[0] === sinal)[1]} colunas=${colunas.map((k) => ({ titulo: k.titulo, valor: k.exp, largura: k.largura }))} linhas=${lista} />
    </${Cabecalho}>
    <${AvisoRecebimentos} />
    ${semHistorico && html`<p class="nota pc-nota">Ainda há pouco histórico de consumo: os dias de cobertura aparecem conforme a produção for dando baixa nos insumos.</p>`}

    <div class="cartoes pc-sinais">
      <${Cartao} titulo="Zerados sem pedido" valor=${c.sinais.zerado_sem} sub=${c.sinais.zerado_com ? `+ ${c.sinais.zerado_com} zerado(s) com pedido a caminho` : 'nenhum zerado com pedido'}
        cor=${c.sinais.zerado_sem ? 'c-vermelho' : 'c-verde'} aoClicar=${() => ver(c.sinais.zerado_sem ? 'zerado_sem' : 'zerado_com')} />
      <${Cartao} titulo="Vai faltar antes de chegar" valor=${c.sinais.falta} sub="o estoque acaba antes do pedido (ou do prazo do fornecedor)"
        cor=${c.sinais.falta ? 'c-vermelho' : 'c-verde'} aoClicar=${() => ver('falta')} />
      <${Cartao} titulo="Abaixo do mínimo sem pedido" valor=${c.sinais.abaixo_sem} sub=${`+ ${c.sinais.abaixo_com} abaixo do mínimo com pedido`}
        cor=${c.sinais.abaixo_sem ? 'c-laranja' : 'c-verde'} aoClicar=${() => ver(c.sinais.abaixo_sem ? 'abaixo_sem' : 'abaixo_com')} />
      <${Cartao} titulo="Pedidos atrasados" valor=${c.atrasados.length} sub=${pl(c.sinais.atrasado, 'item esperando', 'itens esperando')}
        cor=${c.atrasados.length ? 'c-vermelho' : 'c-verde'} aoClicar=${() => ir('pedidos', { filtro: 'atrasados' })} />
      <${Cartao} titulo="Entregas nos próximos 7 dias" valor=${c.semana.length} sub=${pl(c.pedidosAbertos.length, 'pedido em aberto no total', 'pedidos em aberto no total')}
        cor="c-azul" aoClicar=${() => ir('pedidos', { filtro: 'pendentes' })} />
    </div>

    <${BlocoFarinha} f=${c.farinha} vv=${vv} ir=${ir} />

    <div class="painel-grade">
      ${c.cats.map((k) => html`<section class="painel pc-cat" key=${k.id}>
        <h3>${k.rotulo}</h3>
        <div class="pc-cat-numeros">
          ${vv && html`<div title=${moeda(k.valor)}><small>Em estoque</small><b>${curta(k.valor)}</b></div>`}
          <div><small>Dura</small><b>${k.cobertura === null ? '–' : `${dias(k.cobertura)} dias`}</b></div>
          <div><small>Itens com saldo</small><b>${k.comSaldo} de ${k.itens}</b></div>
          ${vv && html`<div title=${moeda(k.caminhoValor)}><small>A caminho</small><b>${k.caminhoValor > 0 ? curta(k.caminhoValor) : '–'}</b></div>`}
        </div>
        <p class=${'pc-cat-alerta' + (k.alerta ? ' tem' : '')}>${k.alerta
          ? html`<${Icone} nome="aviso" tam=${16} /> ${pl(k.alerta, 'item pede ação', 'itens pedem ação')} (${pl(k.zerados, 'zerado', 'zerados')}) <button type="button" class="link" onClick=${() => { setCats([k.id]); ver('acao'); }}>Ver</button>`
          : html`<${Icone} nome="finalizar" tam=${16} /> Nenhum item pedindo ação`}</p>
      </section>`)}
    </div>

    <section class="painel" id="lista-acao">
      <h3>Precisa de ação <small>(${pl(lista.length, 'item', 'itens')}, do mais urgente para o menos urgente)</small></h3>
      <div class="chips pc-chips" role="group" aria-label="Mostrar">${SINAIS.map(([id, t]) => html`<button type="button" key=${id}
        class=${'chip' + (sinal === id ? ' ativo' : '')} aria-pressed=${sinal === id} onClick=${() => setSinal(id)}>${t}${id !== 'acao' ? ` (${c.sinais[id]})` : ''}</button>`)}</div>
      <${Filtros} aoLimpar=${F.ativo && F.limpar} ativos=${(cats.length ? 1 : 0) + (busca ? 1 : 0)}>
        <${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Buscar produto, marca ou grupo…" />
        <${MultiEscolha} todos="Todas as categorias" rotulo="Categorias" valor=${cats} aoMudar=${setCats}
          opcoes=${CATEGORIAS_CADASTRO.map((x) => ({ valor: x, rotulo: CATEGORIAS[x] }))} />
      </${Filtros}>
      <${Tabela} id="painel-comprador.acao" linhas=${lista} colunas=${colunas} aoClicar=${abrirPedido} max=${25}
        vazio=${sinal === 'acao' ? 'Nenhum item pedindo ação. Tudo coberto.' : 'Nenhum item nesta situação.'} />
      <p class="nota">Clique numa linha: com pedido, abre o pedido; sem pedido, abre um pedido novo. "Dura" = saldo ÷ consumo médio por dia.
        A sugestão repõe o mínimo + o consumo de um ciclo de compra (Configurações).</p>
    </section>

    <div class="painel-grade">
      <section class="painel"><h3>Principais produtos <small>(curva A: 80% do consumo em R$)</small></h3>
        ${!c.principais.length ? html`<${Vazio} texto="Aparece quando houver consumo registrado (baixas da produção e do almoxarifado)." />` : html`
        <ul class="pc-barras">${c.principais.map((p) => html`<li key=${p.id}>
          <span class="pc-barra-nome"><b>${p.descricao}</b><small>${num(p.part * 100, 1)}% do consumo · ${qtdDupla(p, p.saldo)}</small></span>
          <${BarraCobertura} p=${p} /></li>`)}</ul>`}
      </section>
      <section class="painel"><h3>Próximas entregas <small>(7 dias)</small></h3>
        ${!c.semana.length && !c.atrasados.length ? html`<${Vazio} texto="Nenhuma entrega prevista para os próximos 7 dias." />` : html`
        <ul class="lista-alerta">${[...c.atrasados.map((p) => ({ p, atr: true })), ...c.semana.map((p) => ({ p, atr: false }))].slice(0, 12).map(({ p, atr }) => html`<li key=${p.id}>
          <button type="button" class="link pc-entrega" onClick=${() => ir('pedidos', { abrir: p.id })}>
            <${Etiqueta} cor=${atr ? 'vermelho' : p.previsao_entrega === hoje ? 'laranja' : 'azul'}>${atr ? `${pl(diasEntre(p.previsao_entrega, hoje), 'dia', 'dias')} de atraso` : p.previsao_entrega === hoje ? 'hoje' : data(p.previsao_entrega)}</${Etiqueta}>
            <b>${numeroPedido(p.id)}</b> ${dados.mapa.fornecedor.get(p.fornecedor_id)?.nome || ''}</button>
          <small>${itensDoPedido(dados, p)}</small></li>`)}</ul>`}
      </section>
    </div>

    <section class="painel"><h3>Sobrando <small>(mais de ${SOBRANDO_DIAS} dias de estoque ou sem saída há ${PARADO_DIAS} dias: dinheiro parado)</small></h3>
      ${!c.sobrando.length ? html`<${Vazio} texto="Nenhum item com estoque sobrando." />` : html`
      <${Tabela} id="painel-comprador.sobrando" linhas=${c.sobrando} max=${10} colunas=${[
        { chave: 'descricao', titulo: 'Produto', classe: 'col-desc', render: (p) => html`<b>${p.descricao}</b>` },
        { chave: 'saldo', titulo: 'Saldo', num: true, render: (p) => qtdDupla(p, p.saldo) },
        { chave: 'cobertura', titulo: 'Dura (dias)', num: true, valor: (p) => p.cobertura ?? 99999, render: (p) => (p.parado ? html`<${Etiqueta} cor="cinza">parado</${Etiqueta}>` : dias(p.cobertura)) },
        vv && { chave: 'valor', titulo: 'Valor parado', num: true, render: (p) => moeda(p.valor) },
        { chave: 'caminho', titulo: 'Ainda a receber', num: true, render: (p) => (p.caminho > 0 ? html`<${Etiqueta} cor="laranja">${qtdDupla(p, p.caminho)}</${Etiqueta}>` : '–') },
      ]} />`}
    </section>`;
}

// ---------------------------------------------------------------------
function BlocoFarinha({ f, vv, ir }) {
  if (!f.itens.length) return html`<section class="painel pc-farinha"><h3><${Icone} nome="estoque" tam=${18} /> Farinhas</h3>
    <${Vazio} texto='Nenhuma farinha cadastrada (grupo "Farinha" no cadastro do produto).' /></section>`;
  return html`<section class="painel pc-farinha" aria-labelledby="tit-farinha">
    <div class="pc-farinha-topo">
      <h3 id="tit-farinha"><${Icone} nome="estoque" tam=${18} /> Farinhas</h3>
      <div class="pc-farinha-totais">
        <div><small>Em estoque</small><b>${qu(f.saldo, 'kg', 0)}</b>${f.sacos !== null && html`<span>${num(f.sacos, 0)} ${f.unSaco}${f.sacos === 1 ? '' : 's'}</span>`}</div>
        <div><small>Consumo</small><b>${f.media > 0 ? `${qu(f.media, 'kg', 0)}/dia` : '–'}</b></div>
        <div class=${'pc-dura ' + corDias(f.cobertura, 7)}><small>Dá para</small><b>${f.cobertura === null ? '–' : `${dias(f.cobertura)} dias`}</b><span>de produção</span></div>
        <div><small>A caminho</small><b>${f.caminho > 0 ? qu(f.caminho, 'kg', 0) : '–'}</b></div>
      </div>
    </div>
    <div class="tabela-rolagem pc-farinha-rolagem"><table class="tabela pc-farinha-tab">
      <thead><tr><th>Farinha</th><th>Classif.</th><th class="n">Saldo</th><th class="pc-th-2l">Comparado às outras</th><th class="pc-th-2l">% do total</th><th class="n pc-th-2l">Consumo/dia</th><th>Dura</th><th class="n">Prazo</th><th>Pedido</th></tr></thead>
      <tbody>${f.itens.map((p) => html`<tr key=${p.id} class="clicavel" tabindex="0" onClick=${() => (p.prox ? ir('pedidos', { abrir: p.prox.pedido.id }) : ir('estoque', { categoria: 'materia_prima' }))}
          onKeyDown=${(e) => { if (e.key === 'Enter') e.currentTarget.click(); }}>
        <td data-rotulo="Farinha"><b>${p.descricao}</b>${p.marca ? html`<small class="pc-sub">${p.marca}</small>` : ''}</td>
        <td data-rotulo="Classificação">${p.classificacao ? html`<${Etiqueta} cor="azul">${p.classificacao}</${Etiqueta}>` : '–'}</td>
        <td class="n" data-rotulo="Saldo">${qtdDupla(p, p.saldo)}</td>
        <td data-rotulo="Comparado às outras"><${BarraSaldo} p=${p} maior=${f.maior} /></td>
        <td data-rotulo="% do total"><${BarraTotal} valor=${p.saldo} total=${f.saldo} /></td>
        <td class="n" data-rotulo="Consumo/dia">${p.media_dia > 0 ? qu(p.media_dia, p.unidade_estoque, 0) : '–'}</td>
        <td data-rotulo="Dura"><${BarraCobertura} p=${p} /></td>
        <td class="n" data-rotulo="Prazo">${pl(Math.round(p.prazo), 'dia', 'dias')}</td>
        <td data-rotulo="Pedido"><${SinalPedido} p=${p} /></td>
      </tr>`)}</tbody>
      <tfoot><tr><td><b>Total</b></td><td></td><td class="n" data-rotulo="Saldo"><b>${qu(f.saldo, 'kg', 0)}</b></td><td></td>
        <td data-rotulo="% do total"><${BarraTotal} valor=${f.saldo} total=${f.saldo} /></td>
        <td class="n" data-rotulo="Consumo/dia"><b>${f.media > 0 ? qu(f.media, 'kg', 0) : '–'}</b></td><td></td><td></td><td></td></tr></tfoot></table></div>
    <p class="nota">${vv ? `Valor em estoque: ${moeda(f.itens.reduce((s, p) => s + p.valor, 0))}. ` : ''}Barra verde ("Comparado às outras"): o saldo de cada farinha em relação à que tem mais; o tracinho marca o estoque mínimo (quando cadastrado no produto). Barra azul ("% do total"): quanto cada farinha é do total de farinhas. "Dura": vermelha = dura menos que o prazo do fornecedor; laranja = até uma semana a mais; verde = folga.</p>
  </section>`;
}

// v2.39 (pedido do dono): barra do SALDO comparado às outras farinhas (a que tem mais = barra cheia), da esquerda para a
// direita, verde. O tracinho marca o estoque mínimo do produto (quando cadastrado), para ver se está chegando perto.
function BarraSaldo({ p, maior }) {
  if (!(maior > 0)) return html`<small class="pc-sem">–</small>`;
  const larg = Math.max(0, Math.min(100, (p.saldo / maior) * 100));
  const min = Number(p.estoque_minimo) || 0;
  const posMin = min > 0 ? Math.min(100, (min / maior) * 100) : null;
  const abaixo = min > 0 && p.saldo < min;
  const dica = `${qu(p.saldo, p.unidade_estoque, 0)}${min > 0 ? ` · mínimo ${qu(min, p.unidade_estoque, 0)}${abaixo ? ' (abaixo do mínimo)' : ''}` : ' · sem estoque mínimo cadastrado'}`;
  return html`<span class="pc-saldo" title=${dica} role="img" aria-label=${`Saldo: ${dica}`}>
    <span class="pc-saldo-trilho"><i style=${{ width: `${larg}%` }}></i>${posMin !== null && html`<em style=${{ left: `${posMin}%` }} aria-hidden="true"></em>`}</span>
    ${abaixo && html`<small class="pc-saldo-alerta">⚠ abaixo do mínimo</small>`}</span>`;
}

// v2.39.1 (pedido do dono): barra AZUL = quanto esta farinha é do total das farinhas (com o % escrito ao lado)
function BarraTotal({ valor, total }) {
  if (!(total > 0)) return html`<small class="pc-sem">–</small>`;
  const pct = Math.max(0, Math.min(100, (valor / total) * 100));
  const txt = `${num(pct, pct > 0 && pct < 10 ? 1 : 0)}%`;
  return html`<span class="pc-pct" title=${`${txt} do total de farinhas`}>
    <span class="pc-saldo-trilho pc-pct-trilho" aria-hidden="true"><i style=${{ width: `${pct}%` }}></i></span><b>${txt}</b></span>`;
}

// barra "dura X dias" com o prazo do fornecedor marcado (risco visível sem depender só da cor: texto + ícone)
function BarraCobertura({ p }) {
  if (p.cobertura === null) return html`<small class="pc-sem">${p.saldo <= 0 ? '✖ zerado' : 'sem consumo'}</small>`;
  const cor = corDias(p.cobertura, p.prazo);
  const larg = Math.min(100, (p.cobertura / HORIZONTE_BARRA) * 100);
  const marca = Math.min(100, (p.prazo / HORIZONTE_BARRA) * 100);
  return html`<span class="pc-cob" title=${`Dura ${dias(p.cobertura)} dias; o fornecedor leva ${Math.round(p.prazo)} dias para entregar`}>
    <span class="pc-cob-trilho"><i class=${'pc-cob-' + cor} style=${{ width: `${larg}%` }}></i><em style=${{ left: `${marca}%` }} aria-hidden="true"></em></span>
    <b class=${'pc-cob-txt ' + cor}>${cor === 'vermelho' ? '⚠ ' : ''}${dias(p.cobertura)} d</b></span>`;
}
const corDias = (d, prazo) => (d === null ? 'cinza' : d <= prazo ? 'vermelho' : d <= prazo + 7 ? 'laranja' : 'verde');

function SinalPedido({ p }) {
  const s = PEDIDO[p.pedido];
  if (p.pedido === 'sem') return html`<span class="pc-ped"><${Etiqueta} cor=${p.acao ? 'vermelho' : 'cinza'}>${p.acao ? '✖ ' : ''}Sem pedido</${Etiqueta}></span>`;
  const x = p.prox;
  const quando = !x.previsao ? 'sem previsão de entrega' : p.pedido === 'atrasado' ? `era para ${data(x.previsao)}` : `chega ${data(x.previsao)}`;
  return html`<span class="pc-ped"><${Etiqueta} cor=${s.cor}>${s.icone} ${s.rotulo}</${Etiqueta}>
    <small>${numeroPedido(x.pedido.id)} · ${quando}${p.pedido === 'tarde' ? ` · fica ${pl(p.diasSemEstoque, 'dia', 'dias')} sem estoque` : ''} · ${qtdDupla(p, p.caminho)}</small></span>`;
}
function textoPedido(p) {
  if (p.pedido === 'sem') return 'Sem pedido';
  const x = p.prox;
  return `${PEDIDO[p.pedido].rotulo}: ${numeroPedido(x.pedido.id)}${x.previsao ? ` (${data(x.previsao)})` : ''}${p.pedido === 'tarde' ? `, ${p.diasSemEstoque} dia(s) sem estoque` : ''}`;
}
function textoSugestao(p) {
  if (!(p.sugestao_base > 0)) return '';
  return p.unidade_compra && p.sugestao_compra ? `${qu(p.sugestao_compra, p.unidade_compra, 0)} (${qu(p.sugestao_compra * Number(p.fator_compra || 1), p.unidade_estoque, 0)})` : qu(p.sugestao_base, p.unidade_estoque, 1);
}
function itensDoPedido(dados, pe) {
  const l = (dados.mapa.itensPedido.get(pe.id) || []).map((i) => dados.mapa.produto.get(i.produto_id)?.descricao).filter(Boolean);
  return l.length > 3 ? `${l.slice(0, 3).join(', ')} e mais ${l.length - 3}` : l.join(', ');
}
