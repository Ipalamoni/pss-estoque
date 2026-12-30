// =====================================================================
// MÓDULO FATURAMENTO (v2.33)
//  · Pedidos pendentes: R$, pedidos, clientes, dias sem faturar; filtros por período, cliente e produto
//  · Faturar hoje: pedidos × produção programada para HOJE (por pedido e por massa)
//  · Simulação: troca a ordem dos pedidos e vê o que passa a faturar (a ordem salva é de todos, com quem mudou)
// Os dados vêm de UMA função do banco (faturamento_dados), que confere a permissão.
// =====================================================================
import { html, useState, useEffect, useRef, useMemo, useApp, Cabecalho, Cartao, Etiqueta, Tabela, Busca, Filtros, MultiEscolha, casaVarios, Carregando, Vazio, Modal, Abas, useAcao, limparSe } from '../ui.js';
import { data, dataHora, hojeISO, diasEntre, mensagemErro, pl, num, moeda } from '../util.js';
import { Exportar } from '../exportar.js';
import { Icone } from '../icones.js';
import { montarPedidos, calcularFaturamento, aplicarOrdem } from '../faturamento-calc.js';

const semAcento = (t) => String(t || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();
const pac = (v) => num(v, 0);
const valor = (p) => (p.semValor && !p.valor ? '–' : moeda(p.valor));
const opcoes = (l) => [...new Set(l.filter(Boolean))].sort((a, b) => a.localeCompare(b, 'pt-BR')).map((v) => ({ valor: v, rotulo: v }));

// carga única (e a cada 5 min, ou quando a produção muda)
function useFaturamento() {
  const { api, dados } = useApp();
  const [d, setD] = useState(null);
  const [erro, setErro] = useState(null);
  const carregar = () => api.rpc('faturamento_dados').then((r) => { setD(r); setErro(null); })
    .catch((e) => { setErro(mensagemErro(e)); setD((x) => x || null); });
  useEffect(() => { carregar(); const t = setInterval(carregar, 5 * 60 * 1000); return () => clearInterval(t); }, [dados?.carregadoEm]);
  return { d, erro, recarregar: carregar };
}
function Estado({ erro }) {
  return erro ? html`<${Vazio} texto=${`Não consegui carregar o faturamento: ${erro}`} />` : html`<${Carregando} texto="Buscando pedidos e programação…" />`;
}
// dias sem faturar: cor fixa + texto (nunca só cor)
function Dias({ n }) {
  const cor = n >= 4 ? 'vermelho' : n >= 2 ? 'laranja' : n >= 1 ? 'azul' : 'verde';
  return html`<${Etiqueta} cor=${cor}>${n <= 0 ? 'hoje' : pl(n, 'dia', 'dias')}</${Etiqueta}>`;
}
const SIT = {
  fatura:    { cor: 'verde', rotulo: '✔ Fatura hoje' },
  fatura_np: { cor: 'verde', rotulo: '✔ Fatura hoje (confira item não parametrizado)' },
  parcial:   { cor: 'laranja', rotulo: '⚠ Parcial' },
  nao:       { cor: 'vermelho', rotulo: '✖ Não fatura hoje' },
  so_np:     { cor: 'cinza', rotulo: 'Não parametrizado' },
};
const Situacao = ({ p }) => html`<${Etiqueta} cor=${SIT[p.situacao].cor}>${SIT[p.situacao].rotulo}</${Etiqueta}>`;
const TagNP = () => html`<${Etiqueta} cor="roxo" titulo="Produto do ERP sem ligação com uma massa (Cadastros › Produtos comerciais)">não parametrizado</${Etiqueta}>`;

// =====================================================================
// 1. PEDIDOS PENDENTES
// =====================================================================
export function TelaFatPendentes() {
  const { d, erro } = useFaturamento();
  const hoje = hojeISO();
  const [de, setDe] = useState('');
  const [ate, setAte] = useState('');
  const [clientes, setClientes] = useState([]);
  const [produtos, setProdutos] = useState([]);
  const [minDias, setMinDias] = useState(0);
  const [busca, setBusca] = useState('');
  const [aba, setAba] = useState('pedidos');
  const [aberto, setAberto] = useState(null);
  const todos = useMemo(() => (d ? montarPedidos(d.pedidos).map((p) => ({ ...p, dias: Math.max(0, diasEntre(p.data, hoje)) })) : []), [d]);
  const lista = useMemo(() => {
    const b = semAcento(busca.trim());
    return todos.filter((p) => (!de || p.data >= de) && (!ate || p.data <= ate) && casaVarios(clientes, p.cliente) && p.dias >= minDias
      && (!produtos.length || p.itens.some((i) => produtos.includes(i.nome || i.codigo)))
      && (!b || semAcento([p.numero, p.cliente, p.cliente_nome, p.cliente_codigo, p.rede, p.cidade, ...p.itens.map((i) => `${i.codigo} ${i.nome}`)].join(' ')).includes(b)));
  }, [todos, de, ate, clientes, produtos, minDias, busca]);
  const tot = useMemo(() => ({
    valor: lista.reduce((s, p) => s + p.valor, 0), semValor: lista.some((p) => p.semValor), pedidos: lista.length,
    clientes: new Set(lista.map((p) => p.cliente_codigo || p.cliente)).size, pacotes: lista.reduce((s, p) => s + p.pacotes, 0),
    velho: lista.reduce((m, p) => Math.max(m, p.dias), 0), atrasados: lista.filter((p) => p.dias >= 2).length,
  }), [lista]);
  const porCliente = useMemo(() => {
    const m = new Map();
    for (const p of lista) {
      const k = p.cliente_codigo || p.cliente;
      const c = m.get(k) || { k, cliente: p.cliente, cidade: p.cidade, pedidos: 0, pacotes: 0, valor: 0, velho: 0 };
      c.pedidos += 1; c.pacotes += p.pacotes; c.valor += p.valor; c.velho = Math.max(c.velho, p.dias); m.set(k, c);
    }
    return [...m.values()];
  }, [lista]);
  if (!d) return html`<${Cabecalho} titulo="Pedidos pendentes" /><${Estado} erro=${erro} />`;
  const ativos = [de, ate, clientes.length, produtos.length, minDias, busca.trim()].filter(Boolean).length;
  const colPed = [
    { chave: 'numero', titulo: 'Pedido', valor: (p) => Number(p.numero) || p.numero, render: (p) => html`<b>${p.numero}</b>`, exp: (p) => p.numero },
    { chave: 'data', titulo: 'Data do pedido', render: (p) => data(p.data), exp: (p) => data(p.data) },
    { chave: 'dias', titulo: 'Sem faturar', num: true, render: (p) => html`<${Dias} n=${p.dias} />`, exp: (p) => p.dias },
    { chave: 'cliente', titulo: 'Cliente', render: (p) => html`<span title=${`${p.cliente_codigo || ''} · ${p.cliente_nome || ''}`}>${p.cliente}</span>`, exp: (p) => p.cliente, largura: 30 },
    { chave: 'cidade', titulo: 'Cidade', render: (p) => (p.cidade ? `${p.cidade}${p.uf ? ' / ' + p.uf : ''}` : '–'), exp: (p) => p.cidade || '' },
    { chave: 'itens', titulo: 'Produtos', num: true, valor: (p) => p.itens.length, render: (p) => p.itens.length, exp: (p) => p.itens.length },
    { chave: 'pacotes', titulo: 'Pacotes', num: true, render: (p) => pac(p.pacotes), exp: (p) => p.pacotes },
    { chave: 'valor', titulo: 'Valor', num: true, render: valor, exp: (p) => (p.semValor && !p.valor ? '' : Math.round(p.valor * 100) / 100) },
    { chave: 'vendedor', titulo: 'Vendedor', render: (p) => p.vendedor || '–', exp: (p) => p.vendedor || '' },
  ];
  return html`
    <${Cabecalho} titulo="Pedidos pendentes" nota=${d.sincronizado_em ? `ERP atualizado ${dataHora(d.sincronizado_em)}` : null} ajuda="Pedidos de venda ainda não faturados no ERP.">
      <${Exportar} tabela="fat.pendentes" titulo="Pedidos pendentes de faturamento" arquivo=${`pedidos-pendentes-${hoje}`}
        colunas=${colPed.map((c) => ({ titulo: c.titulo, valor: c.exp, largura: c.largura }))} linhas=${lista} paisagem />
    </${Cabecalho}>
    <div class="cartoes">
      <${Cartao} titulo="Valor a faturar" valor=${tot.semValor && !tot.valor ? '–' : moeda(tot.valor)} sub=${tot.semValor ? 'algum item veio sem valor do ERP' : 'soma dos pedidos'} />
      <${Cartao} titulo="Pedidos" valor=${num(tot.pedidos, 0)} sub=${`${pac(tot.pacotes)} pacotes`} />
      <${Cartao} titulo="Clientes" valor=${num(tot.clientes, 0)} sub="com pedido para faturar" aoClicar=${() => setAba('clientes')} />
      <${Cartao} titulo="Há 2 dias ou mais" valor=${num(tot.atrasados, 0)} sub=${tot.velho ? `o mais antigo: ${pl(tot.velho, 'dia', 'dias')}` : 'nenhum pedido antigo'}
        cor=${tot.atrasados ? 'c-laranja' : 'c-verde'} aoClicar=${() => { setMinDias(2); setAba('pedidos'); }} />
    </div>
    <${Filtros} aoLimpar=${limparSe([[busca, '', setBusca], [de, '', setDe], [ate, '', setAte], [clientes, [], setClientes], [produtos, [], setProdutos], [minDias, 0, setMinDias]])} fixo=${html`<${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Pedido, cliente ou produto…" />`} ativos=${ativos}
      acoes=${html`<span class="nota">${pl(lista.length, 'pedido', 'pedidos')}</span>`}>
      <label class="campo-inline">Pedido de <input class="entrada" type="date" value=${de} onChange=${(e) => setDe(e.target.value)} /></label>
      <label class="campo-inline">até <input class="entrada" type="date" value=${ate} onChange=${(e) => setAte(e.target.value)} /></label>
      <${MultiEscolha} todos="Todos os clientes" rotulo="Clientes" valor=${clientes} aoMudar=${setClientes} opcoes=${opcoes(todos.map((p) => p.cliente))} />
      <${MultiEscolha} todos="Todos os produtos" rotulo="Produtos" valor=${produtos} aoMudar=${setProdutos} opcoes=${opcoes(todos.flatMap((p) => p.itens.map((i) => i.nome || i.codigo)))} />
      <label class="campo-inline">Sem faturar há <select class="entrada entrada-auto" value=${String(minDias)} onChange=${(e) => setMinDias(Number(e.target.value))}>
        <option value="0">qualquer tempo</option><option value="1">1 dia ou mais</option><option value="2">2 dias ou mais</option>
        <option value="4">4 dias ou mais</option><option value="7">7 dias ou mais</option></select></label>
    </${Filtros}>
    <${Abas} abas=${[{ id: 'pedidos', icone: 'pedidos', titulo: 'Por pedido' }, { id: 'clientes', icone: 'usuarios', titulo: 'Por cliente' }]} ativa=${aba} aoMudar=${setAba} />
    ${aba === 'pedidos' ? html`<${Tabela} id="fat.pendentes" linhas=${lista} chave="chave" colunas=${colPed} max=${300} aoClicar=${setAberto}
        ordemInicial=${{ chave: 'dias', dir: -1 }} vazio=${todos.length ? 'Nenhum pedido com esses filtros.' : 'Nenhum pedido pendente.'}
        totais=${{ rotulo: `Total (${pl(tot.pedidos, 'pedido', 'pedidos')})`, pacotes: pac(tot.pacotes), valor: moeda(tot.valor) }} />`
      : html`<${Tabela} id="fat.clientes" linhas=${porCliente} chave="k" max=${300} ordemInicial=${{ chave: 'velho', dir: -1 }}
        aoClicar=${(c) => { setClientes([c.cliente]); setAba('pedidos'); }} vazio="Nenhum cliente com esses filtros." colunas=${[
          { chave: 'cliente', titulo: 'Cliente', render: (c) => html`<b>${c.cliente}</b>` },
          { chave: 'cidade', titulo: 'Cidade', render: (c) => c.cidade || '–' },
          { chave: 'pedidos', titulo: 'Pedidos', num: true },
          { chave: 'pacotes', titulo: 'Pacotes', num: true, render: (c) => pac(c.pacotes) },
          { chave: 'valor', titulo: 'Valor', num: true, render: (c) => moeda(c.valor) },
          { chave: 'velho', titulo: 'Mais antigo', num: true, render: (c) => html`<${Dias} n=${c.velho} />` },
        ]} />`}
    ${aberto && html`<${ModalPedido} p=${aberto} aoFechar=${() => setAberto(null)} />`}`;
}

function ModalPedido({ p, aoFechar, calc }) {
  return html`<${Modal} titulo=${`Pedido ${p.numero} · ${p.cliente}`} aoFechar=${aoFechar} largo semProtecao>
    <p>Data do pedido: <b>${data(p.data)}</b> · sem faturar há <${Dias} n=${Math.max(0, diasEntre(p.data, hojeISO()))} />
      ${p.cidade ? html` · ${p.cidade}${p.uf ? ' / ' + p.uf : ''}` : ''}${p.vendedor ? html` · vendedor ${p.vendedor}` : ''}</p>
    ${calc && html`<p><${Situacao} p=${calc} /></p>`}
    <div class="tabela-rolagem"><table class="tabela">
      <thead><tr><th>Produto</th><th class="n">Pacotes</th><th class="n">Valor</th>${calc ? html`<th>Produção de hoje</th>` : ''}</tr></thead>
      <tbody>${(calc ? calc.itensCalc : p.itens).map((i, k) => html`<tr key=${k}>
        <td><small class="mudo">${i.codigo}</small> ${i.nome || ''}</td>
        <td class="n">${pac(i.quantidade)}</td><td class="n">${i.valor === null ? '–' : moeda(i.valor)}</td>
        ${calc ? html`<td><${Cobertura} i=${i} /></td>` : ''}</tr>`)}</tbody></table></div>
  </${Modal}>`;
}

// explicação de onde sai o pão de um item
function Cobertura({ i }) {
  if (i.situacao === 'nao_param') return html`<${TagNP} /> <small class="mudo">${i.motivo}</small>`;
  const partes = [];
  if (i.doMarcado > 0) partes.push(`${pac(i.doMarcado)} já programados para ${i.pa.nome}`);
  if (i.doLivre > 0) partes.push(`${pac(i.doLivre)} de massas de ${i.massa} ainda sem marca`);
  return html`<span class="fat-cob">${i.situacao === 'ok' ? html`<${Etiqueta} cor="verde">✔ completo</${Etiqueta}>`
    : html`<${Etiqueta} cor=${i.coberto > 0 ? 'laranja' : 'vermelho'}>${i.coberto > 0 ? '⚠' : '✖'} faltam ${pac(i.falta)}</${Etiqueta}>`}
    ${i.semRend ? html` <${Etiqueta} cor="cinza">massa sem rendimento na ficha</${Etiqueta}>` : ''}
    ${partes.length ? html`<small>${partes.join(' + ')}</small>` : html`<small>nada programado hoje para ${i.massa}</small>`}</span>`;
}

// =====================================================================
// 2. O QUE DÁ PARA FATURAR HOJE
// =====================================================================
export function TelaFatHoje() {
  const { d, erro } = useFaturamento();
  const [aba, setAba] = useState('pedidos');
  const [mostrar, setMostrar] = useState([]);
  const [aberto, setAberto] = useState(null);
  const calc = useMemo(() => (d ? calcularFaturamento(d, montarPedidos(d.pedidos)) : null), [d]);
  if (!d) return html`<${Cabecalho} titulo="Faturar hoje" /><${Estado} erro=${erro} />`;
  const lista = calc.pedidos.filter((p) => casaVarios(mostrar, p.situacao === 'fatura_np' ? 'fatura' : p.situacao === 'so_np' ? 'nao' : p.situacao));
  return html`
    <${Cabecalho} titulo="Faturar hoje" nota=${data(d.hoje)} ajuda="Pedidos em aberto × produção programada para hoje, na ordem de chegada dos pedidos.">
      <${Exportar} tabela="fat.hoje" titulo="Faturar hoje" arquivo=${`faturar-hoje-${d.hoje}`} linhas=${lista} paisagem colunas=${colunasExp()} />
    </${Cabecalho}>
    <p class="nota fat-regra">Conta como se tudo o que está programado hoje for finalizado. Massa com marca definida é só daquela marca;
      massa "a definir" pode virar qualquer marca dela. Estoque de pão pronto ainda não entra.</p>
    <${Resumo} r=${calc.resumo} aoVer=${(s) => { setMostrar(s ? [s] : []); setAba('pedidos'); }} np=${calc.naoParam.length} aoNP=${() => setAba('np')} />
    <${Abas} abas=${[{ id: 'pedidos', icone: 'pedidos', titulo: 'Por pedido' }, { id: 'massas', icone: 'masseira', titulo: 'Por massa (pedido × produção)' }, { id: 'np', icone: 'aviso', titulo: 'Não parametrizados', conta: calc.naoParam.length, cor: 'amarelo' }]} ativa=${aba} aoMudar=${setAba} />
    ${aba === 'pedidos' && html`
      <${Filtros} aoLimpar=${limparSe([[mostrar, [], setMostrar]])} ativos=${mostrar.length}>
        <${MultiEscolha} todos="Todas as situações" rotulo="Situação" valor=${mostrar} aoMudar=${setMostrar}
          opcoes=${[{ valor: 'fatura', rotulo: 'Fatura hoje' }, { valor: 'parcial', rotulo: 'Parcial' }, { valor: 'nao', rotulo: 'Não fatura hoje' }]} />
      </${Filtros}>
      <${TabelaPedidos} id="fat.hoje" lista=${lista} aoClicar=${setAberto} />`}
    ${aba === 'massas' && html`<${PorMassa} massas=${calc.massas} />`}
    ${aba === 'np' && html`<${NaoParam} l=${calc.naoParam} />`}
    ${aberto && html`<${ModalPedido} p=${aberto} calc=${aberto} aoFechar=${() => setAberto(null)} />`}`;
}

function Resumo({ r, aoVer, np, aoNP }) {
  return html`<div class="cartoes">
    <${Cartao} titulo="Faturam hoje" valor=${num(r.fatura, 0)} sub=${`${moeda(r.valorFatura)} de ${moeda(r.valorTotal)}`} cor="c-verde" aoClicar=${() => aoVer('fatura')} />
    <${Cartao} titulo="Parciais" valor=${num(r.parcial, 0)} sub="falta pão para completar" cor=${r.parcial ? 'c-laranja' : ''} aoClicar=${() => aoVer('parcial')} />
    <${Cartao} titulo="Não faturam hoje" valor=${num(r.nao, 0)} sub="sem produção para eles hoje" cor=${r.nao ? 'c-vermelho' : ''} aoClicar=${() => aoVer('nao')} />
    <${Cartao} titulo="Não parametrizados" valor=${num(np, 0)} sub="produtos sem ligação com a produção" cor=${np ? 'c-laranja' : 'c-verde'} aoClicar=${aoNP} />
  </div>`;
}

function TabelaPedidos({ id, lista, aoClicar }) {
  return html`<${Tabela} id=${id} linhas=${lista} chave="chave" max=${300} aoClicar=${aoClicar} vazio="Nenhum pedido aqui." colunas=${[
    { chave: 'numero', titulo: 'Pedido', valor: (p) => Number(p.numero) || p.numero, render: (p) => html`<b>${p.numero}</b>` },
    { chave: 'data', titulo: 'Data', render: (p) => data(p.data) },
    { chave: 'dias', titulo: 'Sem faturar', num: true, valor: (p) => diasEntre(p.data, hojeISO()), render: (p) => html`<${Dias} n=${Math.max(0, diasEntre(p.data, hojeISO()))} />` },
    { chave: 'cliente', titulo: 'Cliente', render: (p) => p.cliente },
    { chave: 'situacao', titulo: 'Hoje', valor: (p) => ['fatura', 'fatura_np', 'parcial', 'nao', 'so_np'].indexOf(p.situacao), render: (p) => html`<${Situacao} p=${p} />` },
    { chave: 'falta', titulo: 'O que falta', render: (p) => faltaTexto(p) },
    { chave: 'pacotes', titulo: 'Pacotes', num: true, render: (p) => pac(p.pacotes) },
    { chave: 'valor', titulo: 'Valor', num: true, render: valor },
  ]} />`;
}
function faltaTexto(p) {
  const f = p.itensCalc.filter((i) => i.situacao === 'falta');
  const np = p.itensCalc.filter((i) => i.situacao === 'nao_param');
  if (!f.length && !np.length) return '–';
  return html`<span class="fat-falta">${f.map((i) => html`<small key=${i.codigo}><b>${pac(i.falta)}</b> de ${pac(i.quantidade)} ${i.nome || i.codigo}</small>`)}
    ${np.length ? html`<small>${p.situacao === 'so_np' ? '' : html`<${TagNP} /> `}${np.map((i) => i.nome || i.codigo).join(', ')}</small>` : ''}</span>`;
}
function colunasExp() {
  return [{ titulo: 'Pedido', valor: (p) => p.numero }, { titulo: 'Data', valor: (p) => data(p.data) }, { titulo: 'Cliente', valor: (p) => p.cliente, largura: 30 },
    { titulo: 'Hoje', valor: (p) => SIT[p.situacao].rotulo.replace(/^[✔⚠✖] /, '') },
    { titulo: 'O que falta', valor: (p) => p.itensCalc.filter((i) => i.situacao !== 'ok').map((i) => (i.situacao === 'nao_param' ? `${i.nome || i.codigo} (não parametrizado)` : `${i.falta} de ${i.quantidade} ${i.nome || i.codigo}`)).join('; '), largura: 40 },
    { titulo: 'Pacotes', valor: (p) => p.pacotes }, { titulo: 'Valor', valor: (p) => Math.round(p.valor * 100) / 100 }];
}

function PorMassa({ massas }) {
  if (!massas.length) return html`<${Vazio} texto="Nada programado para hoje e nenhum pedido de produto ligado a uma massa." />`;
  return html`<div class="fat-massas">${massas.map((m) => {
    const ok = m.falta <= 0;
    return html`<section class="painel fat-massa" key=${m.ficha_id}>
      <header class="fat-massa-topo"><h3>${m.nome}</h3>
        ${ok ? html`<${Etiqueta} cor="verde">✔ Suficiente${m.saldoLivre > 0 ? ` · sobram ${pac(m.saldoLivre)} sem marca` : ''}</${Etiqueta}>`
          : html`<${Etiqueta} cor="vermelho">✖ Faltam ${pac(m.falta)} pacotes</${Etiqueta}>`}</header>
      <div class="fat-massa-numeros">
        <div><small>Programado hoje</small><b>${pl(m.receitas, 'massa', 'massas')}</b><span>${pac(m.pacotes)} pacotes${m.rendimento ? ` (${pac(m.rendimento)}/massa)` : ''}</span></div>
        <div><small>Já finalizado</small><b>${pl(m.finalizadas, 'massa', 'massas')}</b><span>${pac(m.produzido)} pacotes</span></div>
        <div><small>Sem marca definida</small><b>${pac(m.livre)}</b><span>${pl(m.receitasLivres, 'massa', 'massas')} que podem virar qualquer marca</span></div>
        <div><small>Pedidos em aberto</small><b>${pac(m.pedido)}</b><span>pacotes</span></div>
      </div>
      ${!m.rendimento && m.receitas > 0 ? html`<p class="nota"><${Etiqueta} cor="laranja">Ficha sem rendimento</${Etiqueta}> preencha "Rende por receita" na ficha técnica para a conta sair certa.</p>` : ''}
      ${m.marcasLista.length > 0 && html`<div class="tabela-rolagem"><table class="tabela tabela-mini">
        <thead><tr><th>Marca (produto comercial)</th><th class="n">Pedido</th><th class="n">Programado para ela</th><th>Leitura</th></tr></thead>
        <tbody>${m.marcasLista.map((k) => html`<tr key=${k.pa.id}><td>${k.pa.nome}</td><td class="n">${pac(k.pedido)}</td><td class="n">${pac(k.marcado)}</td>
          <td>${leitura(k, m)}</td></tr>`)}</tbody></table></div>`}
    </section>`;
  })}</div>`;
}
function leitura(k, m) {
  if (k.pedido <= 0) return html`<small class="mudo">sem pedido; ${pac(k.marcado)} programados (sobra desta marca)</small>`;
  if (k.precisaLivre <= 0) return html`<${Etiqueta} cor="verde">✔ coberto pela produção desta marca</${Etiqueta}>${k.sobra > 0 ? html` <small>sobram ${pac(k.sobra)}</small>` : ''}`;
  return html`<small>${k.marcado > 0 ? `${pac(k.marcado)} da produção desta marca + ` : ''}precisa de <b>${pac(k.precisaLivre)}</b> das massas sem marca de ${m.nome}</small>`;
}
function NaoParam({ l }) {
  if (!l.length) return html`<${Vazio} texto="Todos os produtos dos pedidos estão ligados a uma massa." />`;
  return html`<p class="nota">Produtos vendidos no ERP que não estão ligados a uma massa (Cadastros › Produtos comerciais). Ficam fora da conta até serem parametrizados.</p>
    <${Tabela} id="fat.np" linhas=${l} chave="codigo" colunas=${[
      { chave: 'codigo', titulo: 'Código', render: (x) => html`<b>${x.codigo}</b>` },
      { chave: 'nome', titulo: 'Produto', render: (x) => html`${x.nome || '–'} <${TagNP} />` },
      { chave: 'motivo', titulo: 'Motivo', valor: (x) => (x.semFicha ? 1 : 0), render: (x) => (x.semFicha ? 'cadastrado, mas sem massa ligada' : 'não cadastrado em Produtos comerciais') },
      { chave: 'pedidos', titulo: 'Pedidos', num: true },
      { chave: 'pacotes', titulo: 'Pacotes', num: true, render: (x) => pac(x.pacotes) },
    ]} />`;
}

// =====================================================================
// 3. SIMULAÇÃO: muda a ordem e vê o que passa a faturar (ordem salva = de todos)
// =====================================================================
export function TelaFatSimulacao() {
  const { api } = useApp();
  const { d, erro, recarregar } = useFaturamento();
  const [ocupado, executar] = useAcao();
  const [ordem, setOrdem] = useState(null);   // lista de chaves (null = a salva)
  const [aberto, setAberto] = useState(null);
  const [hist, setHist] = useState(false);
  const pedidos = useMemo(() => (d ? montarPedidos(d.pedidos) : []), [d]);
  const salva = d?.ordem?.lista || null;
  const atual = useMemo(() => aplicarOrdem(pedidos, ordem || salva), [pedidos, ordem, salva]);
  const calc = useMemo(() => (d ? calcularFaturamento(d, atual) : null), [d, atual]);
  const chegada = useMemo(() => (d ? calcularFaturamento(d, pedidos).resumo : null), [d, pedidos]);
  if (!d) return html`<${Cabecalho} titulo="Simulação do faturamento" /><${Estado} erro=${erro} />`;
  const mudou = ordem !== null;
  const mover = d.pode_ordenar ? (de, para) => {
    const l = atual.map((p) => p.chave); const [x] = l.splice(de, 1); l.splice(Math.max(0, Math.min(l.length, para)), 0, x); setOrdem(l);
  } : null;
  const salvar = async () => {
    const r = await executar(() => api.rpc('faturamento_salvar_ordem', { p: atual.map((p) => p.chave) }), 'Ordem salva. Todos passam a ver esta ordem.');
    if (r !== null) { setOrdem(null); await recarregar(); }
  };
  const lista = calc.pedidos.map((p, i) => ({ ...p, pos: i }));
  const dif = calc.resumo.fatura - chegada.fatura;
  return html`
    <${Cabecalho} titulo="Simulação do faturamento" ajuda="Mude a ordem dos pedidos e veja na hora o que passa a faturar com a produção de hoje">
      <${Exportar} tabela="fat.sim" titulo="Simulação do faturamento" arquivo=${`simulacao-faturamento-${d.hoje}`} linhas=${lista} paisagem
        colunas=${[{ titulo: 'Ordem', valor: (p) => p.pos + 1 }, ...colunasExp()]} />
    </${Cabecalho}>
    <div class="fat-sim-barra">
      <span class="fat-sim-quem">${d.ordem ? html`<${Icone} nome="relogio" tam=${16} /> Ordem salva por <b>${(d.ordem.por || 'alguém').split(' ')[0]}</b> em ${dataHora(d.ordem.em)}`
        : html`<${Icone} nome="relogio" tam=${16} /> Ordem de chegada (ninguém mudou ainda)`}
        ${d.historico?.length > 0 && html` · <button type="button" class="link" onClick=${() => setHist(true)}>ver alterações</button>`}</span>
      ${mudou && html`<${Etiqueta} cor="laranja">ordem alterada, ainda não salva</${Etiqueta}>`}
      <span class="fat-sim-botoes">
        ${(mudou || salva) && d.pode_ordenar && html`<button type="button" class="btn btn-sec" disabled=${ocupado} onClick=${() => setOrdem(pedidos.map((p) => p.chave))}>Voltar à ordem de chegada</button>`}
        ${mudou && html`<button type="button" class="btn btn-sec" disabled=${ocupado} onClick=${() => setOrdem(null)}>Desfazer</button>`}
        ${mudou && d.pode_ordenar && html`<button type="button" class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>Salvar ordem</button>`}
      </span>
    </div>
    <${Resumo} r=${calc.resumo} aoVer=${() => {}} np=${calc.naoParam.length} aoNP=${() => {}} />
    ${dif !== 0 && html`<p class=${'fat-dif ' + (dif > 0 ? 'bom' : 'ruim')}>${dif > 0 ? '▲' : '▼'} Nesta ordem ${dif > 0 ? 'faturam' : 'deixam de faturar'} <b>${pl(Math.abs(dif), 'pedido', 'pedidos')}</b> ${dif > 0 ? 'a mais' : ''} do que na ordem de chegada
      (${moeda(calc.resumo.valorFatura)} × ${moeda(chegada.valorFatura)}).</p>`}
    <p class="nota">${mover ? 'Arraste o pedido pela alça ⠿ (ou clique e arraste o cartão; no celular, segure o cartão um instante e arraste) e solte na posição que quiser. ▲ ▼ também mudam a posição e ⤒ leva para o 1º lugar. ' : ''}O de cima é atendido primeiro. Pedido parcial não segura o pão: ele passa para os de baixo.</p>
    <${ListaOrdem} lista=${lista} mover=${mover} aoClicar=${setAberto} />
    ${aberto && html`<${ModalPedido} p=${aberto} calc=${aberto} aoFechar=${() => setAberto(null)} />`}
    ${hist && html`<${Modal} titulo="Alterações da ordem" aoFechar=${() => setHist(false)} semProtecao>
      <ul class="lista-alerta">${d.historico.map((h, i) => html`<li key=${i}><b>${h.por || 'Alguém'}</b> salvou a ordem em ${dataHora(h.em)} <small>${pl(h.itens, 'pedido', 'pedidos')} na lista</small></li>`)}</ul>
    </${Modal}>`}`;
}


// ---------------------------------------------------------------------
// LISTA ARRASTÁVEL (mouse e dedo, com Pointer Events):
//  · alça ⠿: arrasta na hora (mouse ou dedo)
//  · cartão: mouse = clicar e arrastar; dedo = SEGURAR um instante e arrastar (senão o dedo não rolaria a tela)
//  · os outros cartões abrem espaço; perto da borda da tela, a página rola sozinha
//  · teclado: alça com foco + seta ↑/↓ (e os botões ▲ ▼ ⤒)
// ---------------------------------------------------------------------
const SEGURAR_MS = 350;
function ListaOrdem({ lista, mover, aoClicar }) {
  const caixa = useRef(null);
  const st = useRef(null);          // arraste em andamento
  const [, redesenhar] = useState(0);
  const tick = () => redesenhar((x) => x + 1);

  useEffect(() => {   // no toque, depois de "segurar", impede a página de rolar enquanto arrasta
    const el = caixa.current; if (!el) return undefined;
    const bloquear = (e) => { if (st.current?.ativo) e.preventDefault(); };
    el.addEventListener('touchmove', bloquear, { passive: false });
    return () => el.removeEventListener('touchmove', bloquear);
  }, []);
  useEffect(() => () => { if (st.current?.timer) clearTimeout(st.current.timer); if (st.current?.rolar) clearInterval(st.current.rolar); }, []);

  const medir = () => [...caixa.current.querySelectorAll('.fat-card')].map((c) => { const r = c.getBoundingClientRect(); return { top: r.top + window.scrollY, h: r.height }; });
  const ativar = () => {
    const s = st.current; if (!s || s.ativo) return;
    s.ativo = true; s.rects = medir(); s.passo = s.rects.length > 1 ? s.rects[1].top - s.rects[0].top - s.rects[0].h : 8;
    try { navigator.vibrate && navigator.vibrate(30); } catch { /* sem vibração */ }
    s.rolar = setInterval(() => {   // rola a página quando o dedo/mouse está perto da borda
      const y = st.current?.y; if (y === undefined) return;
      const v = y < 70 ? -14 : y > window.innerHeight - 90 ? 14 : 0;
      if (v) { window.scrollBy(0, v); atualizar(); }
    }, 30);
    tick();
  };
  const atualizar = () => {
    const s = st.current; if (!s?.ativo) return;
    s.dy = s.y + window.scrollY - s.y0page;
    const r = s.rects[s.de]; const centro = r.top + r.h / 2 + s.dy;
    let para = 0;
    s.rects.forEach((x, j) => { if (j !== s.de && x.top + x.h / 2 < centro) para += 1; });
    s.para = para; tick();
  };
  const comecar = (e, i, imediato) => {
    if (!mover || e.button > 0) return;
    if (e.target.closest('button') && !e.target.closest('.fat-alca')) return;   // botões ▲ ▼ ⤒ continuam botões
    st.current = { de: i, para: i, y: e.clientY, x: e.clientX, y0page: e.clientY + window.scrollY, dy: 0, ativo: false, id: e.pointerId, toque: e.pointerType !== 'mouse', moveu: false };
    try { e.currentTarget.setPointerCapture(e.pointerId); } catch { /* ignora */ }
    if (imediato) { e.preventDefault(); ativar(); }
    else if (st.current.toque) st.current.timer = setTimeout(ativar, SEGURAR_MS);
  };
  const mexer = (e) => {
    const s = st.current; if (!s || e.pointerId !== s.id) return;
    const dist = Math.hypot(e.clientX - s.x, (e.clientY + window.scrollY) - s.y0page);
    if (!s.ativo) {
      if (s.toque) { if (dist > 10) { clearTimeout(s.timer); st.current = null; } return; }   // o dedo quis rolar a tela
      if (dist > 6) ativar(); else return;                                                     // mouse: arrastou de verdade
    }
    e.preventDefault(); s.moveu = true; s.y = e.clientY; atualizar();
  };
  const soltar = (e, cancelou) => {
    const s = st.current; if (!s || (e && e.pointerId !== s.id)) return;
    clearTimeout(s.timer); clearInterval(s.rolar);
    st.current = null;
    if (s.ativo) {
      if (!cancelou && s.para !== s.de) mover(s.de, s.para);
      s.fimArraste = Date.now(); ultimoArraste.current = Date.now(); tick();
    }
  };
  const ultimoArraste = useRef(0);
  const teclado = (e, i) => {
    if (!mover) return;
    if (e.key === 'ArrowUp' && i > 0) { e.preventDefault(); mover(i, i - 1); focar(i - 1); }
    if (e.key === 'ArrowDown' && i < lista.length - 1) { e.preventDefault(); mover(i, i + 1); focar(i + 1); }
  };
  const focar = (i) => setTimeout(() => caixa.current?.querySelectorAll('.fat-alca')[i]?.focus(), 30);

  const s = st.current?.ativo ? st.current : null;
  const deslocar = (j) => {
    if (!s || j === s.de) return 0;
    const h = s.rects[s.de].h + s.passo;
    if (s.de < s.para && j > s.de && j <= s.para) return -h;
    if (s.para < s.de && j >= s.para && j < s.de) return h;
    return 0;
  };
  if (!lista.length) return html`<${Vazio} texto="Nenhum pedido em aberto." />`;
  return html`<div class=${'fat-lista' + (s ? ' arrastando' : '')} ref=${caixa} role="list" aria-label="Ordem dos pedidos">
    ${lista.map((p, i) => {
      const meu = s && i === s.de;
      const estilo = meu ? { transform: `translateY(${s.dy}px)` } : s ? { transform: `translateY(${deslocar(i)}px)` } : null;
      return html`<div key=${p.chave} role="listitem" class=${'fat-card sit-' + p.situacao + (meu ? ' pego' : '') + (mover ? '' : ' so-ver')} style=${estilo}
        onPointerDown=${(e) => comecar(e, i, false)} onPointerMove=${mexer} onPointerUp=${(e) => soltar(e)} onPointerCancel=${(e) => soltar(e, true)}
        onContextMenu=${(e) => { if (st.current) e.preventDefault(); }}
        onClick=${(e) => { if (Date.now() - ultimoArraste.current < 300 || e.target.closest('button')) return; aoClicar(p); }}>
        ${mover && html`<button type="button" class="fat-alca" aria-label=${`Arrastar o pedido ${p.numero} (${i + 1}º). Use as setas para cima e para baixo.`} title="Arraste para mudar a posição"
          onPointerDown=${(e) => { e.stopPropagation(); comecar(e, i, true); }} onPointerMove=${mexer} onPointerUp=${(e) => soltar(e)} onPointerCancel=${(e) => soltar(e, true)}
          onKeyDown=${(e) => teclado(e, i)}>⠿</button>`}
        <b class="fat-pos">${i + 1}º</b>
        <div class="fat-card-ped"><b>${p.numero}</b><span>${p.cliente}</span></div>
        <div class="fat-card-data"><small>${data(p.data)}</small><${Dias} n=${Math.max(0, diasEntre(p.data, hojeISO()))} /></div>
        <div class="fat-card-sit"><${Situacao} p=${p} />${faltaTexto(p) !== '–' ? faltaTexto(p) : ''}</div>
        <div class="fat-card-num fat-card-pac"><b>${pac(p.pacotes)}</b><small>pacotes</small></div>
        <div class="fat-card-num fat-card-val"><b>${valor(p)}</b></div>
        ${mover && html`<span class="fat-ordem">
          <button type="button" class="btn-icone" aria-label=${`Subir o pedido ${p.numero}`} disabled=${i === 0} onClick=${() => mover(i, i - 1)}>▲</button>
          <button type="button" class="btn-icone" aria-label=${`Descer o pedido ${p.numero}`} disabled=${i === lista.length - 1} onClick=${() => mover(i, i + 1)}>▼</button>
          <button type="button" class="btn-icone" title="Levar para o 1º lugar" aria-label=${`Levar o pedido ${p.numero} para o 1º lugar`} disabled=${i === 0} onClick=${() => mover(i, 0)}>⤒</button></span>`}
      </div>`;
    })}</div>`;
}
