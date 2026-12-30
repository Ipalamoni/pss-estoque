// =====================================================================
// ui.js — componentes visuais reutilizados em todas as telas
// =====================================================================
import { html, render, useState, useEffect, useRef, useMemo, createContext, useContext } from './vendor/preact-htm.js';
import { lerNumero, unidadesDoProduto, contem, ordenar, qtd } from './util.js';
import { usePreferencia, salvarPreferencia, lerMemoria, guardarMemoria } from './preferencias.js';
import { Icone } from './icones.js';

export { html, render, useState, useEffect, useRef, useMemo, createContext, useContext };

export const Ctx = createContext(null);
export const useApp = () => useContext(Ctx);

// ------------------------------ Avisos (toasts) ----------------------
let ouvintesAviso = [];
export function avisar(texto, tipo = 'ok') {
  const a = { id: Math.random(), texto, tipo };
  ouvintesAviso.forEach((f) => f(a));
}
export function Avisos() {
  const [lista, setLista] = useState([]);
  useEffect(() => {
    const f = (a) => {
      // a mesma mensagem não se empilha (clicar 2 vezes mostra 1 aviso só)
      setLista((l) => [...l.filter((x) => x.texto !== a.texto), a]);
      // erro fica mais tempo (dá para ler com calma), mas também some sozinho; o X fecha na hora
      setTimeout(() => setLista((l) => l.filter((x) => x.id !== a.id)), a.tipo === 'erro' ? 12000 : a.tipo === 'aviso' ? 6000 : 3500);
    };
    // trocou de tela: erros da tela anterior não ficam presos no canto
    const limpar = () => setLista((l) => l.filter((x) => x.tipo !== 'erro'));
    ouvintesAviso.push(f);
    window.addEventListener('hashchange', limpar);
    return () => { ouvintesAviso = ouvintesAviso.filter((x) => x !== f); window.removeEventListener('hashchange', limpar); };
  }, []);
  const fechar = (id) => setLista((l) => l.filter((x) => x.id !== id));
  const item = (a) => html`<div key=${a.id} class=${'aviso aviso-' + a.tipo}>
    <span class="aviso-txt">${a.texto}</span>
    <button type="button" class="aviso-fechar" aria-label="Fechar aviso" title="Fechar" onClick=${() => fechar(a.id)}>✕</button></div>`;
  return html`<div class="avisos">
    <div role="alert" aria-live="assertive">${lista.filter((a) => a.tipo === 'erro').map(item)}</div>
    <div role="status" aria-live="polite">${lista.filter((a) => a.tipo !== 'erro').map(item)}</div>
  </div>`;
}

// ------------------------------ Confirmação --------------------------
let abrirConfirmacao = null;
export function confirmar(opcoes) {
  return new Promise((resolve) => abrirConfirmacao && abrirConfirmacao({ ...opcoes, resolve }));
}
export function HostConfirmacao() {
  const [c, setC] = useState(null);
  useEffect(() => { abrirConfirmacao = setC; return () => { abrirConfirmacao = null; }; }, []);
  const [txt, setTxt] = useState('');
  useEffect(() => { setTxt(''); }, [c]);
  if (!c) return null;
  const fechar = (v) => { c.resolve(v); setC(null); };
  // v2.42: c.texto = { rotulo, minimo, dica } pede um texto (ex.: motivo) e devolve o texto no lugar de true
  const okTexto = () => { const t = txt.trim(); if (t.length < (c.texto.minimo || 1)) return avisar(c.texto.erro || 'Escreva o motivo.', 'erro'); fechar(t); };
  return html`<${Modal} semProtecao titulo=${c.titulo || 'Confirmar'} aoFechar=${() => fechar(false)}
    rodape=${html`<button class=${'btn ' + (c.destacarCancelar ? 'btn-pri' : 'btn-sec') + (c.grande ? ' btn-grande' : '')} onClick=${() => fechar(false)}>${c.cancelar || 'Voltar'}</button>
      <button class=${'btn ' + (c.perigo ? 'btn-perigo' : c.destacarCancelar ? 'btn-sec' : 'btn-pri') + (c.grande ? ' btn-grande' : '')} onClick=${() => (c.texto ? okTexto() : fechar(true))}>${c.ok || 'Confirmar'}</button>`}>
    ${typeof c.mensagem === 'string' ? html`<p>${c.mensagem}</p>` : c.mensagem}
    ${c.texto && html`<${Campo} rotulo=${c.texto.rotulo || 'Motivo'} obrigatorio><textarea class="entrada" rows="3" maxlength="500" value=${txt}
      onInput=${(e) => setTxt(e.target.value)} placeholder=${c.texto.dica || ''} /></${Campo}>`}
  </${Modal}>`;
}

// ------------------------------ Edição em andamento ------------------
// PROTEÇÃO DOS DADOS DIGITADOS: formulários com algo digitado e ainda não salvo se registram aqui.
// Enquanto houver algum, o sistema pergunta antes de: trocar de tela, fechar/recarregar a página,
// fechar a janela (modal) pelo ✕/Esc/fundo e aplicar uma versão nova.
const edicoes = new Map();
let seqEdicao = 0;
export const haEdicao = () => edicoes.size > 0;
export function useEdicao(sujo, rotulo = 'formulário') {
  const id = useRef(null);
  if (id.current === null) id.current = ++seqEdicao;
  useEffect(() => { if (sujo) edicoes.set(id.current, rotulo); else edicoes.delete(id.current); }, [sujo, rotulo]);
  useEffect(() => () => edicoes.delete(id.current), []);
}
// pergunta antes de descartar o que foi digitado (ok = pode descartar)
export function confirmarDescarte(texto) {
  if (!haEdicao()) return Promise.resolve(true);
  return confirmar({ titulo: 'Sair sem salvar?', mensagem: texto || 'Há informações digitadas que ainda não foram salvas. Se sair agora, elas serão perdidas.',
    ok: 'Sair sem salvar', cancelar: 'Continuar editando', perigo: true });
}
// executa fn só depois de confirmar o descarte (quando há algo digitado)
export const protegido = (fn) => (...a) => confirmarDescarte().then((ok) => { if (ok) { edicoes.clear(); fn(...a); } });
if (typeof window !== 'undefined') {
  window.addEventListener('beforeunload', (e) => { if (haEdicao()) { e.preventDefault(); e.returnValue = ''; } });
}

// RASCUNHO AUTOMÁTICO: guarda neste aparelho o que está sendo digitado num formulário longo
// (inventário, contagem, pedido novo). Se a página fechar, a bateria acabar ou a pessoa trocar de tela,
// ao voltar o formulário continua de onde parou. Some ao salvar (limpar) ou depois de 7 dias.
const RASCUNHO_DIAS = 7;
export function useRascunho(chave, inicial, { aoRecuperar } = {}) {
  const app = useApp();
  const k = chave ? `pss-rascunho:${app?.real?.user_id || app?.usuario?.user_id || ''}:${chave}` : null;
  const inicialDe = () => (typeof inicial === 'function' ? inicial() : inicial);
  const ler = (kk) => {
    if (!kk) return undefined;
    try { const o = JSON.parse(localStorage.getItem(kk) || 'null'); if (o && Date.now() - o.t < RASCUNHO_DIAS * 864e5) return o; } catch { /* sem armazenamento */ }
    return undefined;
  };
  const [estado, setEstado] = useState(() => { const o = ler(k); return { k, v: o ? o.v : inicialDe(), rec: o ? o.t : null }; });
  const base = useRef(null);
  if (base.current === null) base.current = JSON.stringify(inicialDe());
  // chave mudou (ex.: outro local no inventário): carrega o rascunho daquela chave
  if (estado.k !== k) { const o = ler(k); estado.k = k; estado.v = o ? o.v : inicialDe(); estado.rec = o ? o.t : null; }
  useEffect(() => { if (estado.rec && aoRecuperar) aoRecuperar(estado.rec); }, [k]);
  useEffect(() => {
    if (!k) return undefined;
    const t = setTimeout(() => {
      try {
        const txt = JSON.stringify(estado.v);
        if (txt === base.current || txt === '{}' || txt === '[]' || txt === '""') localStorage.removeItem(k);
        else localStorage.setItem(k, JSON.stringify({ t: Date.now(), v: estado.v }));
      } catch { /* aparelho sem espaço ou modo privado: segue sem rascunho */ }
    }, 300);
    return () => clearTimeout(t);
  }, [k, estado.v]);
  const set = (x) => setEstado((e) => ({ ...e, v: typeof x === 'function' ? x(e.v) : x }));
  const limpar = () => { try { if (k) localStorage.removeItem(k); } catch { /* ignora */ } };
  return [estado.v, set, limpar, estado.rec];
}

// campo de formulário (busca e filtro de pesquisa não contam como "dado digitado")
const ehCampo = (el) => !!el && /^(INPUT|SELECT|TEXTAREA)$/.test(el.tagName) && el.type !== 'search' && !el.classList?.contains('busca');
// Formulário que fica na própria página (não numa janela): avisa antes de sair com algo digitado.
// Volta a "limpo" quando qualquer gravação dá certo (evento pss-salvo do useAcao).
export function AreaProtegida({ rotulo = 'formulário', classe = '', children }) {
  const [sujo, setSujo] = useState(false);
  useEdicao(sujo, rotulo);
  useEffect(() => { const f = () => setSujo(false); window.addEventListener('pss-salvo', f); return () => window.removeEventListener('pss-salvo', f); }, []);
  const marcar = (e) => { if (!sujo && ehCampo(e.target)) setSujo(true); };
  return html`<section class=${classe} onInput=${marcar} onChange=${marcar}>${children}</section>`;
}

// ------------------------------ Modal --------------------------------
let seqModal = 0;
const pilhaModais = [];   // só a janela de cima responde ao Esc e prende o Tab
const FOCAVEIS = 'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';
export function Modal({ titulo, icone, aoFechar, children, rodape, largo, cheio, semProtecao, classe }) {
  const caixa = useRef(null);
  const [idTitulo] = useState(() => `modal-titulo-${++seqModal}`);
  const [sujo, setSujo] = useState(false);
  useEdicao(sujo && !semProtecao, titulo);
  // ✕, Esc, seta e clique no fundo: se algo foi digitado, pergunta antes de fechar
  const pedirFechar = () => { if (!aoFechar) return; if (sujo && !semProtecao) confirmarDescarte().then((ok) => ok && aoFechar()); else aoFechar(); };
  const fecharRef = useRef(pedirFechar); fecharRef.current = pedirFechar;
  const marcar = (e) => { if (!sujo && ehCampo(e.target)) setSujo(true); };
  useEffect(() => { const f = () => setSujo(false); window.addEventListener('pss-salvo', f); return () => window.removeEventListener('pss-salvo', f); }, []);
  useEffect(() => {
    pilhaModais.push(idTitulo);
    const noTopo = () => pilhaModais[pilhaModais.length - 1] === idTitulo;
    const antes = document.activeElement;   // devolve o foco para onde estava ao fechar
    const el = caixa.current;
    if (el && !el.contains(document.activeElement)) {
      const primeiro = el.querySelector('.modal-corpo ' + FOCAVEIS) || el;
      try { primeiro.focus({ preventScroll: true }); } catch { /* ignora */ }
    }
    const f = (e) => {
      if (!noTopo()) return;
      if (e.key === 'Escape') { fecharRef.current?.(); return; }
      if (e.key !== 'Tab' || !caixa.current) return;   // Tab não sai da janela
      const itens = [...caixa.current.querySelectorAll(FOCAVEIS)].filter((x) => x.offsetParent !== null);
      if (!itens.length) return;
      const pri = itens[0], ult = itens[itens.length - 1];
      if (e.shiftKey && document.activeElement === pri) { e.preventDefault(); ult.focus(); }
      else if (!e.shiftKey && document.activeElement === ult) { e.preventDefault(); pri.focus(); }
    };
    document.addEventListener('keydown', f);
    document.body.classList.add('sem-rolagem');
    return () => {
      const i = pilhaModais.lastIndexOf(idTitulo); if (i >= 0) pilhaModais.splice(i, 1);
      document.removeEventListener('keydown', f); if (!pilhaModais.length) document.body.classList.remove('sem-rolagem');
      if (antes && antes.focus && document.contains(antes)) { try { antes.focus({ preventScroll: true }); } catch { /* ignora */ } }
    };
  }, []);
  return html`<div class="modal-fundo" onClick=${(e) => e.target === e.currentTarget && pedirFechar()}>
    <div class=${'modal' + (largo ? ' modal-largo' : '') + (cheio ? ' modal-cheio' : '') + (classe ? ' ' + classe : '')} role="dialog" aria-modal="true" aria-labelledby=${idTitulo} tabindex="-1" ref=${caixa}
      onInput=${marcar} onChange=${marcar}>
      <div class="modal-topo">
        ${aoFechar && html`<button class="btn-voltar" title="Voltar" aria-label="Voltar" onClick=${pedirFechar}><${Seta} /></button>`}
        <h2 id=${idTitulo}>${icone && html`<span class="modal-ico" aria-hidden="true">${icone}</span>`}${titulo}</h2>
        ${aoFechar && html`<button class="btn-icone btn-fechar" title="Fechar" aria-label="Fechar" onClick=${pedirFechar}>✕</button>`}
      </div>
      <div class="modal-corpo">${children}</div>
      ${rodape && html`<div class="modal-rodape">${rodape}</div>`}
    </div>
  </div>`;
}

// ------------------------------ Campos -------------------------------
export function Campo({ rotulo, ajuda, children, classe = '', obrigatorio }) {
  return html`<label class=${'campo ' + classe}>
    <span class="campo-rotulo">${rotulo}${obrigatorio && html`<b class="obrig"> *</b>`}</span>
    ${children}
    ${ajuda && html`<small class="campo-ajuda">${ajuda}</small>`}
  </label>`;
}

// Campo numérico que aceita vírgula (2,5) — guarda o texto digitado
export function Numero({ valor, aoMudar, placeholder, desabilitado, classe = '', autoFocus }) {
  return html`<input class=${'entrada num ' + classe} type="text" inputmode="decimal" autocomplete="off"
    value=${valor ?? ''} placeholder=${placeholder} disabled=${desabilitado} autoFocus=${autoFocus}
    onInput=${(e) => aoMudar(e.target.value)} />`;
}

// Quantidade + unidade do produto (estoque / compra / g)
export function QtdUnidade({ produto, valor, unidade, aoMudar, desabilitado, placeholder = '0', autoFocus }) {
  const uns = unidadesDoProduto(produto);
  const un = unidade || uns[0]?.un;
  return html`<div class="qtd-un">
    <${Numero} valor=${valor} placeholder=${placeholder} desabilitado=${desabilitado} autoFocus=${autoFocus}
      aoMudar=${(v) => aoMudar(v, un)} />
    <select class="entrada" aria-label="Unidade" value=${un} disabled=${desabilitado || uns.length < 2}
      onChange=${(e) => aoMudar(valor, e.target.value)}>
      ${uns.map((u) => html`<option value=${u.un}>${u.un}</option>`)}
    </select>
  </div>`;
}

// Caixa de escolha com busca (produtos, fornecedores, fichas...)
export function Escolher({ itens, valor, aoMudar, rotuloDe, detalheDe, placeholder = 'Digite para buscar…', desabilitado, autoFocus }) {
  const [aberto, setAberto] = useState(false);
  const [busca, setBusca] = useState('');
  const ref = useRef();
  const atual = itens.find((i) => i.id === valor);
  useEffect(() => {
    const f = (e) => { if (ref.current && !ref.current.contains(e.target)) setAberto(false); };
    document.addEventListener('mousedown', f);
    document.addEventListener('touchstart', f);
    return () => { document.removeEventListener('mousedown', f); document.removeEventListener('touchstart', f); };
  }, []);
  const filtrados = useMemo(() => itens.filter((i) => contem(rotuloDe(i) + ' ' + (detalheDe ? detalheDe(i) : ''), busca)).slice(0, 60), [itens, busca]);
  return html`<div class="escolher" ref=${ref}>
    <input class="entrada" type="text" disabled=${desabilitado} autoFocus=${autoFocus}
      value=${aberto ? busca : (atual ? rotuloDe(atual) : '')}
      placeholder=${atual ? rotuloDe(atual) : placeholder}
      onFocus=${() => { setBusca(''); setAberto(true); }}
      onInput=${(e) => { setBusca(e.target.value); setAberto(true); }} />
    ${aberto && html`<div class="escolher-lista">
      ${filtrados.length === 0 && html`<div class="escolher-vazio">Nada encontrado</div>`}
      ${filtrados.map((i) => html`<button type="button" key=${i.id} class=${'escolher-item' + (i.id === valor ? ' ativo' : '')}
        onClick=${() => { aoMudar(i.id, i); setAberto(false); }}>
        <span>${rotuloDe(i)}</span>${detalheDe && html`<small>${detalheDe(i)}</small>`}
      </button>`)}
    </div>`}
  </div>`;
}

export function Busca({ valor, aoMudar, placeholder = 'Buscar…' }) {
  return html`<input class="entrada busca" type="search" value=${valor} placeholder=${placeholder}
    onInput=${(e) => aoMudar(e.target.value)} />`;
}

// célula sem informação ("–", vazio): no celular não ocupa uma linha do cartão
export function celulaVazia(v) {
  if (v === null || v === undefined || v === false || v === '' || v === '–' || v === '-') return true;
  if (typeof v === 'object' && v && v.props && !Array.isArray(v)) { const c = v.props.children; return c === '–' || (Array.isArray(c) && c.length === 1 && c[0] === '–'); }
  return false;
}

// Abas em formato de pasta (v2.44, decisão 004): cada aba = { id, titulo, icone, conta, cor }. A contagem vai num selo:
// zero = cinza; maior que zero = `cor` (amarelo = há algo a fazer; padrão cinza = só informação). Nunca cortam:
// no computador/tablet descem para a 2ª linha; no celular, grade de 2 por linha até 6 abas; com mais de 6, rolam com a
// seta ›. Setas do teclado trocam de aba.
export function Abas({ abas, ativa, aoMudar }) {
  const ref = useRef(null); const [fim, setFim] = useState(true);
  const lista = abas.filter(Boolean);
  const medir = () => { const el = ref.current; if (el) setFim(el.scrollLeft + el.clientWidth >= el.scrollWidth - 4); };
  useEffect(() => { const el = ref.current; if (!el) return; const at = el.querySelector('.aba.ativa'); if (at && at.scrollIntoView) at.scrollIntoView({ block: 'nearest', inline: 'nearest' }); medir(); }, [ativa, lista.length]);
  const teclas = (e) => {
    const k = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (!k && e.key !== 'Home' && e.key !== 'End') return;
    e.preventDefault(); const i = lista.findIndex((a) => a.id === ativa);
    const n = e.key === 'Home' ? 0 : e.key === 'End' ? lista.length - 1 : (i + k + lista.length) % lista.length;
    aoMudar(lista[n].id); const b = ref.current?.querySelectorAll('.aba')[n]; if (b) b.focus();
  };
  return html`<div class=${'abas-caixa' + (lista.length > 6 ? ' abas-muitas' : ' abas-poucas') + (fim ? '' : ' tem-mais')}><div class="abas" role="tablist" ref=${ref} onScroll=${medir} onKeyDown=${teclas}>
    ${lista.map((a) => html`<button type="button" role="tab" key=${a.id} aria-selected=${a.id === ativa} tabindex=${a.id === ativa ? 0 : -1}
      class=${'aba' + (a.id === ativa ? ' ativa' : '')} onClick=${() => aoMudar(a.id)}>
      ${a.icone && html`<span class="aba-icone"><${Icone} nome=${a.icone} tam=${20} /></span>`}<span class="aba-nome">${a.titulo}</span>${a.conta != null && html`<span class=${'selo selo-' + (Number(a.conta) > 0 ? a.cor || 'cinza' : 'cinza')}>${a.conta}</span>`}</button>`)}
  </div></div>`;
}

// Filtros: no computador ficam abertos; no celular ficam num botão "Filtros (n)" que abre e fecha.
// "fixo" (ex.: a busca) fica sempre visível.
export function useCelular(px = 640) {
  const q = typeof matchMedia === 'function' ? matchMedia(`(max-width: ${px}px)`) : null;
  const [cel, setCel] = useState(q ? q.matches : false);
  useEffect(() => { if (!q) return; const f = () => setCel(q.matches); q.addEventListener ? q.addEventListener('change', f) : q.addListener(f);
    return () => (q.removeEventListener ? q.removeEventListener('change', f) : q.removeListener(f)); }, []);
  return cel;
}
// =====================================================================
// v2.49.1 (decisão do chat 25/12): FILTROS LEMBRADOS + "LIMPAR FILTROS"
// useFiltroSalvo(chave, { padrao, limpo, memoria, rota, validos, naoFiltro, lembrar })
//  - padrao: filtro inicial de quem NUNCA mexeu · limpo: como fica ao "Limpar filtros" (padrão: tudo "Todos")
//  - memoria: campos que valem só enquanto o sistema está aberto (busca, produto, fornecedor, datas digitadas)
//  - os demais vão para a preferência do usuário (preferencias_usuario › chave), ~1 s depois da última mudança
//  - rota: filtro vindo de cartão/aviso/atalho (estadoRota): vale só naquela visita e não troca o salvo
//  - validos: { campo: lista de valores que existem/o usuário pode ver } (o resto é ignorado sem erro)
//  - naoFiltro: campos guardados que NÃO são filtro (aba/visão): "Limpar" não mexe neles
//  - lembrar: false = tela que não lembra (Inventário, Contagem...): só estado da tela + Limpar
// Devolve { f, campo(k) => [valor, mudar], mudar(obj), limpar, ativo }.
// =====================================================================
const _mesmoTipo = (a, b) => (Array.isArray(a) ? Array.isArray(b) : b === null || a === null || typeof a === typeof b);
export function useFiltroSalvo(chave, { padrao = {}, limpo, memoria = [], rota = null, validos = {}, naoFiltro = [], lembrar = true } = {}) {
  const app = useApp() || {};
  const uid = app.real?.user_id || app.usuario?.user_id || '';
  const base = limpo || padrao;
  const salvoBruto = usePreferencia(chave, undefined);
  const salvo = lembrar ? salvoBruto : undefined;
  const visitaRota = useRef(!!rota);
  const tocado = useRef(false);
  const memCampos = lembrar ? memoria : [];
  function montar() {
    if (visitaRota.current) return { ...padrao, ...rota };
    const ini = { ...padrao };
    if (salvo && typeof salvo === 'object') {
      Object.assign(ini, Object.fromEntries(Object.keys(base).filter((k) => !memCampos.includes(k)).map((k) => [k, base[k]])));
      for (const [k, v] of Object.entries(salvo)) if (k in base && !memCampos.includes(k) && _mesmoTipo(base[k], v)) ini[k] = v;
    }
    const m = lembrar ? lerMemoria(chave) : null;
    if (m) for (const k of memCampos) if (k in m && _mesmoTipo(base[k], m[k])) ini[k] = m[k];
    return ini;
  }
  const [f, setF] = useState(montar);
  // atalho com filtro próprio (estadoRota) vale só nesta visita; nova navegação para a mesma tela (menu, outro atalho)
  // começa outra visita: sem atalho volta o filtro salvo
  const navAntes = useRef(app.navSeq);
  useEffect(() => {
    if (navAntes.current === app.navSeq) return;
    navAntes.current = app.navSeq; visitaRota.current = !!rota; tocado.current = false; setF(montar());
  }, [app.navSeq]);
  // preferências chegam do banco depois da tela abrir: aplica, mas nunca por cima do que a pessoa já mexeu
  useEffect(() => { if (lembrar && !tocado.current && !visitaRota.current) setF(montar()); }, [JSON.stringify(salvo), uid]);
  // grava ~1 s depois da última mudança, só se mudou; nunca em "ver como outro perfil" nem na visita por atalho
  const pendente = useRef(null);
  const gravar = () => { if (!pendente.current) return; const v = pendente.current; pendente.current = null; if (JSON.stringify(v) !== JSON.stringify(salvoBruto)) salvarPreferencia(chave, v); };
  useEffect(() => {
    if (!lembrar || !tocado.current || visitaRota.current || app.vendoComo) return undefined;
    guardarMemoria(chave, Object.fromEntries(memCampos.map((k) => [k, f[k]])));
    const v = Object.fromEntries(Object.keys(base).filter((k) => !memCampos.includes(k)).map((k) => [k, f[k]]));
    if (JSON.stringify(v) === JSON.stringify(salvoBruto)) { pendente.current = null; return undefined; }
    pendente.current = v;
    const t = setTimeout(gravar, 1000);
    return () => clearTimeout(t);
  }, [JSON.stringify(f)]);
  useEffect(() => () => gravar(), []);   // saiu da tela antes de 1 s: grava na hora
  // valor salvo que não existe mais (ou que a pessoa não pode ver) é ignorado
  const vis = { ...f };
  for (const [k, lista] of Object.entries(validos)) {
    if (!lista) continue;
    const ok = new Set(lista.map(String));
    if (Array.isArray(vis[k])) vis[k] = vis[k].filter((x) => ok.has(String(x)));
    else if (vis[k] !== null && vis[k] !== '' && vis[k] !== undefined && vis[k] !== base[k] && !ok.has(String(vis[k]))) vis[k] = base[k];
  }
  const mudar = (obj) => { tocado.current = true; setF((x) => ({ ...x, ...(typeof obj === 'function' ? obj(x) : obj) })); };
  const campos = Object.keys(base).filter((k) => !naoFiltro.includes(k));
  const ativo = campos.some((k) => JSON.stringify(vis[k] ?? null) !== JSON.stringify(base[k] ?? null));
  const limpar = () => mudar(Object.fromEntries(campos.map((k) => [k, base[k]])));
  const campo = (k) => [vis[k], (v) => mudar((x) => ({ [k]: typeof v === 'function' ? v(x[k]) : v }))];
  return { f: vis, campo, mudar, limpar, ativo };
}

// Botão "Limpar filtros" (o mesmo em todas as telas; aparece só quando há algo filtrado)
export function BotaoLimpar({ aoLimpar, peq }) {
  if (!aoLimpar) return null;
  return html`<button type="button" class=${'btn btn-sec btn-limpar-filtros' + (peq ? ' btn-peq' : '')} onClick=${aoLimpar} title="Tirar todos os filtros">
    <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M18 6 6 18M6 6l12 12" /></svg> <span class="tx tx-3">Limpar<span class="tx tx-1"> filtros</span></span></button>`;
}

// Telas que NÃO lembram o filtro: [[valor atual, padrão da tela, mudar], ...] -> função "Limpar filtros" (ou null se nada filtrado)
export function limparSe(pares) {
  const iguais = (a, b) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null);
  if (pares.every(([v, pad]) => iguais(v, pad))) return null;
  return () => pares.forEach(([v, pad, mudar]) => { if (!iguais(v, pad)) mudar(pad); });
}

// "Limpar produto" / "Limpar fornecedor": mesmo visual do Limpar filtros (padronizado na v2.49.1)
export function BotaoLimparItem({ texto, aoLimpar }) {
  return html`<button type="button" class="btn btn-sec btn-peq btn-limpar-filtros" onClick=${aoLimpar}>
    <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M18 6 6 18M6 6l12 12" /></svg> ${texto}</button>`;
}

export function Filtros({ ativos = 0, fixo, resumo, children, rotulo = 'Filtros', acoes, aoLimpar }) {
  // acoes: contagem + Exportar + Colunas na MESMA faixa dos filtros (relatórios: o máximo de espaço para a tabela)
  const cel = useCelular();
  const [aberto, setAberto] = useState(false);
  const ladoDireito = acoes && html`<div class="filtros-acoes">${acoes}</div>`;
  const limparBtn = aoLimpar ? html`<${BotaoLimpar} aoLimpar=${aoLimpar} />` : null;
  if (!cel) return html`<div class=${'filtros' + (acoes ? ' filtros-com-acoes' : '')}>${fixo}${children}${limparBtn}${ladoDireito}</div>`;
  return html`<div class=${'filtros filtros-cel' + (fixo ? ' com-fixo' : '')}>
    ${fixo}
    <button type="button" class=${'btn btn-sec btn-filtros' + (ativos ? ' com-filtro' : '')} aria-expanded=${aberto} onClick=${() => setAberto(!aberto)}>
      <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M4 6h16M7 12h10M10 18h4" /></svg>
      <span class="bf-txt">${resumo || rotulo}</span>${ativos ? html`<span class="bf-n">${ativos}</span>` : ''} <span class="seta-filtros">${aberto ? '▲' : '▼'}</span></button>
    ${limparBtn}
    ${aberto && html`<div class="filtros-gaveta">${children}
      <button type="button" class="btn btn-pri btn-peq bf-ok" onClick=${() => setAberto(false)}>Ver resultado</button></div>`}
    ${ladoDireito}
  </div>`;
}

// Seleção de VÁRIOS itens (ex.: locais, tipos): parece um campo de escolha; abre uma lista com caixinhas.
// valor = lista de códigos (texto). Lista vazia = "todos". Ex.: Almoxarifado + Pesagem; Matéria-prima + Embalagem.
// opcoes: [{ valor, rotulo }]
export function MultiEscolha({ todos, opcoes, valor = [], aoMudar, rotulo }) {
  const [aberto, setAberto] = useState(false);
  const ref = useRef(null);
  const botao = useRef(null);
  useEffect(() => {
    if (!aberto) return;
    const fora = (e) => { if (ref.current && !ref.current.contains(e.target)) setAberto(false); };
    const tecla = (e) => { if (e.key === 'Escape') { setAberto(false); botao.current && botao.current.focus(); } };
    document.addEventListener('mousedown', fora); document.addEventListener('touchstart', fora); document.addEventListener('keydown', tecla);
    return () => { document.removeEventListener('mousedown', fora); document.removeEventListener('touchstart', fora); document.removeEventListener('keydown', tecla); };
  }, [aberto]);
  const sel = valor.filter((v) => opcoes.some((o) => String(o.valor) === String(v)));
  const nomeDe = (v) => opcoes.find((o) => String(o.valor) === String(v))?.rotulo || v;
  const texto = !sel.length ? todos : sel.length === 1 ? nomeDe(sel[0]) : `${nomeDe(sel[0])} +${sel.length - 1}`;
  const alternar = (v) => { const s = new Set(sel.map(String)); if (s.has(String(v))) s.delete(String(v)); else s.add(String(v));
    const nova = opcoes.map((o) => String(o.valor)).filter((x) => s.has(x)); aoMudar(nova.length === opcoes.length ? [] : nova); };
  return html`<div class="multi" ref=${ref}>
    <button type="button" ref=${botao} class=${'entrada multi-botao' + (sel.length ? ' multi-com' : '')} aria-haspopup="true" aria-expanded=${aberto}
      aria-label=${`${rotulo || todos}: ${sel.length ? sel.map(nomeDe).join(', ') : todos}`} title=${sel.length > 1 ? sel.map(nomeDe).join(', ') : null}
      onClick=${() => setAberto(!aberto)}><span class="multi-texto">${texto}</span><span class="multi-seta" aria-hidden="true">▾</span></button>
    ${aberto && html`<div class="multi-lista" role="group" aria-label=${rotulo || todos}>
      <label class="check multi-item multi-todos"><input type="checkbox" checked=${!sel.length} onChange=${() => aoMudar([])} /> ${todos}</label>
      ${opcoes.map((o) => html`<label class="check multi-item" key=${o.valor}>
        <input type="checkbox" checked=${sel.map(String).includes(String(o.valor))} onChange=${() => alternar(o.valor)} /> ${o.rotulo}</label>`)}
      <button type="button" class="btn btn-pri btn-peq multi-ok" onClick=${() => { setAberto(false); botao.current && botao.current.focus(); }}>Aplicar</button>
    </div>`}
  </div>`;
}
// filtro de vários: lista vazia = todos
export const casaVarios = (lista, v) => !lista || !lista.length || lista.map(String).includes(String(v));

export const Etiqueta = ({ cor = 'cinza', children, titulo }) => html`<span class=${'etq etq-' + cor} title=${titulo}>${children}</span>`;
export const Vazio = ({ texto = 'Nada por aqui ainda.' }) => html`<div class="vazio">${texto}</div>`;
export const Carregando = ({ texto = 'Carregando…' }) => html`<div class="carregando"><span class="giro"></span>${texto}</div>`;

// variacao: { texto: '▲ 12% vs. mês anterior', tom: 'bom' | 'ruim' | 'neutro' } (seta + texto, nunca só a cor)
export function Cartao({ titulo, valor, sub, cor = '', aoClicar, variacao }) {
  const miolo = html`
    <span class="cartao-titulo">${titulo}${aoClicar && html`<span class="cartao-seta" aria-hidden="true">›</span>`}</span>
    <strong class="cartao-valor">${valor}</strong>
    ${sub && html`<span class="cartao-sub">${sub}</span>`}
    ${variacao && html`<span class=${'cartao-var var-' + (variacao.tom || 'neutro')}>${variacao.texto}</span>`}`;
  // só é botão quando leva a algum lugar (senão o leitor de tela anunciaria "botão indisponível")
  return aoClicar
    ? html`<button type="button" class=${'cartao clicavel ' + cor} onClick=${aoClicar}>${miolo}</button>`
    : html`<div class=${'cartao ' + cor}>${miolo}</div>`;
}

// Cabeçalho de tela: seta "voltar" discreta + título + ações (exportar, novo...)
// aoVoltar: volta dentro da própria tela (ex.: da conferência para a lista);
// sem ele, volta para a tela anterior (ou para o Início).
// pendencias (v2.49, premissa de 17/12): ETIQUETAS DE PENDÊNCIA compactas AO LADO DO TÍTULO (nada de faixa).
// Só aparecem quando há algo pendente. Use <EtiquetaPendencia> (uma por pendência).
// v2.56 (dono, 31/12): nas telas de relatório a explicação não ocupa linha. nota = dado curto ao lado do título (ex.: "atualizado às…");
// ajuda = texto de explicação atrás do ⓘ (aparece ao tocar). sub continua valendo nas telas de formulário.
export function Cabecalho({ titulo, sub, nota, ajuda, children, aoVoltar, semVoltar, semTrilha, pendencias }) {
  const app = useApp();
  const cel = useCelular();
  const voltar = aoVoltar || (app && app.rota !== 'inicio' ? app.voltar : null);
  const t = app && app.trilha;
  const trilha = !semTrilha && app && app.rota !== 'inicio' && t;
  // v2.56: no computador e no tablet o caminho e o título são UMA linha só (o nome da tela não aparece duas vezes)
  const casa = html`<a href="#inicio" onClick=${(e) => { e.preventDefault(); app.ir('inicio'); }}><svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 11l9-7 9 7M5 10v10h14V10" /></svg> Início</a>`;
  const sep = html`<span class="trilha-sep" aria-hidden="true">›</span>`;
  const trilhaLinha = trilha && !cel && html`<nav class="trilha trilha-linha" aria-label="Você está em">${casa}
      ${t.grupo && html`${sep}<span>${t.grupo}</span>`}${aoVoltar && t.titulo !== titulo && html`${sep}<span>${t.titulo}</span>`}${sep}</nav>`;
  return html`${trilha && cel && html`<nav class="trilha" aria-label="Você está em">
      ${casa}
      ${t.grupo && html`<span class="trilha-sep" aria-hidden="true">›</span><span>${t.grupo}</span>`}
      <span class="trilha-sep trilha-sep-atual" aria-hidden="true">›</span><span class="trilha-atual" aria-current="page">${t.titulo}</span></nav>`}
  <div class="cabecalho">
    <div class="cabecalho-titulo">
      ${!semVoltar && voltar && html`<button class="btn-voltar" title="Voltar" aria-label="Voltar" onClick=${voltar}><${Seta} /></button>`}
      <div><div class="titulo-pend">${trilhaLinha}<h1>${titulo}</h1>${ajuda && html`<${AjudaTela} titulo=${titulo} texto=${ajuda} />`}${nota && html`<span class="titulo-nota">${nota}</span>`}${pendencias && html`<div class="etiq-pend-lista" role="status">${pendencias}</div>`}</div>${sub && html`<p class="sub">${sub}</p>`}</div>
    </div>
    ${children && html`<div class="cabecalho-acoes">${children}</div>`}
  </div>`;
}
// ⓘ ao lado do título: a explicação da tela abre num balão, sem empurrar o relatório (fecha com Esc ou tocando fora)
function AjudaTela({ titulo, texto }) {
  const [aberto, setAberto] = useState(false);
  const ref = useRef(null);
  useEffect(() => {
    if (!aberto) return;
    const fora = (e) => { if (ref.current && !ref.current.contains(e.target)) setAberto(false); };
    const tecla = (e) => { if (e.key === 'Escape') setAberto(false); };
    document.addEventListener('pointerdown', fora); document.addEventListener('keydown', tecla);
    return () => { document.removeEventListener('pointerdown', fora); document.removeEventListener('keydown', tecla); };
  }, [aberto]);
  return html`<span class="ajuda-tela" ref=${ref}>
    <button type="button" class="btn-ajuda" aria-label=${`Sobre a tela ${titulo}`} title="Sobre esta tela" aria-expanded=${aberto} onClick=${() => setAberto(!aberto)}><${Icone} nome="info" tam=${18} /></button>
    <span class=${'ajuda-balao' + (aberto ? ' aberto' : '')} role="status">${aberto ? texto : ''}</span></span>`;
}
// ETIQUETA DE PENDÊNCIA (v2.49): botão compacto em forma de pílula, ao lado do título da tela.
// cor: 'vermelho' (é você quem resolve) · 'azul' (toque para fazer) · 'cinza' (só para saber).
// Sempre ícone + número + texto curto + a ação ("Receber", "Resolver", "Ver"); a pílula inteira é o botão (≥ 44 px).
export function EtiquetaPendencia({ cor = 'vermelho', icone, numero, texto, acao, aoTocar, desativado }) {
  const ico = icone || (cor === 'cinza' ? 'info' : cor === 'azul' ? 'caminhao' : 'aviso');
  return html`<button type="button" class=${'etiq-pend etiq-pend-' + cor} onClick=${aoTocar} disabled=${desativado}>
    <${Icone} nome=${ico} tam=${18} />${numero != null && html`<b class="etiq-pend-num">${numero}</b>`}<span class="etiq-pend-txt">${texto}</span>${acao && html`<span class="etiq-pend-acao">${acao} ›</span>`}</button>`;
}
const Seta = () => html`<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M19 12H5M12 19l-7-7 7-7" /></svg>`;

// ------------------------------ Tabela -------------------------------
// colunas: [{ chave, titulo, valor:(l)=>valor p/ ordenar, render:(l)=>conteúdo, num:true, classe }]
// id: liga o botão "Colunas" (cada pessoa escolhe as colunas visíveis; fica salvo no perfil dela)
// Botão "Colunas" junto do Exportar (mesma faixa dos filtros): a tabela registra as colunas dela aqui
const colunasDaTabela = new Map();      // id -> títulos
const botoesColunas = new Map();        // id -> quantos botões "Colunas" externos estão na tela
const ouvintesColunas = new Set();
export function BotaoColunas({ id }) {
  const [, atualizar] = useState(0);
  const [escolher, setEscolher] = useState(false);
  botoesColunas.set(id, Math.max(1, botoesColunas.get(id) || 0));
  useEffect(() => { const f = () => atualizar((x) => x + 1); ouvintesColunas.add(f);
    return () => { ouvintesColunas.delete(f); botoesColunas.delete(id); }; }, [id]);
  const escondidas = usePreferencia(`colunas.${id}`, []);
  const todas = colunasDaTabela.get(id);
  if (!todas) return null;
  const vis = todas.filter((t, i) => i === 0 || !escondidas.includes(t)).length;
  return html`<button type="button" class="btn btn-sec btn-peq" onClick=${() => setEscolher(true)} aria-haspopup="dialog" title="Escolher as colunas da tabela">
      <span aria-hidden="true">☰</span> <span class="tx tx-2">Colunas</span>${vis < todas.length ? html` <span>(${vis} de ${todas.length})</span>` : ''}</button>
    ${escolher && html`<${EscolherColunas} id=${id} todas=${todas.map((t) => ({ titulo: t }))} escondidas=${escondidas} aoFechar=${() => setEscolher(false)} />`}`;
}

export function Tabela({ id, colunas: colunasBrutas, linhas, aoClicar, vazio, rodape, totais, ordemInicial, chave = 'id', classeLinha, max, aoVerTodos }) {
  const todas = colunasBrutas.filter(Boolean);   // coluna escondida (ex.: valores para pesagem) chega como false
  const escondidas = usePreferencia(id ? `colunas.${id}` : '_', []);
  const [escolher, setEscolher] = useState(false);
  // a 1ª coluna (o que identifica a linha) nunca some
  const colunas = id ? todas.filter((c, i) => i === 0 || !escondidas.includes(String(c.titulo))) : todas;
  const [ord, setOrd] = useState(ordemInicial || null);
  const lista = useMemo(() => {
    if (!ord) return linhas;
    const c = colunas.find((x) => x.chave === ord.chave);
    if (!c) return linhas;
    return ordenar(linhas, c.valor || ((l) => l[c.chave]), ord.dir);
  }, [linhas, ord]);
  const mostrar = max ? lista.slice(0, max) : lista;
  const titulos = todas.map((c) => String(c.titulo));
  useEffect(() => { if (!id) return;
    if ((colunasDaTabela.get(id) || []).join('|') !== titulos.join('|')) { colunasDaTabela.set(id, titulos); ouvintesColunas.forEach((f) => f()); } });
  if (!linhas.length) return html`<${Vazio} texto=${vazio || 'Nenhum registro encontrado.'} />`;
  const barra = id && !botoesColunas.has(id) && html`<div class="tabela-barra">
    <button type="button" class="btn btn-sec btn-peq" onClick=${() => setEscolher(true)} aria-haspopup="dialog">
      <span aria-hidden="true">☰</span> Colunas${colunas.length < todas.length ? ` (${colunas.length} de ${todas.length})` : ''}</button>
    ${escolher && html`<${EscolherColunas} id=${id} todas=${todas} escondidas=${escondidas} aoFechar=${() => setEscolher(false)} />`}</div>`;
  return html`${barra}<div class="tabela-rolagem">
    <table class="tabela">
      <thead><tr>
        ${colunas.map((c) => { const ativa = ord && ord.chave === c.chave;
          const ordenarCol = () => setOrd((o) => ({ chave: c.chave, dir: o && o.chave === c.chave ? -o.dir : (c.num ? -1 : 1) }));
          return html`<th class=${(c.num ? 'n ' : '') + (c.classe || '')} scope="col"
            aria-sort=${ativa ? (ord.dir > 0 ? 'ascending' : 'descending') : null}>
            ${c.ordenar === false || !c.titulo ? c.titulo : html`<button type="button" class="th-ordenar" onClick=${ordenarCol}
              title=${`Ordenar por ${String(c.titulo).toLowerCase()}`}>${c.titulo}${ativa ? (ord.dir > 0 ? ' ▲' : ' ▼') : ''}</button>`}</th>`; })}
      </tr></thead>
      <tbody>
        ${mostrar.map((l) => html`<tr key=${l[chave]} class=${(aoClicar ? 'clicavel ' : '') + (classeLinha ? classeLinha(l) : '')}
          onClick=${aoClicar ? () => aoClicar(l) : null} tabindex=${aoClicar ? '0' : null}
          onKeyDown=${aoClicar ? (e) => { if ((e.key === 'Enter' || e.key === ' ') && e.target === e.currentTarget) { e.preventDefault(); aoClicar(l); } } : null}>
          ${colunas.map((c) => { const v = c.render ? c.render(l) : l[c.chave];
            const dica = typeof v === 'string' || typeof v === 'number' ? String(v) : c.valor ? String(c.valor(l) ?? '') : null;
            return html`<td class=${(c.num ? 'n ' : '') + (c.classe || '') + (celulaVazia(v) ? ' vazia' : '')} data-rotulo=${c.titulo} title=${dica || null}>
            <span class="td-v">${v}</span></td>`; })}
        </tr>`)}
      </tbody>
      ${rodape && html`<tfoot>${rodape}</tfoot>`}
      ${totais && (() => {   // { rotulo, <chave da coluna>: conteúdo }: o total fica sempre embaixo da sua coluna
        const k = Math.max(1, colunas.findIndex((c) => totais[c.chave] !== undefined));
        return html`<tfoot><tr><td colspan=${k}><b>${totais.rotulo}</b></td>
          ${colunas.slice(k).map((c) => (totais[c.chave] !== undefined ? html`<td class="n"><b>${totais[c.chave]}</b></td>` : html`<td></td>`))}</tr></tfoot>`;
      })()}
    </table>
    ${max && lista.length > max && (aoVerTodos
      ? html`<p class="nota">Mostrando ${max} de ${lista.length}. <button type="button" class="btn-link" onClick=${aoVerTodos}>Ver todos (${lista.length})</button></p>`
      : html`<p class="nota">Mostrando ${max} de ${lista.length}. Use os filtros ou exporte para ver tudo.</p>`)}
  </div>`;
}

// janela "Colunas": marcar/desmarcar quais colunas aparecem (salva na hora, no perfil da pessoa)
function EscolherColunas({ id, todas, escondidas, aoFechar }) {
  const chavePref = `colunas.${id}`;
  const alternar = (t) => { const s = new Set(escondidas); if (s.has(t)) s.delete(t); else s.add(t); salvarPreferencia(chavePref, s.size ? [...s] : null); };
  return html`<${Modal} titulo="Colunas desta lista" aoFechar=${aoFechar} semProtecao
    rodape=${html`<button class="btn btn-sec" onClick=${() => salvarPreferencia(chavePref, null)}>Voltar ao padrão</button><span class="espaco"></span>
      <button class="btn btn-pri" onClick=${aoFechar}>Pronto</button>`}>
    <p class="nota">Desmarque o que você não usa. Fica salvo no seu usuário (vale em qualquer aparelho) e o Excel e o PDF seguem a mesma escolha.</p>
    <div class="colunas-lista">${todas.map((c, i) => html`<label class="check colunas-item" key=${String(c.titulo) + i}>
      <input type="checkbox" checked=${i === 0 || !escondidas.includes(String(c.titulo))} disabled=${i === 0} onChange=${() => alternar(String(c.titulo))} />
      ${c.titulo || '(sem título)'}${i === 0 ? html` <small>(sempre aparece)</small>` : ''}</label>`)}</div>
  </${Modal}>`;
}

// Executa uma ação no banco mostrando "salvando…" e erros amigáveis
export function useAcao() {
  const [ocupado, setOcupado] = useState(false);
  async function executar(fn, msgOk) {
    if (ocupado) return null;
    setOcupado(true);
    try {
      const r = await fn();
      if (msgOk) avisar(msgOk, 'ok');
      try { window.dispatchEvent(new Event('pss-salvo')); } catch { /* ignora */ }
      return r ?? true;
    } catch (e) {
      const { mensagemErro } = await import('./util.js');
      avisar(mensagemErro(e), 'erro');
      return null;
    } finally {
      setOcupado(false);
    }
  }
  return [ocupado, executar];
}

export const n = lerNumero;
export const fmtQtd = qtd;

// Telas com período: se a data inicial for mais antiga que o histórico carregado (60 dias), busca o que falta.
// Atualização automática sem perder o que a pessoa está digitando: só volta para "carregando…"
// quando o filtro (datas, produto, local...) muda; nas atualizações de 30 s / tempo real a tela fica como está.
export function useFiltroMudou(chave) {
  const ult = useRef(undefined);
  const k = JSON.stringify(chave);
  return () => { const m = ult.current !== k; ult.current = k; return m; };
}

export function useHistorico(de) {
  const app = useApp();
  useEffect(() => { if (de && app && app.garantirHistorico) app.garantirHistorico(de); }, [de]);
}

// v2.35 · TABELAS GRANDES NO COMPUTADOR (pedido do dono): cada lista ocupa até o fim da janela, sem passar dele.
// O cabeçalho fica no alto e o total (última linha) sempre à vista; ao chegar no fim da rolagem da tabela, a página
// não desce junto (overscroll-behavior no app.css). A altura se refaz sozinha quando a janela muda de tamanho ou
// quando o que está acima (cartões, filtros) muda. Pouco espaço (lista mais abaixo na página) = regra do app.css.
// No celular (cartões) e dentro de janelas (Modal) nada muda.
// v2.36 · VALOR DOS CARTÕES NUNCA QUEBRA (pedido do dono): fica numa linha só; se não couber, o número diminui
// até caber (mínimo 12 px). Vale para todos os cartões (.cartao-valor, .kpi b e .valor-cabe).
const SELETOR_VALOR = '.cartao-valor, .kpi b, .valor-cabe';
export function iniciarAjustesTela() {
  if (window.__ajustesTela) return;
  window.__ajustesTela = true;
  const largo = window.matchMedia('(min-width: 641px)');
  let pedido = 0;
  let refazerValores = false;
  const ajustarValores = () => {
    document.querySelectorAll(SELETOR_VALOR).forEach((el) => {
      const txt = el.textContent;
      if (refazerValores || el.dataset.cabe !== txt) { if (el.style.fontSize) el.style.fontSize = ''; el.dataset.cabe = txt; }
      if (!el.clientWidth || el.scrollWidth <= el.clientWidth + 1) return;
      const fs = parseFloat(getComputedStyle(el).fontSize) || 16;
      el.style.fontSize = Math.max(12, Math.floor(fs * (el.clientWidth / el.scrollWidth) * 0.97)) + 'px';
    });
    refazerValores = false;
  };
  // v2.56 · FAIXA ÚNICA (pedido do dono): filtros + contagem + Excel/PDF/WhatsApp/Colunas na MESMA linha.
  // Se não couber, encolhe por etapas (data-aperto 1 a 3: some o texto de botões que têm ícone); se nem assim couber numa só, fica na etapa com MENOS linhas.
  const numaLinha = (el) => el.clientHeight <= Math.max(0, ...[...el.children].map((c) => c.offsetHeight)) + 6;
  const ajustarFaixas = () => {
    document.querySelectorAll('.filtros-com-acoes').forEach((el) => {
      if (!largo.matches || !el.clientWidth) { delete el.dataset.aperto; delete el._faixa; return; }
      const chave = el.clientWidth + '|' + el.textContent;
      if (el._faixa === chave && !refazerValores) return;
      el._faixa = chave;
      const acoes = el.querySelector('.filtros-acoes');
      const cabe = () => numaLinha(el) && (!acoes || numaLinha(acoes));
      delete el.dataset.aperto;
      let melhor = 0, altura = el.clientHeight;
      for (let n = 1; n <= 3 && !cabe(); n++) {
        el.dataset.aperto = n;
        if (el.clientHeight < altura - 12) { altura = el.clientHeight; melhor = n; }   // só aperta mais se ganhar uma linha inteira
      }
      if (melhor) el.dataset.aperto = melhor; else delete el.dataset.aperto;
    });
  };
  const ajustar = () => {
    pedido = 0;
    ajustarFaixas();
    document.querySelectorAll('.tabela-rolagem').forEach((el) => {
      let v = '';
      if (largo.matches && el.offsetParent && !el.closest('.modal')) {
        const topo = el.getBoundingClientRect().top + window.scrollY;   // posição na página (não muda ao rolar)
        const livre = Math.floor(window.innerHeight - topo - 16);
        if (livre >= 240) v = livre + 'px';
      }
      if (el.style.maxHeight !== v) el.style.maxHeight = v;
    });
    ajustarValores();
  };
  const agendar = () => { if (!pedido) pedido = requestAnimationFrame(ajustar); };
  window.addEventListener('resize', () => { refazerValores = true; agendar(); });
  new MutationObserver(agendar).observe(document.body, { childList: true, subtree: true, characterData: true });
  if ('ResizeObserver' in window) new ResizeObserver(agendar).observe(document.body);
  if (document.fonts && document.fonts.ready) document.fonts.ready.then(() => { refazerValores = true; agendar(); });
  agendar();
}
