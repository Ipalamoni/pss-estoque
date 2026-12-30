// =====================================================================
// CORRIGIR PREÇO de uma entrada já gravada (v2.55, dono 30/12/2026): administrador e comprador, com motivo.
// O banco (corrigir_preco_entrada) refaz o custo médio e o custo dos lançamentos seguintes; a quantidade nunca muda.
// Usado no Kardex (detalhe do lançamento) e no "Dar ciência" do recebimento.
// =====================================================================
import { html, useState, useEffect, useRef, useApp, Modal, Campo, QtdUnidade, useAcao, n } from '../ui.js';
import { moeda, moedaUnit, data, dataHora, fator, qu, pl, mensagemErro, nomeUsuario } from '../util.js';

export const temPrecoParaCorrigir = (m, p) => ['entrada', 'entrada_manual', 'implantacao'].includes(m.tipo) && Number(m.quantidade) > 0
  && !!p && !p.de_terceiros && !['intermediario', 'produto_acabado'].includes(p.categoria);

export function CorrigirPreco({ mov, aoFechar }) {
  const { dados, recarregar, api } = useApp();
  const p = dados.mapa.produto.get(mov.produto_id);
  const [preco, setPreco] = useState('');
  const [un, setUn] = useState(mov.unidade_informada || p?.unidade_estoque);
  const [motivo, setMotivo] = useState('');
  const [sim, setSim] = useState(null);   // { r } antes e depois · { erro }
  const [ocupado, executar] = useAcao();
  const vez = useRef(0);
  const f = fator(p, un);
  useEffect(() => {   // simula enquanto digita (não grava)
    const v = n(preco); const minha = ++vez.current; setSim(null);
    if (!(v > 0)) return undefined;
    const t = setTimeout(() => api.rpc('corrigir_preco_entrada', { p_id: mov.id, p_preco: v, p_unidade: un, p_motivo: null, p_gravar: false })
      .then((r) => { if (minha === vez.current) setSim({ r }); }).catch((e) => { if (minha === vez.current) setSim({ erro: mensagemErro(e) }); }), 400);
    return () => clearTimeout(t);
  }, [preco, un]);
  const r = sim?.r;
  async function salvar() {
    const ok = await executar(() => api.rpc('corrigir_preco_entrada', { p_id: mov.id, p_preco: n(preco), p_unidade: un, p_motivo: motivo.trim(), p_gravar: true }), 'Preço corrigido. Custo médio refeito.');
    if (ok) { await recarregar(); aoFechar(true); }
  }
  const linha = (rot, a, d) => html`<tr><th scope="row">${rot}</th><td class="n texto-vermelho" data-rotulo="Antes">${a}</td><td class="n texto-verde" data-rotulo="Depois"><b>${d}</b></td></tr>`;
  return html`<${Modal} titulo="Corrigir preço da entrada" aoFechar=${() => aoFechar(false)}
    rodape=${html`<button class="btn btn-sec" onClick=${() => aoFechar(false)}>Cancelar</button>
      <button class="btn btn-pri" disabled=${ocupado || !r || motivo.trim().length < 5} onClick=${salvar}>${ocupado ? 'Corrigindo…' : 'Corrigir preço'}</button>`}>
    <p><b>${p?.codigo} · ${p?.descricao}</b><br /><small>Entrada de <b class="texto-azul">${data(mov.data_hora)}</b> · ${qu(mov.quantidade, p?.unidade_estoque)} · lançamento #${mov.id}</small></p>
    <p>Preço gravado: <b class="texto-vermelho">${moedaUnit(mov.custo_unitario * f)}</b> por ${un}</p>
    <${Campo} rotulo="Qual é o preço certo?" obrigatorio ajuda="Confira na nota fiscal se o preço é por unidade, milheiro, caixa…">
      <${QtdUnidade} produto=${p} valor=${preco} unidade=${un} placeholder="0,00" autoFocus aoMudar=${(v, u) => { setPreco(v); setUn(u); }} /></${Campo}>
    <${Campo} rotulo="Motivo" obrigatorio><input class="entrada" maxlength="500" value=${motivo} onInput=${(e) => setMotivo(e.target.value)} placeholder="ex.: digitado 23,50; na nota é 0,235" /></${Campo}>
    ${sim?.erro && html`<div class="alerta" role="alert">${sim.erro}</div>`}
    ${r && html`<div class="tabela-rolagem"><table class="tabela preco-antes-depois" aria-live="polite">
        <thead><tr><th></th><th class="n">Antes</th><th class="n">Depois</th></tr></thead>
        <tbody>${linha(`Preço por ${un}`, moedaUnit(r.custo_antes * f), moedaUnit(r.custo_depois * f))}
          ${linha(`Custo médio por ${un}`, moedaUnit(r.medio_antes * f), moedaUnit(r.medio_depois * f))}
          ${linha('Valor em estoque', moeda(r.estoque_antes), moeda(r.estoque_depois))}</tbody></table></div>
      <p class="nota">A quantidade não muda. ${Number(r.lancamentos) > 0 ? `${pl(Number(r.lancamentos), 'lançamento seguinte terá', 'lançamentos seguintes terão')} o custo refeito. ` : ''}O preço antigo fica no histórico.</p>
      ${Number(r.producoes) > 0 && html`<div class="alerta">Pesagens e bateladas que já usaram este produto continuam com o custo calculado no dia.</div>`}`}
  </${Modal}>`;
}

// histórico das correções de preço de um lançamento (só admin, diretoria e comprador leem; o banco confere)
export function HistoricoPreco({ mov }) {
  const { dados, api, podeFazer } = useApp();
  const [l, setL] = useState([]);
  useEffect(() => { if (podeFazer('corrigir_preco') || podeFazer('custos')) api.listar('correcoes_preco', { eq: { movimento_id: mov.id } }).then(setL).catch(() => {}); }, [mov.id]);
  if (!l.length) return null;
  return html`<h3>Preço corrigido</h3><ul class="lista-simples">${l.map((c) => html`<li key=${c.id}>${dataHora(c.criado_em)} · ${nomeUsuario(dados.mapa.perfil.get(c.usuario_id))}<br /><b class="texto-vermelho">${moedaUnit(c.custo_antes)}</b> → <b class="texto-verde">${moedaUnit(c.custo_depois)}</b><br /><small>Motivo: ${c.motivo}</small></li>`)}</ul>`;
}

// no "Dar ciência": as entradas daquele recebimento, com o botão de corrigir o preço
export function PrecosDoRecebimento({ rec }) {
  const { dados, api, podeFazer } = useApp();
  const [l, setL] = useState([]);
  const [abrir, setAbrir] = useState(null);
  const carregar = () => api.listar('movimentos', { eq: { recebimento_id: rec.id } }).then(setL).catch(() => {});
  useEffect(() => { if (podeFazer('corrigir_preco')) carregar(); }, [rec.id]);
  const its = l.filter((m) => temPrecoParaCorrigir(m, dados.mapa.produto.get(m.produto_id)));
  if (!its.length) return null;
  return html`<h3>Preços gravados nesta entrada</h3><div class="precos-rec">${its.map((m) => { const p = dados.mapa.produto.get(m.produto_id); return html`<div class="pr-item" key=${m.id}>
      <span><b>${p.codigo} · ${p.descricao}</b><br /><small>${qu(m.quantidade, p.unidade_estoque)} a <b>${moedaUnit(m.custo_unitario)}</b> por ${p.unidade_estoque}</small></span>
      <button type="button" class="btn btn-sec" onClick=${() => setAbrir(m)}>Corrigir preço</button></div>`; })}</div>
    ${abrir && html`<${CorrigirPreco} mov=${abrir} aoFechar=${(ok) => { setAbrir(null); if (ok) carregar(); }} />`}`;
}
