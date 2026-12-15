// =====================================================================
// ESTRUTURA DO PRODUTO (v2.30): cascata de PIs.
// Uma ficha técnica é um PI (ex.: Massa bisnaguinha 250g, feita na célula Prod_Massas). Entre os ingredientes dela
// pode haver outro PI (ex.: Base bisnaguinha 250g, feita na Pesagem), que tem a sua própria ficha, e assim por diante.
// Aqui ficam as contas: ficha completa (todas as matérias-primas de todos os níveis), a árvore e o custo nível a nível.
// O custo usa o custo médio do estoque de cada matéria-prima (quem não tem custo aparece como "sem preço").
// =====================================================================
import { html, useState, Modal, Abas } from './ui.js';
import { qtd, qu, moeda, num } from './util.js';
import { Icone } from './icones.js';

const MAX_NIVEIS = 12;

// a ficha de um PI (produto intermediário)
export const fichaDoProduto = (dados, produtoId) => { const p = dados.mapa.produto.get(produtoId); return p?.categoria === 'intermediario' && p.ficha_id ? dados.mapa.ficha.get(p.ficha_id) : null; };
const itensDaFicha = (dados, fichaId) => dados.fichaItens.filter((i) => i.ficha_id === fichaId).sort((a, b) => a.id - b.id);
// a ficha está montada em cascata (tem um PI entre os ingredientes)?
export const piDaFicha = (dados, fichaId) => itensDaFicha(dados, fichaId).map((i) => dados.mapa.produto.get(i.produto_id)).find((p) => p?.categoria === 'intermediario') || null;
export const emCascata = (dados, fichaId) => !!piDaFicha(dados, fichaId);
// a BASE de uma massa (o que a balança pesa e manda para a masseira): o PI de dentro; no modelo antigo, a "mistura" da própria ficha
export const baseDaFicha = (dados, fichaId) => piDaFicha(dados, fichaId) || dados.produtos.find((p) => p.categoria === 'intermediario' && p.ficha_id === fichaId) || null;

// o que a BALANÇA pesa para 1 receita: [{ produto_id, base }]
export function itensDaPesagem(dados, fichaId) {
  const mp = dados.mapa.produto;
  const pi = piDaFicha(dados, fichaId);
  if (pi && pi.ficha_id) return itensDaFicha(dados, pi.ficha_id).filter((i) => mp.get(i.produto_id)?.categoria === 'materia_prima').map((i) => ({ produto_id: i.produto_id, base: Number(i.quantidade) }));
  return itensDaFicha(dados, fichaId).filter((i) => { const p = mp.get(i.produto_id); return p?.categoria === 'materia_prima' && (p.usado_na || 'pesagem') === 'pesagem'; })
    .map((i) => ({ produto_id: i.produto_id, base: Number(i.quantidade) }));
}
// o que o PADEIRO coloca na masseira (além da base): [{ produto_id, quantidade }]
export function itensDaMasseira(dados, fichaId) {
  const mp = dados.mapa.produto;
  const cascata = emCascata(dados, fichaId);
  return itensDaFicha(dados, fichaId).filter((i) => { const p = mp.get(i.produto_id); return p?.categoria === 'materia_prima' && (cascata || (p.usado_na === 'maceira' && p.baixa_producao)); })
    .map((i) => ({ produto_id: i.produto_id, quantidade: Number(i.quantidade) }));
}

// ÁRVORE com custo: nó = { ficha, qtd, unidade, itens: [{ tipo: 'mp'|'pi'|'emb', produto, qtd, custo, semPreco, filho }], custo, custoItens, custoFilhos, semPreco }
// fator = quantas receitas desta ficha (ex.: 1 base dentro de 1 massa → fator 1 ÷ rendimento da base)
export function arvore(dados, fichaId, fator = 1, nivel = 0, visitados = new Set()) {
  const ficha = dados.mapa.ficha.get(fichaId);
  if (!ficha || nivel > MAX_NIVEIS || visitados.has(fichaId)) return null;
  const vis = new Set(visitados); vis.add(fichaId);
  const mp = dados.mapa.produto;
  const itens = itensDaFicha(dados, fichaId).map((i) => {
    const p = mp.get(i.produto_id); const q = Number(i.quantidade) * fator;
    if (p?.categoria === 'intermediario' && p.ficha_id) {
      const fi = dados.mapa.ficha.get(p.ficha_id); const rend = Number(fi?.rendimento_qtd) || 1;
      const filho = arvore(dados, p.ficha_id, q / rend, nivel + 1, vis);
      return { tipo: 'pi', produto: p, qtd: q, custo: filho?.custo || 0, semPreco: filho?.semPreco || 0, filho };
    }
    if (p?.categoria === 'embalagem') return { tipo: 'emb', produto: p, qtd: q, custo: 0, semPreco: 0 };   // embalagem: fase do PA (futuro)
    const cm = Number(p?.custo_medio || 0); const conta = p && p.controla_estoque !== false;
    return { tipo: 'mp', produto: p, qtd: q, custo: q * cm, semPreco: conta && !(cm > 0) ? 1 : 0 };
  });
  const custoItens = itens.filter((x) => x.tipo === 'mp').reduce((s, x) => s + x.custo, 0);
  const custoFilhos = itens.filter((x) => x.tipo === 'pi').reduce((s, x) => s + x.custo, 0);
  return { ficha, fator, itens, custoItens, custoFilhos, custo: custoItens + custoFilhos, semPreco: itens.reduce((s, x) => s + x.semPreco, 0) };
}
// FICHA COMPLETA: todas as matérias-primas de todos os níveis, somadas
export function fichaCompleta(no) {
  const m = new Map();
  const andar = (n) => n?.itens.forEach((x) => {
    if (x.tipo === 'pi') return andar(x.filho);
    if (x.tipo !== 'mp' || !x.produto) return;
    const a = m.get(x.produto.id) || { produto: x.produto, qtd: 0, custo: 0, semPreco: x.semPreco, onde: new Set() };
    a.qtd += x.qtd; a.custo += x.custo; a.onde.add(n.ficha.nome); m.set(x.produto.id, a);
  });
  andar(no);
  return [...m.values()].sort((a, b) => b.qtd - a.qtd);
}

// ------------------------- janela: Ficha completa | Estrutura do produto -------------------------
// pa (opcional) = produto comercial no topo da estrutura
export function EstruturaProduto({ dados, fichaId, pa, verCusto, aoFechar, abaInicial = 'completa' }) {
  const [aba, setAba] = useState(abaInicial);
  const raiz = arvore(dados, fichaId);
  if (!raiz) return html`<${Modal} titulo="Estrutura do produto" aoFechar=${aoFechar}><p class="nota">Ficha não encontrada.</p></${Modal}>`;
  const rend = Number(raiz.ficha.rendimento_qtd) || 0;
  const porUn = rend > 0 ? raiz.custo / rend : null;
  const lista = fichaCompleta(raiz);
  const titulo = pa ? `${pa.codigo} · ${pa.nome}` : `${raiz.ficha.codigo} · ${raiz.ficha.nome}`;
  return html`<${Modal} titulo=${titulo} aoFechar=${aoFechar} largo>
    <${Abas} abas=${[{ id: 'completa', icone: 'fichas', titulo: 'Ficha completa' }, { id: 'estrutura', icone: 'arvore', titulo: 'Estrutura do produto' }]} ativa=${aba} aoMudar=${setAba} />
    ${aba === 'completa' ? html`
      <p class="nota">Tudo o que entra em <b>1 ${raiz.ficha.rendimento_unidade === 'base' ? 'base' : 'receita (batelada)'}</b> de ${raiz.ficha.nome}, somando todos os níveis${rend ? ` · rende ${qtd(rend)} ${raiz.ficha.rendimento_unidade || ''}` : ''}.</p>
      <div class="tabela-rolagem"><table class="tabela"><thead><tr><th>Matéria-prima</th><th>Entra em</th><th class="n">Quantidade</th>${verCusto && html`<th class="n">Custo</th>`}</tr></thead>
        <tbody>${lista.map((x) => html`<tr key=${x.produto.id}><td data-rotulo="Matéria-prima"><b>${x.produto.descricao}</b></td><td data-rotulo="Entra em">${[...x.onde].join(' · ')}</td>
          <td class="n" data-rotulo="Quantidade">${qu(x.qtd, x.produto.unidade_estoque)}</td>
          ${verCusto && html`<td class="n" data-rotulo="Custo">${x.semPreco ? html`<span class="etq etq-laranja">sem preço</span>` : moeda(x.custo)}</td>`}</tr>`)}</tbody>
        ${verCusto && html`<tfoot><tr><td colspan="3"><b>Total da batelada</b>${porUn !== null ? html` · <b>${moeda(porUn)}</b> por ${String(raiz.ficha.rendimento_unidade || 'unidade').replace(/s$/, '')}` : ''}</td><td class="n"><b>${moeda(raiz.custo)}</b></td></tr></tfoot>`}
      </table></div>
      ${verCusto && raiz.semPreco > 0 && html`<p class="nota texto-laranja">${raiz.semPreco} ${raiz.semPreco === 1 ? 'item ainda não tem' : 'itens ainda não têm'} custo no estoque: o total está incompleto.</p>`}`
    : html`
      <p class="nota">Toque num PI para abrir o que tem dentro dele.${verCusto ? ' Em cada nível: o custo do que veio de baixo + o que entrou ali = o total até aquele ponto.' : ''}</p>
      <div class="estrutura">
        ${pa && html`<div class="est-no est-pa"><span class="est-tag">PA</span><b>${pa.nome}</b><small>${pa.peso_pacote_g ? `pacote de ${num(pa.peso_pacote_g, 0)} g` : ''}</small></div>`}
        <${NoEstrutura} no=${raiz} dados=${dados} verCusto=${verCusto} aberto=${true} />
      </div>`}
  </${Modal}>`;
}

function NoEstrutura({ no, dados, verCusto, aberto: inicial }) {
  const [aberto, setAberto] = useState(!!inicial);
  const cel = dados.mapa.celula?.get(no.ficha.celula_id);
  const rend = Number(no.ficha.rendimento_qtd) || 0;
  return html`<div class="est-bloco">
    <button type="button" class="est-no est-pi" aria-expanded=${aberto} onClick=${() => setAberto(!aberto)}>
      <span class="est-seta" aria-hidden="true">${aberto ? '▾' : '▸'}</span><span class="est-tag">PI</span>
      <span class="est-nome"><b>${no.ficha.nome}</b><small>${cel ? `feito em ${cel.nome}` : 'célula não definida'}${rend ? ` · rende ${qtd(rend)} ${no.ficha.rendimento_unidade || ''}` : ''}${no.fator !== 1 ? ` · aqui: ${num(no.fator, 3)}×` : ''}</small></span>
      ${verCusto && html`<span class="est-custo"><b>${moeda(no.custo)}</b>${no.semPreco > 0 ? html`<small class="texto-laranja">${no.semPreco} sem preço</small>` : ''}</span>`}
    </button>
    ${aberto && html`<div class="est-filhos">
      ${no.itens.map((x, k) => (x.tipo === 'pi' && x.filho ? html`<${NoEstrutura} key=${k} no=${x.filho} dados=${dados} verCusto=${verCusto} />`
        : html`<div class="est-no est-mp" key=${k}><span class="est-tag ${x.tipo === 'emb' ? 'emb' : 'mp'}">${x.tipo === 'emb' ? 'EMB' : 'MP'}</span>
          <span class="est-nome"><b>${x.produto?.descricao || '?'}</b><small>${x.tipo === 'emb' ? `${num(x.qtd, 3)} por unidade (fase da embalagem)` : qu(x.qtd, x.produto?.unidade_estoque)}</small></span>
          ${verCusto && x.tipo === 'mp' && html`<span class="est-custo">${x.semPreco ? html`<small class="texto-laranja">sem preço</small>` : moeda(x.custo)}</span>`}</div>`))}
      ${verCusto && no.custoFilhos > 0 && html`<div class="est-soma"><${Icone} nome="mais" tam=${14} /> do nível de baixo <b>${moeda(no.custoFilhos)}</b> + entrou aqui <b>${moeda(no.custoItens)}</b> = <b>${moeda(no.custo)}</b>${rend ? html` · <b>${moeda(no.custo / rend)}</b> por ${String(no.ficha.rendimento_unidade || 'unidade').replace(/s$/, '')}` : ''}</div>`}
    </div>`}
  </div>`;
}
