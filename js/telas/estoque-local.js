// =====================================================================
// ESTOQUE POR LOCAL — consulta por unidade e local, em 4 formatos:
// resumo da empresa · mapa (unidades/locais nas colunas) · detalhado ·
// transferências em aberto. Trânsito: na visão da empresa é positivo e
// somado; numa unidade/local, soma no destino ("chegando") e na origem
// aparece só como aviso ("saindo").
// =====================================================================
import { html, useState, useEffect, useMemo, useApp, Cabecalho, Abas, Busca, Tabela, Etiqueta, Vazio, Filtros, MultiEscolha, casaVarios, useFiltroSalvo } from '../ui.js';
import { MP_EMB_LISTA, casaCategoria, textoVarios, num, qu, moeda, moedaUnit, contem, TIPOS_PRODUTO, tipoProduto, operaLocal, ehGestao, dataHora, pl, SITUACAO_TRANSF } from '../util.js';
import { Exportar } from '../exportar.js';
import { nomeLocal, minutos, tempoTexto } from '../producao-util.js';

const VISOES = [
  { id: 'resumo', icone: 'painel', titulo: 'Resumo da empresa' }, { id: 'mapa', icone: 'mapa', titulo: 'Mapa por unidade / local' },
  { id: 'detalhe', icone: 'lista', titulo: 'Detalhado por produto e local' }, { id: 'transito', icone: 'transferencias', titulo: 'Transferências em aberto' },
];

export function TelaEstoqueLocal() {
  const { dados, papeis, podeFazer, estadoRota } = useApp();
  const gestao = ehGestao(papeis);
  const verCusto = podeFazer('custos');
  // v2.49.1: filtros lembrados por usuário (listas: vazia = todos); busca só enquanto o sistema está aberto
  const permitidos = dados.locais.filter((l) => l.ativo && (gestao || operaLocal(papeis, l)));
  const LIMPO = { visao: 'resumo', unid: [], loc: [], tipo: [], busca: '', soSaldo: true, soMov: false };
  const F = useFiltroSalvo('filtro.estoque-local', { padrao: { ...LIMPO, tipo: MP_EMB_LISTA }, limpo: LIMPO, memoria: ['busca'], naoFiltro: ['visao'],
    rota: estadoRota?.visao ? { visao: estadoRota.visao } : null,
    validos: { unid: dados.unidades.filter((u) => u.ativa).map((u) => u.id), loc: permitidos.map((l) => l.id), tipo: Object.keys(TIPOS_PRODUTO), visao: VISOES.map((v) => v.id) } });
  const [visao, setVisao] = F.campo('visao');
  const [unid] = F.campo('unid');
  const [loc, setLoc] = F.campo('loc');
  const [tipo, setTipo] = F.campo('tipo');
  const [busca, setBusca] = F.campo('busca');
  const [soSaldo, setSoSaldo] = F.campo('soSaldo');
  const [soMov, setSoMov] = F.campo('soMov');
  const multi = dados.unidades.filter((u) => u.ativa).length > 1;

  // locais que a pessoa pode ver (gestão vê todos; operador vê os seus)
  const locaisDaUnid = permitidos.filter((l) => casaVarios(unid, l.unidade_id));
  const escopo = locaisDaUnid.filter((l) => casaVarios(loc, l.id));
  const ids = new Set(escopo.map((l) => l.id));
  const tudo = !unid.length && !loc.length && gestao;

  const calc = useMemo(() => {
    const porProd = new Map();
    const pega = (pid) => { if (!porProd.has(pid)) porProd.set(pid, { porLocal: new Map(), transito: 0, chegando: 0, saindo: 0, q2: 0 }); return porProd.get(pid); };
    dados.estoqueLocal.forEach((e) => {
      if (!ids.has(e.local_id)) return;
      const c = pega(e.produto_id);
      c.porLocal.set(e.local_id, { disp: Number(e.disponivel), sep: Number(e.separado), q2: Number(e.qtd2_disponivel) + Number(e.qtd2_separado), chegando: 0, saindo: 0 });
    });
    const enviadas = dados.transferencias.filter((t) => t.situacao === 'enviada');
    dados.transfItens.forEach((i) => {
      const t = enviadas.find((x) => x.id === i.transferencia_id); if (!t) return;
      const q = Number(i.quantidade); const o = ids.has(t.origem_id); const d = ids.has(t.destino_id);
      if (!o && !d) return;
      const c = pega(i.produto_id);
      const lc = (lid) => { if (!c.porLocal.has(lid)) c.porLocal.set(lid, { disp: 0, sep: 0, q2: 0, chegando: 0, saindo: 0 }); return c.porLocal.get(lid); };
      if (o && d) { c.transito += q; lc(t.origem_id).saindo += q; lc(t.destino_id).chegando += q; }
      else if (d) { c.chegando += q; lc(t.destino_id).chegando += q; }
      else { c.saindo += q; lc(t.origem_id).saindo += q; }
    });
    return porProd;
  }, [dados.carregadoEm, unid.join(), loc.join(), papeis]);

  const produtos = dados.produtos.filter((p) => p.controla_estoque && casaCategoria(tipo, tipoProduto(p))
    && contem(`${p.codigo} ${p.descricao} ${p.grupo || ''} ${p.marca || ''}`, busca));
  const linhas = produtos.map((p) => {
    const c = calc.get(p.id) || { porLocal: new Map(), transito: 0, chegando: 0, saindo: 0 };
    let disp = 0, sep = 0, q2 = 0; c.porLocal.forEach((v) => { disp += v.disp; sep += v.sep; q2 += v.q2; });
    const total = disp + sep + c.transito + c.chegando;
    return { id: p.id, p, c, disp, sep, transito: c.transito, chegando: c.chegando, saindo: c.saindo, total, q2, valor: total * Number(p.custo_medio || 0) };
  }).filter((l) => (!soSaldo || Math.abs(l.total) > 0.0001 || l.saindo > 0) && (!soMov || l.sep > 0 || l.transito > 0 || l.chegando > 0 || l.saindo > 0));

  const nFiltros = [unid.length, loc.length, tipo.length, !soSaldo, soMov].filter(Boolean).length;
  const unidades = dados.unidades.filter((u) => u.ativa);
  // filtros + (contagem, Exportar, Colunas) numa faixa só: cada formato passa as ações dele
  const barra = (acoes) => html`<${Filtros} ativos=${nFiltros} acoes=${acoes} aoLimpar=${F.ativo && F.limpar} fixo=${html`<div class="busca"><${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Buscar produto, grupo, marca" /></div>`}>
    ${multi && html`<${MultiEscolha} todos="Todas as unidades" rotulo="Unidades" valor=${unid} aoMudar=${(v) => F.mudar({ unid: v, loc: [] })}
      opcoes=${unidades.map((u) => ({ valor: String(u.id), rotulo: u.nome }))} />`}
    <${MultiEscolha} todos=${gestao ? 'Todos os locais' : 'Todos os meus locais'} rotulo="Locais" valor=${loc} aoMudar=${setLoc}
      opcoes=${locaisDaUnid.map((l) => ({ valor: String(l.id), rotulo: nomeLocal(dados, l.id) }))} />
    <${MultiEscolha} todos="Todos os tipos" rotulo="Tipos" valor=${tipo} aoMudar=${setTipo}
      opcoes=${Object.entries(TIPOS_PRODUTO).map(([k, v]) => ({ valor: k, rotulo: v }))} />
    <label class="check"><input type="checkbox" checked=${soSaldo} onChange=${(e) => setSoSaldo(e.target.checked)} /> só com saldo</label>
    <label class="check"><input type="checkbox" checked=${soMov} onChange=${(e) => setSoMov(e.target.checked)} /> só com separado ou trânsito</label>
  </${Filtros}>`;
  const rotuloEscopo = tudo ? 'Empresa toda' : [unid.length && textoVarios(unid.map(Number), Object.fromEntries(unidades.map((u) => [u.id, u.nome])), ''),
    loc.length ? loc.map((x) => nomeLocal(dados, Number(x))).join(', ') : (gestao ? 'todos os locais' : 'meus locais')].filter(Boolean).join(' · ');
  const rotuloTipo = textoVarios(tipo, TIPOS_PRODUTO, 'todos os tipos');
  const un = (l, v) => qu(v, l.p.unidade_estoque);

  return html`
    <${Cabecalho} titulo="Estoque por local" sub=${`${rotuloEscopo} · disponível + separado + o que está chegando. O que está saindo aparece só como aviso.`} />
    <${Abas} abas=${VISOES} ativa=${visao} aoMudar=${setVisao} />
    ${visao === 'resumo' && html`<${Resumo} barra=${barra} linhas=${linhas} tudo=${tudo} verCusto=${verCusto} un=${un} rotulo=${`${rotuloEscopo} · ${rotuloTipo}`} />`}
    ${visao === 'mapa' && html`<${Mapa} barra=${barra} linhas=${linhas} escopo=${escopo} unid=${unid} multi=${multi} tudo=${tudo} un=${un} rotulo=${`${rotuloEscopo} · ${rotuloTipo}`} />`}
    ${visao === 'detalhe' && html`<${Detalhado} barra=${barra} linhas=${linhas} un=${un} rotulo=${`${rotuloEscopo} · ${rotuloTipo}`} verCusto=${verCusto} />`}
    ${visao === 'transito' && html`<${Abertas} ids=${new Set(permitidos.map((l) => l.id))} gestao=${gestao} />`}`;
}

// v2.53 (dono, 30/12): último custo de entrada de cada produto (mesma função da Central de Custos; o banco confere o papel)
function useUltimoCusto(ligado) {
  const { api, dados } = useApp();
  const [mapa, setMapa] = useState(() => new Map());
  useEffect(() => {
    if (!ligado) return undefined;
    let vivo = true;
    api.rpc('custos_produtos', {}).then((l) => { if (vivo) setMapa(new Map((l || []).map((x) => [Number(x.produto_id), Number(x.ultimo_custo)]))); }).catch(() => {});
    return () => { vivo = false; };
  }, [ligado, dados.carregadoEm]);
  return mapa;
}

function Resumo({ barra, linhas, tudo, verCusto, un, rotulo }) {
  const ultimo = useUltimoCusto(verCusto);
  const cm = (l) => Number(l.p.custo_medio || 0);
  const uc = (l) => ultimo.get(Number(l.p.id)) || 0;
  const segunda = (l) => (l.p.unidade2 && l.q2 > 0 ? html`<small> · ${num(l.q2, 0)} ${l.p.unidade2}${l.q2 === 1 ? '' : 's'}</small>` : '');
  const cols = [
    { chave: 'cod', titulo: 'Código', valor: (l) => l.p.codigo, render: (l) => l.p.codigo }, { chave: 'p', titulo: 'Produto', valor: (l) => l.p.descricao, render: (l) => html`<b>${l.p.descricao}</b>`, classe: 'col-desc' }, { chave: 'marca', titulo: 'Marca', valor: (l) => l.p.marca || '', render: (l) => l.p.marca || '–' },
    { chave: 'tipo', titulo: 'Tipo', valor: (l) => TIPOS_PRODUTO[tipoProduto(l.p)], render: (l) => html`<small>${TIPOS_PRODUTO[tipoProduto(l.p)]}</small>` },
    { chave: 'disp', titulo: 'Disponível', num: true, render: (l) => html`${un(l, l.disp)}${segunda(l)}` },
    { chave: 'sep', titulo: 'Separado', num: true, render: (l) => (l.sep ? un(l, l.sep) : '–') },
    { chave: 'transito', titulo: tudo ? 'Em trânsito' : 'Chegando (+)', num: true, valor: (l) => l.transito + l.chegando, render: (l) => (l.transito + l.chegando ? html`<span class="texto-azul">+${un(l, l.transito + l.chegando)}</span>` : '–') },
    ...(!tudo ? [{ chave: 'saindo', titulo: 'Saindo (aviso)', num: true, render: (l) => (l.saindo ? html`<span class="texto-cinza">−${un(l, l.saindo)}</span>` : '–') }] : []),
    { chave: 'total', titulo: 'Total', num: true, render: (l) => html`<b>${un(l, l.total)}</b>` },
    ...(verCusto ? [{ chave: 'cm', titulo: 'C. médio', num: true, valor: cm, render: (l) => moedaUnit(cm(l)) },
      { chave: 'uc', titulo: 'Últ. custo', num: true, valor: uc, render: (l) => moedaUnit(uc(l)) },
      { chave: 'valor', titulo: 'Valor (c. médio)', num: true, render: (l) => moeda(l.valor) }] : []),
  ];
  const exp = [{ titulo: 'Código', valor: (l) => l.p.codigo }, { titulo: 'Produto', valor: (l) => l.p.descricao, largura: 34 }, { titulo: 'Unid.', valor: (l) => l.p.unidade_estoque },
    { titulo: 'Disponível', valor: (l) => l.disp, num: true }, { titulo: 'Separado', valor: (l) => l.sep, num: true },
    { titulo: tudo ? 'Em trânsito' : 'Chegando', valor: (l) => l.transito + l.chegando, num: true }, ...(!tudo ? [{ titulo: 'Saindo (aviso)', valor: (l) => l.saindo, num: true }] : []),
    { titulo: 'Total', valor: (l) => l.total, num: true }, ...(verCusto ? [{ titulo: 'C. médio', valor: cm, texto: (l) => moedaUnit(cm(l)), num: true },
      { titulo: 'Últ. custo', valor: uc, texto: (l) => moedaUnit(uc(l)), num: true }, { titulo: 'Valor', valor: (l) => Math.round(l.valor * 100) / 100, num: true }] : [])];
  const valor = linhas.reduce((s, l) => s + l.valor, 0);
  return html`${barra(html`<span class="nota">${pl(linhas.length, 'produto', 'produtos')}${verCusto ? ` · ${moeda(valor)}` : ''}</span>
    <${Exportar} tabela="estoque-local.resumo" titulo="Estoque por local · resumo" filtros=${rotulo} arquivo="estoque-resumo" colunas=${exp} linhas=${linhas} />`)}
    <${Tabela} id="estoque-local.resumo" linhas=${linhas} colunas=${cols} vazio="Nenhum produto com estes filtros." ordemInicial=${{ chave: 'p', dir: 1 }} />`;
}

function Mapa({ barra, linhas, escopo, unid, multi, tudo, un, rotulo }) {
  const { dados } = useApp();
  // colunas: unidades (quando "todas" e há mais de uma) ou os locais
  const porUnidade = multi && !unid.length;
  const colunas = porUnidade ? dados.unidades.filter((u) => u.ativa && escopo.some((l) => l.unidade_id === u.id)).map((u) => ({ id: u.id, nome: u.nome, locais: escopo.filter((l) => l.unidade_id === u.id).map((l) => l.id) }))
    : escopo.map((l) => ({ id: l.id, nome: l.nome, locais: [l.id] }));
  const cel = (l, c) => c.locais.reduce((s, lid) => { const v = l.c.porLocal.get(lid); return s + (v ? v.disp + v.sep + (porUnidade ? 0 : v.chegando - (tudo ? v.chegando : 0)) : 0); }, 0);
  const cols = [
    { chave: 'p', titulo: 'Produto', valor: (l) => l.p.descricao, render: (l) => html`<b>${l.p.descricao}</b>`, classe: 'col-desc' }, { chave: 'un', titulo: 'Unid.', render: (l) => html`${l.p.unidade_estoque}` },
    ...colunas.map((c) => ({ chave: 'c' + c.id, titulo: c.nome, num: true, valor: (l) => cel(l, c), render: (l) => { const v = cel(l, c); return v ? num(v, 3) : html`<span class="texto-cinza">–</span>`; } })),
    { chave: 'tr', titulo: tudo ? 'Em trânsito' : 'Chegando', num: true, valor: (l) => l.transito + l.chegando, render: (l) => (l.transito + l.chegando ? html`<span class="texto-azul">+${num(l.transito + l.chegando, 3)}</span>` : '–') },
    { chave: 'total', titulo: 'Total', num: true, render: (l) => html`<b>${num(l.total, 3)}</b>` },
  ];
  const exp = [{ titulo: 'Produto', valor: (l) => l.p.descricao, largura: 34 }, { titulo: 'Unid.', valor: (l) => l.p.unidade_estoque },
    ...colunas.map((c) => ({ titulo: c.nome, valor: (l) => cel(l, c), num: true })), { titulo: tudo ? 'Em trânsito' : 'Chegando', valor: (l) => l.transito + l.chegando, num: true },
    { titulo: 'Total', valor: (l) => l.total, num: true }];
  return html`${barra(html`<span class="nota" title=${`Cada coluna = disponível + separado ${porUnidade ? 'da unidade' : 'do local'}.`}>${pl(linhas.length, 'produto', 'produtos')} · disponível + separado</span>
    <${Exportar} tabela="estoque-local.mapa" titulo="Estoque por local · mapa" filtros=${rotulo} arquivo="estoque-mapa" colunas=${exp} linhas=${linhas} />`)}
    <${Tabela} id="estoque-local.mapa" linhas=${linhas} colunas=${cols} vazio="Nenhum produto com estes filtros." ordemInicial=${{ chave: 'p', dir: 1 }} />`;
}

function Detalhado({ barra, linhas, un, rotulo, verCusto }) {
  const { dados } = useApp();
  const linhasExp = linhas.flatMap((l) => [...l.c.porLocal.entries()].map(([lid, v]) => ({ l, lid, v })));
  return html`${barra(html`<span class="nota">${pl(linhas.length, 'produto', 'produtos')}</span>
    <${Exportar} titulo="Estoque por local · detalhado" filtros=${rotulo} arquivo="estoque-detalhado" linhas=${linhasExp} colunas=${[
      { titulo: 'Produto', valor: (x) => x.l.p.descricao, largura: 32 }, { titulo: 'Local', valor: (x) => nomeLocal(dados, x.lid), largura: 22 }, { titulo: 'Unid.', valor: (x) => x.l.p.unidade_estoque },
      { titulo: 'Disponível', valor: (x) => x.v.disp, num: true }, { titulo: 'Separado', valor: (x) => x.v.sep, num: true },
      { titulo: 'Saindo', valor: (x) => x.v.saindo, num: true }, { titulo: 'Chegando', valor: (x) => x.v.chegando, num: true },
      { titulo: 'Total do local', valor: (x) => x.v.disp + x.v.sep + x.v.chegando, num: true }]} />`)}
    ${!linhas.length ? html`<${Vazio} texto="Nenhum produto com estes filtros." />` : html`<div class="tabela-rolagem"><table class="tabela tabela-det">
      <thead><tr><th>Produto / local</th><th class="n">Disponível</th><th class="n">Separado</th><th class="n">Saindo (aviso)</th><th class="n">Chegando (+)</th><th class="n">Total</th>${verCusto && html`<th class="n">Valor</th>`}</tr></thead>
      <tbody>${linhas.map((l) => html`
        <tr class="det-prod"><td><b>${l.p.descricao}</b> <small>${l.p.codigo}</small></td><td class="n"><b>${un(l, l.disp)}</b></td><td class="n">${l.sep ? un(l, l.sep) : '–'}</td>
          <td class="n">${l.saindo ? `−${un(l, l.saindo)}` : '–'}</td><td class="n">${l.transito + l.chegando ? `+${un(l, l.transito + l.chegando)}` : '–'}</td><td class="n"><b>${un(l, l.total)}</b></td>
          ${verCusto && html`<td class="n">${moeda(l.valor)}</td>`}</tr>
        ${[...l.c.porLocal.entries()].sort((a, b) => (dados.mapa.local.get(a[0])?.ordem || 0) - (dados.mapa.local.get(b[0])?.ordem || 0)).map(([lid, v]) => html`<tr class="det-local">
          <td data-rotulo="Local">↳ ${nomeLocal(dados, lid)}</td><td class="n" data-rotulo="Disponível">${un(l, v.disp)}${l.p.unidade2 && v.q2 ? html` <small>(${num(v.q2, 0)} ${l.p.unidade2})</small>` : ''}</td>
          <td class="n" data-rotulo="Separado">${v.sep ? un(l, v.sep) : '–'}</td><td class="n texto-cinza" data-rotulo="Saindo">${v.saindo ? `−${un(l, v.saindo)}` : '–'}</td>
          <td class="n texto-azul" data-rotulo="Chegando">${v.chegando ? `+${un(l, v.chegando)}` : '–'}</td><td class="n" data-rotulo="Total">${un(l, v.disp + v.sep + v.chegando)}</td>
          ${verCusto && html`<td class="n"></td>`}</tr>`)}`)}</tbody></table></div>`}`;
}

function Abertas({ ids, gestao }) {
  const { dados, ir } = useApp();
  const lista = dados.transferencias.filter((t) => gestao || ids.has(t.origem_id) || ids.has(t.destino_id))
    .map((t) => ({ ...t, itens: dados.transfItens.filter((i) => i.transferencia_id === t.id) }));
  return html`<${Tabela} id="estoque-local.abertas" linhas=${lista} aoClicar=${(t) => ir('transferencias', { abrir: { id: t.id } })} vazio="Nenhuma transferência em aberto (separada ou em trânsito)."
    ordemInicial=${{ chave: 'id', dir: -1 }} colunas=${[
      { chave: 'id', titulo: 'Nº', num: true },
      { chave: 'sit', titulo: 'Situação', valor: (t) => t.situacao, render: (t) => html`<${Etiqueta} cor=${t.situacao === 'enviada' ? 'azul' : 'laranja'}>${SITUACAO_TRANSF[t.situacao]}</${Etiqueta}>` },
      { chave: 'rota', titulo: 'Origem → destino', valor: (t) => nomeLocal(dados, t.origem_id), render: (t) => html`${nomeLocal(dados, t.origem_id)} → <b>${nomeLocal(dados, t.destino_id)}</b>` },
      { chave: 'itens', titulo: 'Itens', render: (t) => html`<small>${t.itens.map((i) => `${num(i.quantidade, 3)} ${dados.mapa.produto.get(i.produto_id)?.unidade_estoque} ${dados.mapa.produto.get(i.produto_id)?.descricao}`).join(' · ')}</small>` },
      { chave: 'desde', titulo: 'Há quanto tempo', valor: (t) => t.enviado_em || t.separado_em, render: (t) => tempoTexto(minutos(t.enviado_em || t.separado_em)) },
      { chave: 'quem', titulo: 'Quem', render: (t) => html`<small>${dados.mapa.perfil.get(t.enviado_por || t.separado_por)?.nome || ''}</small>` },
    ]} />`;
}
