// Posição de estoque: saldo, valor, consumo médio, cobertura, mínimos, sugestão de compra
import { html, useState, useMemo, useEffect, useApp, Modal, Busca, Etiqueta, Cabecalho, Tabela, avisar, Filtros, MultiEscolha, casaVarios, useFiltroSalvo } from '../ui.js';
import { STATUS_ESTOQUE } from '../calc.js';
import { veValores, CATEGORIAS, qtd, num, moeda, contem, qtdDupla, dataHora, hojeISO, mensagemErro, qu, plural, pl } from '../util.js';
import { pdfTabela } from '../export.js';
import { AvisoRecebimentos } from '../resumos.js';
import { Exportar } from '../exportar.js';
import { Icone } from '../icones.js';

const v = (x, c = 2) => (x === null || x === undefined ? '–' : num(x, c));
// v2.50 (decisão 008): produto com poucos dias de uso = a média ainda pode mudar bastante
const curto = (p) => p.historico_curto && html`<small class="hist-curto">histórico curto · ${pl(p.dias_historico, 'dia', 'dias')}</small>`;
const esperaMinimo = (p) => (p.dias_faltam > 0 ? `faltam ${pl(p.dias_faltam, 'dia', 'dias')} de histórico`.replace('faltam 1 ', 'falta 1 ') : 'sem consumo no período');

export function TelaEstoque() {
  const { dados, estadoRota, setEstadoRota, ir, papeis } = useApp();
  const vv = veValores(papeis);   // pesagem/padeiro: sem custo nem valor
  // filtros de vários (lista vazia = todos). Padrão: matéria-prima e embalagem (o resto quase não se usa)
  // v2.49.1: filtros lembrados por usuário; vindo de cartão/aviso (estadoRota), vale só nesta visita
  const rota = estadoRota?.categoria || estadoRota?.status ? {
    ...(estadoRota.categoria ? { cats: [estadoRota.categoria] } : {}),
    ...(estadoRota.status ? { status: estadoRota.status === 'alerta' ? ['zerado', 'critico'] : [estadoRota.status] } : {}) } : null;
  const LIMPO = { agrupar: false, cats: [], status: [], grupo: [], classif: [], busca: '' };
  const F = useFiltroSalvo('filtro.posicao-estoque', { padrao: { ...LIMPO, cats: ['materia_prima', 'embalagem'] }, limpo: LIMPO, memoria: ['busca'], naoFiltro: ['agrupar'], rota,
    validos: { cats: Object.keys(CATEGORIAS), status: Object.keys(STATUS_ESTOQUE) } });
  const [cats, setCats] = F.campo('cats');
  const [status, setStatus] = F.campo('status');
  const [busca, setBusca] = F.campo('busca');
  const [completo, setCompleto] = useState(window.innerWidth > 760);
  const [aberto, setAberto] = useState(null);
  const [grupo, setGrupo] = F.campo('grupo');
  const [classif, setClassif] = F.campo('classif');
  const [agrupar, setAgrupar] = F.campo('agrupar');
  useEffect(() => { if (estadoRota) setEstadoRota(null); }, []);
  const distintos = (l, c) => [...new Set(l.map((x) => x[c]).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'pt-BR'));
  const grupos = distintos(dados.produtos, 'grupo');
  const classifs = distintos(dados.produtos.filter((p) => casaVarios(grupo, p.grupo)), 'classificacao');

  const linhas = useMemo(() => dados.ind.filter((p) => p.ativo && casaVarios(cats, p.categoria) && casaVarios(status, p.status)
    && casaVarios(grupo, p.grupo) && casaVarios(classif, p.classificacao)
    && contem(`${p.codigo} ${p.descricao} ${p.marca || ''}`, busca)), [dados, cats, status, busca, grupo, classif]);
  // visão somada por grupo + classificação (ex.: toda a farinha tipo A, de todas as marcas)
  const grupos2 = useMemo(() => {
    const m = new Map();
    for (const p of linhas) {
      const k = `${p.grupo || '(sem grupo)'}|${p.classificacao || ''}|${p.unidade_estoque}`;
      const g = m.get(k) || { k, grupo: p.grupo || '(sem grupo)', classificacao: p.classificacao || '', unidade: p.unidade_estoque, itens: [], saldo: 0, valor: 0, media: 0, receber: 0, pior: 9 };
      g.itens.push(p); g.saldo += p.saldo; g.valor += p.valor; g.media += p.media_dia; g.receber += p.a_receber; g.pior = Math.min(g.pior, p.status_ordem);
      m.set(k, g);
    }
    return [...m.values()].map((g) => ({ ...g, cobertura: g.media > 0 ? g.saldo / g.media : null,
      statusPior: Object.entries(STATUS_ESTOQUE).find(([, v]) => v.ordem === g.pior)?.[0] || 'ok' }));
  }, [linhas]);
  const valorTotal = linhas.reduce((s, p) => s + p.valor, 0);
  const params = dados.params;

  const colunas = [
    { chave: 'codigo', titulo: 'Código', render: (p) => html`<b>${p.codigo}</b>`, exp: (p) => p.codigo },
    { chave: 'descricao', titulo: 'Descrição', classe: 'col-desc', exp: (p) => p.descricao, largura: 34 },
    completo && { chave: 'grupo', titulo: 'Grupo', render: (p) => p.grupo || '–', exp: (p) => p.grupo },
    { chave: 'classificacao', titulo: 'Classif.', render: (p) => (p.classificacao ? html`<${Etiqueta} cor="azul">${p.classificacao}</${Etiqueta}>` : '–'), exp: (p) => p.classificacao },
    completo && { chave: 'categoria', titulo: 'Categoria', render: (p) => CATEGORIAS[p.categoria], exp: (p) => CATEGORIAS[p.categoria] },
    { chave: 'saldo', titulo: 'Saldo (unid. padrão)', num: true, render: (p) => html`${qtd(p.saldo)} <small>${plural(p.unidade_estoque, p.saldo)}</small>`, exp: (p) => p.saldo, txt: (p) => `${qu(p.saldo, p.unidade_estoque)}` },
    { chave: 'saldo_compra', titulo: 'Saldo (embalagem do fornecedor)', num: true, render: (p) => (p.unidade_compra ? html`${num(p.saldo_compra, 2)} <small>${plural(p.unidade_compra, p.saldo_compra)}</small>` : '–'),
      exp: (p) => (p.unidade_compra ? Math.round(p.saldo_compra * 100) / 100 : ''), txt: (p) => (p.unidade_compra ? `${qu(p.saldo_compra, p.unidade_compra, 2)} (1 = ${qu(Number(p.fator_compra), p.unidade_estoque)})` : '') },
    { chave: 'conversao', titulo: 'Conversão', valor: (p) => (p.unidade_compra ? Number(p.fator_compra) : 0), render: (p) => (p.unidade_compra ? `1 ${p.unidade_compra} = ${qu(Number(p.fator_compra), p.unidade_estoque)}` : '–'), exp: (p) => (p.unidade_compra ? `1 ${p.unidade_compra} = ${qu(Number(p.fator_compra), p.unidade_estoque)}` : '') },
    vv && completo && { chave: 'custo_medio', titulo: 'Custo médio', num: true, render: (p) => moeda(p.custo_medio), exp: (p) => p.custo_medio, txt: (p) => moeda(p.custo_medio) },
    vv && { chave: 'valor', titulo: 'Valor total', num: true, render: (p) => moeda(p.valor), exp: (p) => Math.round(p.valor * 100) / 100, txt: (p) => moeda(p.valor) },
    completo && { chave: 'media_dia', titulo: 'Consumo/dia', num: true, render: (p) => html`${v(p.media_dia)}${curto(p)}`, exp: (p) => p.media_dia, txt: (p) => v(p.media_dia) },
    completo && { chave: 'media_semana', titulo: 'Consumo/semana', num: true, render: (p) => v(p.media_semana, 1), exp: (p) => p.media_semana, txt: (p) => v(p.media_semana, 1) },
    completo && { chave: 'media_mes', titulo: 'Consumo/mês', num: true, render: (p) => v(p.media_mes, 1), exp: (p) => p.media_mes, txt: (p) => v(p.media_mes, 1) },
    { chave: 'cobertura', titulo: 'Cobertura (dias)', num: true, valor: (p) => p.cobertura ?? 99999, render: (p) => (p.cobertura === null ? '–' : html`${num(p.cobertura, 1)}${curto(p)}`), exp: (p) => p.cobertura, txt: (p) => v(p.cobertura, 1) },
    completo && { chave: 'min_definido', titulo: 'Mín. definido', num: true, render: (p) => v(p.min_definido, 1), exp: (p) => p.min_definido, txt: (p) => v(p.min_definido, 1) },
    completo && { chave: 'min_calculado', titulo: 'Mín. calculado', num: true, render: (p) => (p.min_calculado === null ? html`<small title=${esperaMinimo(p)}>aguardando</small>` : v(p.min_calculado, 1)),
      exp: (p) => p.min_calculado, txt: (p) => v(p.min_calculado, 1) },
    completo && { chave: 'a_receber', titulo: 'A receber', num: true, render: (p) => (p.a_receber ? v(p.a_receber, 1) : '–'), exp: (p) => p.a_receber, txt: (p) => (p.a_receber ? v(p.a_receber, 1) : '') },
    { chave: 'sugestao_compra', titulo: 'Sugestão de compra', num: true, render: (p) => (p.sugestao_compra ? html`<b>${p.sugestao_compra}</b> <small>${plural(p.unidade_compra || p.unidade_estoque, p.sugestao_compra)}</small>` : '–'),
      exp: (p) => p.sugestao_compra, txt: (p) => (p.sugestao_compra ? qu(p.sugestao_compra, p.unidade_compra || p.unidade_estoque, 0) : '') },
    { chave: 'status_ordem', titulo: 'Situação', render: (p) => html`<${Etiqueta} cor=${STATUS_ESTOQUE[p.status].cor}>${STATUS_ESTOQUE[p.status].rotulo}</${Etiqueta}>`, exp: (p) => STATUS_ESTOQUE[p.status].rotulo },
  ].filter(Boolean);

  const colsExp = colunas.map((c) => ({ titulo: c.titulo, valor: c.exp, texto: c.txt || c.exp, num: c.num, largura: c.largura }));
  // no PDF/impressão os dias vão numa coluna própria (o Excel já tem a dele)
  colsExp.splice(colsExp.findIndex((c) => c.titulo === 'Cobertura (dias)') + 1, 0, { titulo: 'Dias de histórico', valor: (p) => p.dias_historico, texto: (p) => String(p.dias_historico), num: true });
  const abasExcel = () => [{ nome: 'Posição de estoque', linhas, colunas: [
    ['Código', (p) => p.codigo], ['Código ERP', (p) => p.codigo_erp], ['Descrição', (p) => p.descricao], ['Categoria', (p) => CATEGORIAS[p.categoria]], ['Grupo', (p) => p.grupo], ['Classificação', (p) => p.classificacao],
    ['Marca', (p) => p.marca], ['Unid. estoque', (p) => p.unidade_estoque],
    ['Saldo (unid. padrão)', (p) => p.saldo], ['Embalagem do fornecedor', (p) => p.unidade_compra], ['Conteúdo da embalagem', (p) => (p.unidade_compra ? Number(p.fator_compra) : '')],
    ['Saldo (embalagens)', (p) => (p.unidade_compra ? p.saldo_compra : '')], ...(vv ? [['Custo médio', (p) => p.custo_medio],
    ['Valor total', (p) => Math.round(p.valor * 100) / 100]] : []), ['Consumo/dia', (p) => p.media_dia], ['Consumo/semana', (p) => p.media_semana], ['Consumo/mês', (p) => p.media_mes],
    ['Desvio padrão/dia', (p) => p.desvio_dia], ['Dias de histórico', (p) => p.dias_historico], ['Cobertura (dias)', (p) => p.cobertura], ['Prazo de entrega (dias)', (p) => p.prazo],
    ['Origem do prazo', (p) => p.fonte_prazo], ['Estoque de segurança', (p) => p.estoque_seguranca], ['Mín. definido', (p) => p.min_definido], ['Mín. calculado', (p) => p.min_calculado],
    ['A receber', (p) => p.a_receber], ['Sugestão (un. compra)', (p) => p.sugestao_compra], ['Situação', (p) => STATUS_ESTOQUE[p.status].rotulo],
  ].map(([titulo, valor]) => ({ titulo, valor: (p) => { const x = valor(p); return typeof x === 'number' ? Math.round(x * 1000) / 1000 : x; } })) }];
  const r3 = (x) => Math.round(x * 1000) / 1000;
  const colsGrupo = [{ titulo: 'Grupo', valor: (g) => g.grupo }, { titulo: 'Classificação', valor: (g) => g.classificacao }, { titulo: 'Produtos / marcas', valor: (g) => g.itens.map((p) => p.marca || p.codigo).join(', '), largura: 34 },
    { titulo: 'Saldo total', valor: (g) => r3(g.saldo), texto: (g) => qu(g.saldo, g.unidade), num: true }, { titulo: 'Unid.', valor: (g) => g.unidade },
    ...(vv ? [{ titulo: 'Valor', valor: (g) => Math.round(g.valor * 100) / 100, texto: (g) => moeda(g.valor), num: true }] : []), { titulo: 'Consumo/dia', valor: (g) => r3(g.media), num: true },
    { titulo: 'Cobertura (dias)', valor: (g) => (g.cobertura === null ? '' : Math.round(g.cobertura * 10) / 10), num: true }, { titulo: 'A receber', valor: (g) => r3(g.receber), num: true },
    { titulo: 'Pior situação', valor: (g) => STATUS_ESTOQUE[g.statusPior].rotulo }];
  const pdfEstoque = (prm) => { const iValor = colsExp.findIndex((c) => c.titulo === 'Valor total');
    return pdfTabela({ titulo: 'Posição de estoque', filtros: `${pl(linhas.length, 'item', 'itens')} · ${dataHora(new Date())}`, colunas: colsExp, linhas, params: prm,
      totais: colsExp.map((c, i) => (i === iValor ? moeda(valorTotal) : i === 0 ? 'TOTAL' : '')) }); };

  return html`
    <${Cabecalho} titulo="Posição de estoque" nota=${`Atualizado em ${dataHora(dados.carregadoEm)}`} ajuda=${`Consumo médio de cada produto desde a entrada dele (até ${params.janela_consumo_dias || 90} dias).`} />
    <${AvisoRecebimentos} />
    <${Filtros} aoLimpar=${F.ativo && F.limpar} ativos=${[status.length, grupo.length, classif.length, cats.length, completo].filter(Boolean).length} fixo=${html`<${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Buscar produto" />`}
      acoes=${html`<span class="nota">${agrupar ? pl(grupos2.length, 'grupo', 'grupos') : pl(linhas.length, 'item', 'itens')}</span>
      ${agrupar ? html`<${Exportar} tabela="estoque.telaestoque" titulo="Estoque por grupo e classificação" filtros=${dataHora(new Date())} arquivo=${`estoque-por-classificacao-${hojeISO()}`}
          colunas=${colsGrupo} linhas=${grupos2} totais=${['TOTAL', '', '', '', '', moeda(valorTotal), '', '', '', '']} />`
        : html`<${Exportar} tabela="estoque.telaestoque-2" titulo="Posição de estoque" filtros=${`${pl(linhas.length, 'item', 'itens')} · ${dataHora(new Date())}`} arquivo=${`posicao-estoque-${hojeISO()}`}
          colunas=${colsExp} linhas=${linhas} abas=${abasExcel} pdf=${pdfEstoque} />`}`}>
      <div class="seg seg-visao" role="group" aria-label="Como ver">
        <button class=${!agrupar ? 'ativo' : ''} aria-pressed=${!agrupar} onClick=${() => setAgrupar(false)}>Por produto</button>
        <button class=${agrupar ? 'ativo' : ''} aria-pressed=${agrupar} onClick=${() => setAgrupar(true)}>Por grupo</button>
      </div>
      <${MultiEscolha} todos="Todas as categorias" rotulo="Categorias" valor=${cats} aoMudar=${setCats}
        opcoes=${Object.entries(CATEGORIAS).map(([k, t]) => ({ valor: k, rotulo: t }))} />
      <${MultiEscolha} todos="Todas as situações" rotulo="Situações" valor=${status} aoMudar=${setStatus}
        opcoes=${Object.entries(STATUS_ESTOQUE).map(([k, x]) => ({ valor: k, rotulo: x.rotulo }))} />
      <${MultiEscolha} todos="Todos os grupos" rotulo="Grupos" valor=${grupo} aoMudar=${(v) => F.mudar({ grupo: v, classif: [] })}
        opcoes=${grupos.map((g) => ({ valor: g, rotulo: g }))} />
      <${MultiEscolha} todos="Todas as classificações" rotulo="Classificações" valor=${classif} aoMudar=${setClassif}
        opcoes=${classifs.map((c) => ({ valor: c, rotulo: `Classificação ${c}` }))} />
      ${!agrupar && html`<label class="check"><input type="checkbox" checked=${completo} onChange=${(e) => setCompleto(e.target.checked)} /> Todas as colunas</label>`}
    </${Filtros}>
    ${agrupar ? html`<${Tabela} id="estoque.telaestoque" linhas=${grupos2} chave="k" ordemInicial=${{ chave: 'grupo', dir: 1 }}
        aoClicar=${(g) => { setGrupo(g.grupo === '(sem grupo)' ? [] : [g.grupo]); setClassif(g.classificacao ? [g.classificacao] : []); setAgrupar(false); }}
        colunas=${[
          { chave: 'grupo', titulo: 'Grupo', valor: (g) => `${g.grupo} ${g.classificacao}`, render: (g) => html`<b>${g.grupo}</b>` },
          { chave: 'classificacao', titulo: 'Classificação', render: (g) => (g.classificacao ? html`<${Etiqueta} cor="azul">${g.classificacao}</${Etiqueta}>` : '–') },
          { chave: 'n', titulo: 'Produtos / marcas', valor: (g) => g.itens.length, render: (g) => html`${pl(g.itens.length, 'produto', 'produtos')}` }, { chave: 'marcas', titulo: 'Marcas', render: (g) => html`${g.itens.map((p) => p.marca || p.codigo).join(', ')}` },
          { chave: 'saldo', titulo: 'Saldo total', num: true, render: (g) => html`<b>${qu(g.saldo, g.unidade)}</b>` },
          vv && { chave: 'valor', titulo: 'Valor', num: true, render: (g) => moeda(g.valor) },
          { chave: 'media', titulo: 'Consumo/dia', num: true, render: (g) => v(g.media) },
          { chave: 'cobertura', titulo: 'Cobertura (dias)', num: true, valor: (g) => g.cobertura ?? 99999, render: (g) => (g.cobertura === null ? '–' : num(g.cobertura, 1)) },
          { chave: 'receber', titulo: 'A receber', num: true, render: (g) => (g.receber ? qu(g.receber, g.unidade, 1) : '–') },
          { chave: 'pior', titulo: 'Pior situação', render: (g) => html`<${Etiqueta} cor=${STATUS_ESTOQUE[g.statusPior].cor}>${STATUS_ESTOQUE[g.statusPior].rotulo}</${Etiqueta}>` },
        ]} />
        <p class="nota">Toque numa linha para ver os produtos (marcas) daquele grupo e classificação.</p>`
    : html`<${Tabela} id="estoque.telaestoque-2" linhas=${linhas} colunas=${colunas} aoClicar=${setAberto} ordemInicial=${{ chave: 'status_ordem', dir: 1 }}
      totais=${{ rotulo: pl(linhas.length, 'item', 'itens'), valor: moeda(valorTotal) }} />`}
    <details class="legenda">
      <summary>Como ler esta tela</summary>
      <ul>
        <li><b>Consumo/dia</b>: média do que saiu por dia (receitas, saídas avulsas e do almoxarifado), contando desde o dia em que o produto entrou no sistema (até ${params.janela_consumo_dias || 90} dias) e também os dias sem saída. <b>Histórico curto</b>: menos de ${params.dias_minimos_calculo || 30} dias, a média ainda pode mudar bastante.</li>
        <li><b>Cobertura</b>: quantos dias o saldo atual dura no ritmo de consumo médio.</li>
        <li><b>Mín. definido</b>: digitado no cadastro pela experiência da equipe. <b>Mín. calculado</b>: aparece depois de ${params.dias_minimos_calculo || 30} dias de histórico do produto (até lá vale o definido) =
          consumo médio × prazo de entrega + estoque de segurança (folga para variação do consumo e do prazo, com ${params.nivel_servico_z || 1.65} desvios‑padrão).</li>
        <li><b>Situação</b>: <b>Zerado</b> sem saldo · <b>Crítico</b> saldo abaixo da segurança (ou de metade do mínimo) · <b>Comprar</b> saldo + o que já está pedido não cobre o mínimo ·
          <b>Aguardando entrega</b> abaixo do mínimo mas com pedido a caminho · <b>OK</b>.</li>
        <li><b>Sugestão de compra</b>: quanto pedir para voltar ao mínimo e ainda cobrir ${params.ciclo_compra_dias || 30} dias de consumo, já descontando o que está a receber. É só uma orientação para o comprador.</li>
      </ul>
    </details>
    ${aberto && html`<${DetalheItem} p=${aberto} aoFechar=${() => setAberto(null)} aoVerMov=${() => ir('movimentos', { produto: aberto.id })} />`}`;
}

function DetalheItem({ p, aoFechar, aoVerMov }) {
  const linha = (rot, val, ajuda) => html`<div><small>${rot}</small><b>${val}</b>${ajuda && html`<small class="dica">${ajuda}</small>`}</div>`;
  return html`<${Modal} titulo=${`${p.codigo} · ${p.descricao}`} aoFechar=${aoFechar} largo
    rodape=${html`<button class="btn btn-sec" onClick=${aoVerMov}>Ver movimentações</button><button class="btn btn-pri" onClick=${aoFechar}>Fechar</button>`}>
    <p><${Etiqueta} cor=${STATUS_ESTOQUE[p.status].cor}>${STATUS_ESTOQUE[p.status].rotulo}</${Etiqueta}>${p.de_terceiros && html` Mercadoria do cliente <b>${p.terceiro_nome}</b>: sem custo e fora das compras.`}</p>
    <div class="info-grade">
      ${linha('Grupo / classificação / marca', [p.grupo, p.classificacao && `classificação ${p.classificacao}`, p.marca].filter(Boolean).join(' · ') || '–')}
      ${linha('Saldo', qtdDupla(p, p.saldo))}
      ${linha('Custo médio', `${moeda(p.custo_medio)} / ${p.unidade_estoque}`)}
      ${linha('Valor em estoque', moeda(p.valor))}
      ${linha('Consumo médio', `${v(p.media_dia)} ${p.unidade_estoque}/dia`, `${v(p.media_semana, 1)}/semana · ${v(p.media_mes, 1)}/mês · ${p.historico_curto ? 'histórico curto · ' : ''}${pl(p.dias_historico, 'dia', 'dias')}${p.historico_curto ? '' : ' de histórico'}`)}
      ${linha('Variação diária (desvio)', `${v(p.desvio_dia)} ${p.unidade_estoque}`)}
      ${linha('Cobertura', p.cobertura === null ? 'sem consumo' : `${num(p.cobertura, 1)} ${p.cobertura >= 1 && p.cobertura < 2 ? 'dia' : 'dias'}`,
        p.cobertura !== null && p.historico_curto && `histórico curto · ${pl(p.dias_historico, 'dia', 'dias')}`)}
      ${linha('Prazo de entrega', `${num(p.prazo, 1)} ${p.prazo >= 1 && p.prazo < 2 ? 'dia' : 'dias'}`, `origem: ${p.fonte_prazo}`)}
      ${linha('Estoque de segurança', p.estoque_seguranca === null ? 'aguardando' : `${v(p.estoque_seguranca, 1)} ${p.unidade_estoque}`, p.estoque_seguranca === null && esperaMinimo(p))}
      ${linha('Mínimo definido', p.min_definido === null ? '–' : `${v(p.min_definido, 1)} ${p.unidade_estoque}`)}
      ${linha('Mínimo calculado', p.min_calculado === null ? 'aguardando' : `${v(p.min_calculado, 1)} ${p.unidade_estoque}`, p.min_calculado === null && esperaMinimo(p))}
      ${linha('A receber (pedidos)', `${v(p.a_receber, 1)} ${p.unidade_estoque}`)}
      ${linha('Sugestão de compra', p.sugestao_compra ? qu(p.sugestao_compra, p.unidade_compra || p.unidade_estoque, 0) : '–')}
      ${linha('Última saída', p.ultima_saida ? dataHora(p.ultima_saida) : '–')}
    </div>
    <p class="nota">Mínimo usado nos alertas: <b>${p.fonte_min || 'nenhum'}</b>. Os números ajudam o comprador a se orientar; a decisão de compra é dele.</p>
  </${Modal}>`;
}
