// Recebimento de mercadoria (pensado para o celular), com divergência
import { html, AreaProtegida, protegido, useRef, useState, useMemo, useEffect, useApp, Campo, Numero, Escolher, QtdUnidade, Busca, Cabecalho, Vazio, Modal, useAcao, confirmar, avisar, n } from '../ui.js';
import { numeroPedido, data, qtd, moeda, moedaNota, custoNota, contem, fator, qu, pl, plural, UNIDADES_ESTOQUE } from '../util.js';
import { resumoPedido, PrazoEtiqueta } from './pedidos.js';

// Para onde vai (local) e, se o produto conta por volume (ex.: bobina), quantos volumes
const localPadrao = (dados, p) => p?.local_padrao_id || dados.locais.find((l) => l.tipo === 'almoxarifado' && l.ativo)?.id || null;
function Destino({ p, l, aoMudar }) {
  const { dados } = useApp();
  if (!p || p.controla_estoque === false) return null;
  const locais = dados.locais.filter((x) => x.ativo);
  return html`<div class="conf-destino">
    ${locais.length > 1 && html`<label class="campo-inline">Guardar em <select class="entrada" value=${l.local_id ?? localPadrao(dados, p) ?? ''} onChange=${(e) => aoMudar({ local_id: Number(e.target.value) })}>
      ${locais.map((x) => html`<option value=${x.id}>${x.nome}</option>`)}</select></label>`}
    ${p.unidade2 && html`<label class="campo-inline">Quantas ${p.unidade2}s? <${Numero} valor=${l.qtd2 || ''} aoMudar=${(v) => aoMudar({ qtd2: v })} placeholder="0" /></label>`}
  </div>`;
}
const extraDestino = (dados, l, p) => ({ local_id: l.local_id ?? localPadrao(dados, p), qtd2: l.qtd2 === undefined || l.qtd2 === '' ? null : n(l.qtd2) });

const virg = (v) => String(Math.round(v * 1000) / 1000).replace('.', ',');

export function TelaReceber() {
  const { dados, estadoRota, setEstadoRota } = useApp();
  const [busca, setBusca] = useState('');
  const [pedidoId, setPedidoId] = useState(estadoRota?.pedido || null);
  const [semPedido, setSemPedido] = useState(false);
  const ultimoPedido = useRef(null);
  useEffect(() => { if (estadoRota) setEstadoRota(null); }, []);
  useEffect(() => { window.scrollTo(0, 0); }, [pedidoId, semPedido]);

  const pendentes = useMemo(() => dados.pedidos.filter((p) => p.status === 'aberto' || p.status === 'parcial')
    .map((p) => ({ ...p, r: resumoPedido(p, dados) }))
    .filter((p) => contem(`${numeroPedido(p.id)} ${p.id} ${p.r.fornecedor?.nome} ${p.r.itens.map((i) => dados.mapa.produto.get(i.produto_id)?.descricao).join(' ')}`, busca))
    .sort((a, b) => String(a.previsao_entrega).localeCompare(String(b.previsao_entrega))), [dados, busca]);

  // a atualização automática não pode tirar a conferência da tela: se o pedido sumir da lista carregada,
  // continua com o último dado conhecido (o servidor confere tudo de novo ao gravar)
  const atual = pedidoId ? dados.pedidos.find((p) => p.id === pedidoId) : null;
  if (atual) ultimoPedido.current = atual;
  if (pedidoId && (atual || ultimoPedido.current?.id === pedidoId)) return html`<${ConferirPedido} pedido=${atual || ultimoPedido.current} aoVoltar=${() => setPedidoId(null)} />`;
  if (semPedido) return html`<${ReceberSemPedido} aoVoltar=${() => setSemPedido(false)} />`;

  return html`
    <${Cabecalho} titulo="Receber mercadoria" sub="Escolha o pedido que está chegando para conferir">
      <button class="btn btn-sec" onClick=${() => setSemPedido(true)}>Recebimento sem pedido</button>
    </${Cabecalho}>
    <div class="filtros"><${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Nº do pedido, fornecedor ou produto" /></div>
    ${pendentes.length === 0 ? html`<${Vazio} texto="Nenhum pedido aguardando entrega. Se chegou mercadoria sem pedido, use “Recebimento sem pedido”." />`
      : html`<div class="lista-cartoes">${pendentes.map((p) => html`<button class="cartao-lista" onClick=${() => setPedidoId(p.id)}>
          <div class="cl-topo"><b>${numeroPedido(p.id)}</b><${PrazoEtiqueta} r=${p.r} /></div>
          <div class="cl-titulo">${p.r.fornecedor?.nome}</div>
          <div class="cl-sub">Previsão ${data(p.previsao_entrega)} · ${pl(p.r.itens.length, 'item', 'itens')}${p.status === 'parcial' ? ' · já recebido em parte' : ''}</div>
          <div class="cl-itens">${p.r.itens.slice(0, 3).map((i) => dados.mapa.produto.get(i.produto_id)?.descricao).join(' · ')}${p.r.itens.length > 3 ? ' …' : ''}</div>
        </button>`)}</div>`}`;
}

// v2.42 (R10): nota fiscal obrigatória; "Veio sem nota" só com o motivo (o banco também exige)
// v2.48 (dono, 17/12): no lugar da caixinha, o botão pequeno "Informar compras" (mesma função: libera deixar a nota em
// branco, com o motivo). O comprador recebe o aviso "O almoxarifado não soube informar o número da nota. Cheque com o
// fornecedor." (o banco marca o recebimento para ele dar ciência, mesmo com pedido e cadastros certos).
export const AVISO_SEM_NOTA = 'O almoxarifado não soube informar o número da nota. Cheque com o fornecedor.';
function CampoNota({ nf, setNf, semNota, setSemNota, motivo, setMotivo }) {
  return html`<div class="nota-fiscal">
    ${!semNota ? html`<${Campo} rotulo="Nº da nota fiscal" obrigatorio><input class="entrada" inputmode="numeric" maxlength="60" value=${nf} onInput=${(e) => setNf(e.target.value)} /></${Campo}>`
      : html`<${Campo} rotulo="Por que veio sem nota?" obrigatorio><input class="entrada" maxlength="500" value=${motivo} onInput=${(e) => setMotivo(e.target.value)}
      placeholder="ex.: fornecedor manda a nota por e-mail amanhã; amostra grátis" /></${Campo}>`}
    <div class="nf-sem">
      ${!semNota && html`<span class="nota">Veio sem nota?</span>`}
      <button type="button" class=${'btn btn-sec btn-peq' + (semNota ? ' nf-ativo' : '')} aria-pressed=${semNota} onClick=${() => setSemNota(!semNota)}>
        ${semNota ? '✓ ' : ''}Informar compras</button>
      ${semNota && html`<small class="nf-sem-aviso">O comprador vai receber: <b>${AVISO_SEM_NOTA}</b> Achou a nota? Toque de novo no botão.</small>`}
    </div>
  </div>`;
}
// v2.48.1: total da nota para conferir com o papel (centavos arredondados item a item, como na nota)
const cent = (v) => Math.round((v + Number.EPSILON) * 100) / 100;
function TotalNota({ total, semPreco = 0 }) {
  return html`<div class="total-nota-conf" role="status">
    <div class="tnc-linha"><span>Total da nota</span><b>${moedaNota(total)}</b></div>
    ${semPreco > 0 && html`<small class="tnc-falta">Falta somar ${pl(semPreco, 'item sem preço', 'itens sem preço')}.</small>`}
    <small>Soma dos produtos. Confira com a nota. Frete, imposto ou desconto podem dar diferença.</small>
  </div>`;
}
const notaOk = (nf, semNota, motivo) => (semNota ? motivo.trim().length >= 5 : !!nf.trim());
const NOTA_ERRO = 'Informe o número da nota fiscal. Se veio sem nota, toque em "Informar compras" e escreva o motivo.';
// v2.48 (dono, 17/12): "Avisei o comprador" começa desmarcado; sem marcar, o sistema pergunta (nada automático; o banco também exige)
const AVISO_COMPRADOR = 'Você avisou o comprador? Se sim, clique na opção "Avisei o comprador e ele autorizou receber".';
function pedirAvisoComprador() {
  avisar(AVISO_COMPRADOR, 'erro');
  const el = document.getElementById('avisei-comprador');
  if (el) { el.scrollIntoView({ block: 'center', behavior: 'smooth' }); el.focus({ preventScroll: true }); }
}

// v2.54 (dono, 30/12): PREÇO MUITO DIFERENTE DO ÚLTIMO CUSTO (mais de 10%, parâmetro alerta_custo_pct). O banco faz a conta
// com o mesmo pacote do recebimento e só grava com custos_conferidos. Devolve { ok } ou { corrigir: [índices dos itens] }.
const irParaPreco = (k) => setTimeout(() => {   // leva direto ao campo do preço que precisa de correção
  const el = document.querySelector(`[data-preco="${k}"] input`);
  if (el) { el.scrollIntoView({ block: 'center', behavior: 'smooth' }); el.focus({ preventScroll: true }); el.select(); }
}, 150);
// v2.55 (dono, 30/12): cores com significado: vermelho = o que está sendo lançado, verde = referência, azul = data
function difCusto(c) {
  if (c.pct === null) return { cor: 'novo', sinal: '!', forte: 'PRIMEIRA ENTRADA COM PREÇO', resto: 'não há custo anterior para comparar' };
  const base = c.ultimo ? 'último custo' : 'custo médio'; const vezes = c.custo / (c.ultimo || c.medio); const pct = Math.abs(Number(c.pct));
  const br = (v, d = 0) => v.toLocaleString('pt-BR', { maximumFractionDigits: d });
  if (vezes >= 2) return { sinal: '▲', forte: 'MUITO ACIMA', resto: `${br(vezes, vezes < 10 ? 1 : 0)} vezes o ${base}` };
  if (vezes <= 0.5) return { sinal: '▼', forte: 'MUITO ABAIXO', resto: `${br(pct, pct > 99 ? 1 : 0)}% menor que o ${base}` };
  return c.pct > 0 ? { sinal: '▲', forte: 'ACIMA', resto: `${br(pct)}% maior que o ${base}` } : { sinal: '▼', forte: 'ABAIXO', resto: `${br(pct)}% menor que o ${base}` };
}
async function conferirCustos({ api, dados, executar, pacote, unidadeDe }) {
  const achados = await executar(() => api.rpc('conferir_custos_recebimento', { p: pacote }).then((l) => ({ l: l || [] })));
  if (!achados) return null;
  if (!achados.l.length) return { ok: true };
  const ok = await confirmar({ titulo: 'Confira o preço antes de gravar', cancelar: 'Corrigir o preço', ok: 'Conferi, está certo', grande: true, destacarCancelar: true, mensagem: html`
    ${achados.l.map((c) => { const p = dados.mapa.produto.get(Number(c.produto_id)); const un = unidadeDe(c.indice); const f = fator(p, un); const d = difCusto(c);
      const it = pacote.itens[c.indice]; const total = c.custo * it.quantidade * fator(p, it.unidade);
      return html`<div class=${'custo-conf' + (d.cor ? ' cc-' + d.cor : '')} key=${c.indice}>
        <b class="cc-prod">${p?.codigo} · ${p?.descricao}</b>
        <div class="cc-dif"><span aria-hidden="true">${d.sinal}</span><span><b>${d.forte}:</b> ${d.resto}</span></div>
        <div class="cc-lancado"><span>Você está lançando</span><b>${custoNota(c.custo * f)}</b><small>por ${un}</small></div>
        ${c.ultimo || c.medio ? html`<div class="cc-refs">
          ${c.ultimo ? html`<div><span>Último custo</span><b>${custoNota(c.ultimo * f)}</b><small>em <b class="cc-data">${data(c.ultima_data)}</b></small></div>` : null}
          ${c.medio ? html`<div><span>Custo médio</span><b>${custoNota(c.medio * f)}</b><small>da empresa</small></div>` : null}
        </div>` : null}
        <div class="cc-total"><span>Total deste item na nota</span><b>${moedaNota(total)}</b></div>
      </div>`; })}
    <p class="cc-dica"><b>Olhe na nota:</b> o preço é por unidade, milheiro, caixa ou quilo?</p>` });
  return ok ? { ok: true } : { corrigir: achados.l.map((c) => c.indice) };
}

function ConferirPedido({ pedido, aoVoltar }) {
  const { dados, recarregar, api } = useApp();
  const r = resumoPedido(pedido, dados);
  const [nf, setNf] = useState('');
  const [semNota, setSemNota] = useState(false);
  const [motivoNota, setMotivoNota] = useState('');
  const [obs, setObs] = useState('');
  const [avisado, setAvisado] = useState(false);
  const [restante, setRestante] = useState('aguardar');   // aguardar | encerrar
  const [linhas, setLinhas] = useState(() => r.itens.map((i) => {
    const p = dados.mapa.produto.get(i.produto_id); const f = fator(p, i.unidade);
    const falta = Math.max(i.quantidade_base - i.qtd_recebida_base, 0) / f;
    return { k: i.id, pedido_item_id: i.id, produto_id: i.produto_id, unidade: i.unidade, quantidade: virg(falta), falta,
      conferido: false, mudarPreco: false, preco: virg(Number(i.preco_unitario)) };
  }));
  const [extras, setExtras] = useState([]);
  const [ocupado, executar] = useAcao();
  const mudar = (k, ch) => setLinhas((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  const mudarExtra = (k, ch) => setExtras((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  const item = (l) => r.itens.find((i) => i.id === l.pedido_item_id);
  // total do item: quantidade que chegou × preço (o da nota, se for diferente; senão o do pedido), na unidade do pedido
  const totalItem = (l) => { const it = item(l); const p = dados.mapa.produto.get(l.produto_id);
    return cent((n(l.quantidade) || 0) * fator(p, l.unidade) / fator(p, it.unidade) * (l.mudarPreco ? (n(l.preco) || 0) : Number(it.preco_unitario) || 0)); };
  const totalNota = linhas.reduce((s, l) => s + totalItem(l), 0);
  const semPreco = linhas.filter((l) => n(l.quantidade) > 0 && !(totalItem(l) > 0)).length + extras.filter((e) => e.produto_id && n(e.quantidade) > 0).length;

  // diferenças em relação ao pedido, calculadas na hora
  const analise = useMemo(() => {
    const div = []; let falta = false;
    for (const l of linhas) {
      const p = dados.mapa.produto.get(l.produto_id); const it = item(l);
      const q = n(l.quantidade) || 0; const d = q - l.falta;
      if (d > 0.0005) div.push(`${p.descricao}: veio ${qu(d, l.unidade)} a mais`);
      if (d < -0.0005) { falta = true; if (restante === 'encerrar') div.push(`${p.descricao}: veio ${qu(-d, l.unidade)} a menos (o restante não virá)`); }
      if (l.mudarPreco && Math.abs((n(l.preco) || 0) - Number(it.preco_unitario)) >= 0.005)
        div.push(`${p.descricao}: preço da nota ${moeda(n(l.preco))} por ${it.unidade} (pedido ${moeda(it.preco_unitario)})`);
    }
    for (const e of extras.filter((x) => x.produto_id && n(x.quantidade) > 0)) div.push(`${dados.mapa.produto.get(e.produto_id)?.descricao}: item fora do pedido`);
    return { div, falta };
  }, [linhas, extras, restante]);
  const temDiv = analise.div.length > 0;

  async function registrar() {
    if (!notaOk(nf, semNota, motivoNota)) return avisar(NOTA_ERRO, 'erro');
    if (temDiv && !obs.trim()) return avisar('Recebimento com divergência: escreva a ressalva antes de confirmar.', 'erro');
    if (temDiv && !avisado) return pedirAvisoComprador();
    const its = [...linhas, ...extras.filter((e) => e.produto_id)];
    const pacote = { pedido_id: pedido.id, nota_fiscal: semNota ? null : nf.trim(), motivo_sem_nota: semNota ? motivoNota.trim() : null, observacao: obs, comprador_avisado: avisado,
      encerrar_pendente: analise.falta && restante === 'encerrar',
      itens: its.map((l) => {
        const it = l.pedido_item_id ? item(l) : null; const p = dados.mapa.produto.get(l.produto_id);
        // preço da nota é digitado por unidade do pedido; envia na unidade da quantidade
        const precoNota = it && l.mudarPreco ? (n(l.preco) || 0) * fator(p, l.unidade) / fator(p, it.unidade) : null;
        return { produto_id: l.produto_id, pedido_item_id: l.pedido_item_id || null, quantidade: n(l.quantidade) || 0, unidade: l.unidade, preco_nota: precoNota, ...extraDestino(dados, l, p) };
      }) };
    const custos = await conferirCustos({ api, dados, executar, pacote, unidadeDe: (i) => (its[i].pedido_item_id ? item(its[i]).unidade : its[i].unidade) });
    if (!custos) return;
    if (custos.corrigir) {   // abre o campo do preço da nota nos itens apontados
      const ks = custos.corrigir.map((i) => its[i].k);
      setLinhas((l) => l.map((x) => (ks.includes(x.k) ? { ...x, mudarPreco: true, conferido: false } : x)));
      return irParaPreco(ks[0]);
    }
    const ok = await confirmar({ titulo: temDiv ? 'Confirmar recebimento COM DIVERGÊNCIA' : 'Confirmar recebimento', ok: 'Dar entrada no estoque', mensagem: html`
      <p>Pedido <b>${numeroPedido(pedido.id)}</b> · ${r.fornecedor?.nome} · ${semNota ? 'SEM NOTA FISCAL' : `NF ${nf}`}</p>
      <ul class="lista-simples">${its.filter((l) => n(l.quantidade) > 0).map((l) => html`<li><b>${qu(n(l.quantidade), l.unidade)}</b> ${dados.mapa.produto.get(l.produto_id)?.descricao}</li>`)}</ul>
      <p>Total da nota: <b>${moedaNota(totalNota)}</b>${semPreco > 0 ? ` (falta somar ${pl(semPreco, 'item sem preço', 'itens sem preço')})` : ''}</p>
      ${semNota && html`<div class="alerta">Sem nota fiscal: o comprador vai receber o aviso <b>${AVISO_SEM_NOTA}</b></div>`}
      ${analise.falta && html`<p class="nota">O que faltou: <b>${restante === 'encerrar' ? 'não vem mais, o pedido será encerrado' : 'ainda vai chegar (entrega parcial)'}</b>.</p>`}
      ${temDiv && html`<div class="alerta"><b>Divergências:</b><ul class="lista-simples">${analise.div.map((d) => html`<li>${d}</li>`)}</ul>
        O pedido ficará marcado como <b>recebido com divergência</b> até o comprador dar ciência no sistema.</div>`}` });
    if (!ok) return;
    const res = await executar(() => api.rpc('registrar_recebimento', { p: { ...pacote, custos_conferidos: true } }), temDiv ? 'Recebido com divergência. O comprador vai ver o aviso no sistema.' : semNota ? 'Recebimento registrado sem nota. O comprador vai ver o aviso no sistema.' : 'Recebimento registrado. Estoque atualizado!');
    if (res) { await recarregar(); aoVoltar(); }
  }

  return html`<${AreaProtegida} rotulo="conferência do recebimento">
    <${Cabecalho} aoVoltar=${protegido(aoVoltar)} titulo=${`Conferir ${numeroPedido(pedido.id)}`} sub=${`${r.fornecedor?.nome} · pedido em ${data(pedido.data_pedido)} · previsão ${data(pedido.previsao_entrega)}`} />
    <${CampoNota} nf=${nf} setNf=${setNf} semNota=${semNota} setSemNota=${setSemNota} motivo=${motivoNota} setMotivo=${setMotivoNota} />
    <p class="nota">Confira cada item e informe a quantidade que <b>chegou agora</b>. Já vem preenchido com o que falta receber.</p>
    <div class="lista-conferencia">
      ${linhas.map((l) => { const p = dados.mapa.produto.get(l.produto_id); const it = item(l);
        const recebido = it.qtd_recebida_base / fator(p, it.unidade);
        const dif = (n(l.quantidade) || 0) - l.falta;
        return html`<div class=${'conf-item' + (Math.abs(dif) > 0.0005 || (l.mudarPreco && Math.abs((n(l.preco) || 0) - it.preco_unitario) >= 0.005) ? ' dif' : l.conferido ? ' ok' : '')} key=${l.k}>
          <div class="conf-cab"><b>${p?.descricao}</b><small>${p?.codigo}</small></div>
          <div class="conf-info">Pedido: <b>${qu(it.quantidade, it.unidade)}</b>${recebido > 0 ? html` · já recebido ${qu(recebido, it.unidade)}` : ''} · falta <b>${qu(l.falta, it.unidade)}</b> · ${moeda(it.preco_unitario)} por ${it.unidade}</div>
          <div class="conf-rotulo">Quantidade que chegou:</div>
          <div class="conf-entrada">
            <${QtdUnidade} produto=${p} valor=${l.quantidade} unidade=${l.unidade} aoMudar=${(v, u) => mudar(l.k, u !== l.unidade
              ? { unidade: u, quantidade: virg((n(v) || 0) * fator(p, l.unidade) / fator(p, u)), falta: l.falta * fator(p, l.unidade) / fator(p, u) } : { quantidade: v })} />
            <button class=${'btn ' + (l.conferido ? 'btn-ok' : 'btn-sec')} onClick=${() => mudar(l.k, { conferido: !l.conferido })}>${l.conferido ? '✓ Conferido' : 'Conferir'}</button>
          </div>
          <${Destino} p=${p} l=${l} aoMudar=${(ch) => mudar(l.k, ch)} />
          ${Math.abs(dif) > 0.0005 && html`<div class="conf-dif">${dif < 0 ? `Faltando ${qu(-dif, l.unidade)}` : `Veio ${qu(dif, l.unidade)} a mais`}</div>`}
          <label class="check"><input type="checkbox" checked=${l.mudarPreco} onChange=${(e) => mudar(l.k, { mudarPreco: e.target.checked })} /> Preço da nota diferente do pedido</label>
          ${l.mudarPreco && html`<${Campo} rotulo=${`Preço na nota (por ${it.unidade})`}><span data-preco=${l.k}><${Numero} valor=${l.preco} aoMudar=${(v) => mudar(l.k, { preco: v })} /></span></${Campo}>`}
          <div class="conf-total"><span>Total do item</span><b>${moedaNota(totalItem(l))}</b></div>
        </div>`; })}
    </div>
    ${extras.length > 0 && html`<h3>Itens que vieram fora do pedido</h3>`}
    <div class="linhas-itens">${extras.map((e) => { const p = dados.mapa.produto.get(e.produto_id); return html`<div class="linha-item" key=${e.k}>
      <${Escolher} itens=${dados.produtos.filter((x) => x.ativo)} valor=${e.produto_id} rotuloDe=${(x) => `${x.codigo} · ${x.descricao}`}
        aoMudar=${(id, pr) => mudarExtra(e.k, { produto_id: id, unidade: pr.unidade_compra || pr.unidade_estoque })} />
      <${QtdUnidade} produto=${p} valor=${e.quantidade} unidade=${e.unidade} desabilitado=${!p} aoMudar=${(v, u) => mudarExtra(e.k, { quantidade: v, unidade: u })} />
      <button class="btn-icone btn-remover" onClick=${() => setExtras((x) => x.filter((y) => y.k !== e.k))}>✕</button>
      <${Destino} p=${p} l=${e} aoMudar=${(ch) => mudarExtra(e.k, ch)} /></div>`; })}</div>
    <button class="btn btn-sec btn-bloco-cel" onClick=${() => setExtras((x) => [...x, { k: Math.random(), produto_id: null, quantidade: '', unidade: null }])}>+ Item fora do pedido</button>
    <${TotalNota} total=${totalNota} semPreco=${semPreco} />

    ${analise.falta && html`<div class="painel opcoes">
      <b>Chegou menos do que o pedido. E o restante?</b>
      <label class="opcao"><input type="radio" name="rest" checked=${restante === 'aguardar'} onChange=${() => setRestante('aguardar')} />
        <span><b>Ainda vai chegar</b><small>Entrega parcial: o pedido continua aberto esperando o restante.</small></span></label>
      <label class="opcao"><input type="radio" name="rest" checked=${restante === 'encerrar'} onChange=${() => setRestante('encerrar')} />
        <span><b>Não vem mais</b><small>Recebe o que chegou, encerra o pedido e marca como divergência para o comprador.</small></span></label>
    </div>`}

    ${temDiv && html`<div class="painel painel-alerta">
      <h3>⚠ Recebimento com divergência</h3>
      <ul class="lista-simples">${analise.div.map((d) => html`<li>${d}</li>`)}</ul>
      <p class="nota">Você pode receber normalmente. O pedido fica marcado como <b>recebido com divergência</b> e o comprador precisa dar ciência no sistema.</p>
      <label class="check destaque"><input type="checkbox" id="avisei-comprador" checked=${avisado} onChange=${(e) => setAvisado(e.target.checked)} /> Avisei o comprador e ele autorizou receber</label>
    </div>`}
    <${Campo} rotulo=${temDiv ? 'Ressalva (obrigatória)' : 'Observação'} obrigatorio=${temDiv}
      ajuda="Ex.: veio 510 sacos, comprador autorizou por WhatsApp; 2 sacos rasgados; motorista volta amanhã…">
      <textarea class="entrada" rows="3" value=${obs} onInput=${(e) => setObs(e.target.value)}></textarea></${Campo}>
    <div class="barra-acao"><button class=${'btn btn-grande ' + (temDiv ? 'btn-alerta' : 'btn-pri')} disabled=${ocupado} onClick=${registrar}>
      ${ocupado ? 'Registrando…' : temDiv ? 'Receber com divergência' : 'Confirmar recebimento'}</button></div></${AreaProtegida}>`;
}

// ------------------------- recebimento SEM pedido -------------------------
// Fornecedor e nota fiscal obrigatórios (o banco confere). Se o fornecedor ou o produto não
// estiver cadastrado, o "+" faz um PRÉ-CADASTRO na hora; o comprador completa depois (sininho dele).
// v2.51 (dono, 29/12): ESTOQUE DE TERCEIROS. O cliente manda a embalagem dele para produzirmos com a marca dele: o botão
// troca o formulário (cliente dono + quantidade; sem preço, sem comprador, sem financeiro). O banco confere tudo.
const novaLinha = () => ({ k: Math.random(), produto_id: null, quantidade: '', unidade: null, custo: '' });
function ReceberSemPedido({ aoVoltar }) {
  const { dados, recarregar, api } = useApp();
  const [forn, setForn] = useState(null);
  const [nf, setNf] = useState('');
  const [semNota, setSemNota] = useState(false);
  const [motivoNota, setMotivoNota] = useState('');
  const [obs, setObs] = useState('');
  const [avisado, setAvisado] = useState(false);
  const [linhas, setLinhas] = useState([novaLinha()]);
  const [terc, setTerc] = useState(false);
  const [cliente, setCliente] = useState('');
  const [preForn, setPreForn] = useState(false);
  const [preProd, setPreProd] = useState(null);   // k da linha que pediu o pré-cadastro
  const [ocupado, executar] = useAcao();
  const mudar = (k, ch) => setLinhas((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  const prod = (id) => dados.mapa.produto.get(id);
  const totalLinha = (l) => cent((n(l.quantidade) || 0) * (n(l.custo) || 0));
  const totalNota = linhas.reduce((s, l) => s + totalLinha(l), 0);
  const semPrecoQtd = linhas.filter((l) => l.produto_id && n(l.quantidade) > 0 && !(n(l.custo) > 0)).length;

  async function registrar() {
    const its = linhas.filter((l) => l.produto_id && n(l.quantidade) > 0);
    if (!forn) return avisar('Escolha o fornecedor. Se ele não estiver na lista, toque em "+ Pré-cadastro".', 'erro');
    if (!notaOk(nf, semNota, motivoNota)) return avisar(NOTA_ERRO, 'erro');
    if (!its.length) return avisar('Informe pelo menos 1 item e a quantidade.', 'erro');
    const semPreco = its.find((l) => prod(l.produto_id)?.pre_cadastro && !(n(l.custo) > 0));
    if (semPreco) return avisar(`Informe o preço de ${prod(semPreco.produto_id)?.descricao} (produto novo, ainda sem custo).`, 'erro');
    if (!obs.trim()) return avisar('Escreva a ressalva: por que chegou sem pedido e com quem foi combinado.', 'erro');
    if (!avisado) return pedirAvisoComprador();
    const pacote = { fornecedor_id: forn, nota_fiscal: semNota ? null : nf.trim(), motivo_sem_nota: semNota ? motivoNota.trim() : null, observacao: obs, comprador_avisado: avisado,
      itens: its.map((l) => ({ produto_id: l.produto_id, quantidade: n(l.quantidade), unidade: l.unidade, custo_unitario: n(l.custo), ...extraDestino(dados, l, prod(l.produto_id)) })) };
    const custos = await conferirCustos({ api, dados, executar, pacote, unidadeDe: (i) => its[i].unidade });
    if (!custos) return;
    if (custos.corrigir) return irParaPreco(its[custos.corrigir[0]].k);
    const ok = await confirmar({ titulo: 'Confirmar recebimento SEM PEDIDO', ok: 'Dar entrada no estoque', mensagem: html`
      <p>${dados.mapa.fornecedor.get(forn)?.nome} · ${semNota ? 'SEM NOTA FISCAL' : `NF ${nf}`}</p>
      <ul class="lista-simples">${its.map((l) => html`<li><b>${qu(n(l.quantidade), l.unidade)}</b> ${prod(l.produto_id)?.descricao}${n(l.custo) > 0 ? ` · ${moedaNota(totalLinha(l))}` : ''}</li>`)}</ul>
      ${totalNota > 0 && html`<p>Total da nota: <b>${moedaNota(totalNota)}</b>${semPrecoQtd > 0 ? ` (falta somar ${pl(semPrecoQtd, 'item sem preço', 'itens sem preço')})` : ''}</p>`}
      ${semNota && html`<div class="alerta">Sem nota fiscal: o comprador vai receber o aviso <b>${AVISO_SEM_NOTA}</b></div>`}
      <div class="alerta">Entra no estoque agora e fica marcado como <b>recebido sem pedido</b> até o comprador dar ciência no sistema.</div>` });
    if (!ok) return;
    const res = await executar(() => api.rpc('registrar_recebimento', { p: { ...pacote, custos_conferidos: true } }), 'Recebido sem pedido. O comprador vai ver o aviso no sistema.');
    if (res) { await recarregar(); aoVoltar(); }
  }
  // de terceiros: aparecem os produtos do cliente e os que ainda não têm custo (o que a empresa compra fica fora)
  const clientes = [...new Set(dados.produtos.filter((x) => x.de_terceiros && x.terceiro_nome).map((x) => x.terceiro_nome))].sort((a, b) => a.localeCompare(b, 'pt-BR'));
  const opcoes = dados.produtos.filter((x) => x.ativo && x.categoria !== 'intermediario' && (terc ? x.categoria !== 'produto_acabado' && x.controla_estoque !== false && !(Number(x.custo_medio) > 0) : !x.de_terceiros))
    .sort((a, b) => (terc ? Number(!!b.de_terceiros) - Number(!!a.de_terceiros) : 0));
  function alternarTerceiros() {
    const novo = !terc;
    setTerc(novo);
    // produto escolhido que não serve no outro tipo de recebimento sai da linha (a quantidade digitada fica)
    setLinhas((l) => l.map((x) => { const p = prod(x.produto_id); if (!p) return x;
      return (novo ? Number(p.custo_medio) > 0 || p.controla_estoque === false || p.categoria === 'produto_acabado' : p.de_terceiros) ? { ...x, produto_id: null, unidade: null } : x; }));
  }
  async function registrarTerceiros() {
    const its = linhas.filter((l) => l.produto_id && n(l.quantidade) > 0);
    if (cliente.trim().length < 2) return avisar('Informe de qual cliente é a mercadoria.', 'erro');
    if (!its.length || its.length < linhas.filter((l) => l.produto_id).length) return avisar('Informe o produto e a quantidade de cada item.', 'erro');
    const novos = its.map((l) => prod(l.produto_id)).filter((p) => !p.de_terceiros && !p.pre_cadastro);
    const ok = await confirmar({ titulo: 'Confirmar estoque de terceiros', ok: 'Dar entrada no estoque', mensagem: html`
      <p>Mercadoria de <b>${cliente.trim()}</b>${nf.trim() ? ` · NF ${nf.trim()}` : ''}</p>
      <ul class="lista-simples">${its.map((l) => html`<li><b>${qu(n(l.quantidade), l.unidade)}</b> ${prod(l.produto_id)?.descricao}</li>`)}</ul>
      <p>Entra sem custo. Não vai para compras nem para o financeiro.</p>
      ${novos.length > 0 && html`<div class="alerta">A partir de agora, <b>${novos.map((p) => p.descricao).join(', ')}</b> fica como produto do cliente e sai das compras. Confira se é o produto certo.</div>`}` });
    if (!ok) return;
    const res = await executar(() => api.rpc('registrar_recebimento_terceiros', { p: { terceiro_nome: cliente, nota_fiscal: nf.trim() || null, observacao: obs,
      itens: its.map((l) => ({ produto_id: l.produto_id, quantidade: n(l.quantidade), unidade: l.unidade, ...extraDestino(dados, l, prod(l.produto_id)) })) } }), 'Estoque de terceiros registrado.');
    if (res) { await recarregar(); aoVoltar(); }
  }
  return html`<${AreaProtegida} rotulo="recebimento sem pedido">
    <${Cabecalho} aoVoltar=${protegido(aoVoltar)} titulo="Recebimento sem pedido" sub="Mercadoria que chegou sem pedido de compra no sistema" />
    <div class=${'terc-faixa' + (terc ? ' ativo' : '')}>
      <button type="button" class="btn btn-sec terc-botao" aria-pressed=${terc} onClick=${alternarTerceiros}>${terc ? '✓ ' : ''}Estoque de terceiros</button>
      <span>${terc ? html`<b>Mercadoria do cliente.</b> Entra só a quantidade: sem custo, sem compras, sem financeiro. Não é? Toque de novo.` : 'O cliente mandou a embalagem dele? Toque aqui.'}</span>
    </div>
    ${terc ? html`<div class="terc-campos">
      <${Campo} rotulo="De qual cliente é?" obrigatorio><input class="entrada" list="terc-clientes" maxlength="100" value=${cliente} onInput=${(e) => setCliente(e.target.value)} placeholder="Nome do cliente" /></${Campo}>
      <datalist id="terc-clientes">${clientes.map((c) => html`<option value=${c} />`)}</datalist>
      <${Campo} rotulo="Nº da nota fiscal (se tiver)"><input class="entrada" inputmode="numeric" maxlength="60" value=${nf} onInput=${(e) => setNf(e.target.value)} /></${Campo}>
    </div>` : html`<div class="rsp-forn">
      <${Campo} rotulo="Fornecedor" obrigatorio ajuda="Não está na lista? Toque em “+ Pré-cadastro” e escreva a razão social.">
        <div class="escolher-mais"><${Escolher} itens=${dados.fornecedores.filter((x) => x.ativo)} valor=${forn} aoMudar=${setForn} rotuloDe=${(x) => x.nome}
          detalheDe=${(x) => (x.pre_cadastro ? 'pré-cadastro' : '')} placeholder="Buscar fornecedor…" />
          <button type="button" class="btn btn-pre" title="Fornecedor não está na lista? Faça o pré-cadastro" aria-label="Pré-cadastro de fornecedor" onClick=${() => setPreForn(true)}>+ Pré-cadastro</button></div></${Campo}>
    </div>
    <${CampoNota} nf=${nf} setNf=${setNf} semNota=${semNota} setSemNota=${setSemNota} motivo=${motivoNota} setMotivo=${setMotivoNota} />`}
    <h3>O que chegou</h3>
    <div class="rsp-lista">
      ${linhas.map((l) => { const p = prod(l.produto_id); return html`<div class=${'rsp-item' + (terc ? ' rsp-terc' : '')} key=${l.k}>
        <div class="rsp-prod">
          <div class="escolher-mais"><${Escolher} itens=${opcoes} valor=${l.produto_id} rotuloDe=${(x) => `${x.codigo} · ${x.descricao}`} detalheDe=${(x) => (x.de_terceiros ? `do cliente ${x.terceiro_nome}` : '')}
            aoMudar=${(id, pr) => { mudar(l.k, { produto_id: id, unidade: pr.unidade_compra || pr.unidade_estoque }); if (terc && pr.de_terceiros && !cliente.trim()) setCliente(pr.terceiro_nome); }} placeholder="Buscar produto…" />
            <button type="button" class="btn btn-pre" title="Produto não está na lista? Faça o pré-cadastro" aria-label="Pré-cadastro de produto" onClick=${() => setPreProd(l.k)}>+ Pré-cadastro</button></div>
          ${p?.pre_cadastro && html`<small class="texto-laranja">Pré-cadastro: o comprador vai completar o cadastro.</small>`}
        </div>
        <label class="rsp-campo"><span>Quantidade</span><${QtdUnidade} produto=${p} valor=${l.quantidade} unidade=${l.unidade} desabilitado=${!p} aoMudar=${(v, u) => mudar(l.k, { quantidade: v, unidade: u })} /></label>
        ${!terc && html`<label class="rsp-campo"><span>Preço por ${l.unidade || 'unidade'}${p?.pre_cadastro ? ' *' : ' (opcional)'}</span><span data-preco=${l.k}><${Numero} valor=${l.custo} aoMudar=${(v) => mudar(l.k, { custo: v })} placeholder="0,00" /></span></label>
        <div class="rsp-campo rsp-total"><span>Total</span><b>${totalLinha(l) > 0 ? moedaNota(totalLinha(l)) : '–'}</b></div>`}
        <${Destino} p=${p} l=${l} aoMudar=${(ch) => mudar(l.k, ch)} />
        ${linhas.length > 1 && html`<button type="button" class="btn btn-sec btn-peq rsp-remover" onClick=${() => setLinhas((x) => x.filter((y) => y.k !== l.k))}>✕ Tirar item</button>`}
      </div>`; })}
    </div>
    <div class="rsp-rodape">
      <button class="btn btn-sec btn-bloco-cel" onClick=${() => setLinhas((x) => [...x, novaLinha()])}>+ Item</button>
    </div>
    ${terc ? html`<${Campo} rotulo="Observação (opcional)"><textarea class="entrada" rows="2" maxlength="1000" value=${obs} onInput=${(e) => setObs(e.target.value)}></textarea></${Campo}>
    <div class="barra-acao"><button class="btn btn-pri btn-grande" disabled=${ocupado} onClick=${registrarTerceiros}>${ocupado ? 'Registrando…' : 'Receber estoque de terceiros'}</button></div>` : html`
    <${TotalNota} total=${totalNota} semPreco=${semPrecoQtd} />
    <div class="painel painel-alerta">
      <h3>⚠ Recebimento sem pedido de compra</h3>
      <p class="nota">Você pode receber normalmente. Fica registrado como <b>recebido sem pedido</b> e o comprador precisa dar ciência no sistema.</p>
      <label class="check destaque"><input type="checkbox" id="avisei-comprador" checked=${avisado} onChange=${(e) => setAvisado(e.target.checked)} /> Avisei o comprador e ele autorizou receber</label>
    </div>
    <${Campo} rotulo="Ressalva (obrigatória)" obrigatorio ajuda="Por que chegou sem pedido? Com quem foi combinado?"><textarea class="entrada" rows="3" value=${obs} onInput=${(e) => setObs(e.target.value)}></textarea></${Campo}>
    <p class="nota">Produto já cadastrado e sem preço informado: a entrada usa o custo médio atual.</p>
    <div class="barra-acao"><button class="btn btn-alerta btn-grande" disabled=${ocupado} onClick=${registrar}>${ocupado ? 'Registrando…' : 'Receber sem pedido'}</button></div>`}
    ${preForn && html`<${PreFornecedor} aoFechar=${(id) => { setPreForn(false); if (id) setForn(id); }} />`}
    ${preProd !== null && html`<${PreProduto} catInicial=${terc ? 'embalagem' : 'outros'} aoFechar=${(r) => { const k = preProd; setPreProd(null); if (r) mudar(k, { produto_id: r.id, unidade: r.unidade }); }} />`}
  </${AreaProtegida}>`;
}

// pré-cadastro do fornecedor: só a razão social (o comprador completa depois)
function PreFornecedor({ aoFechar }) {
  const { api, recarregar } = useApp();
  const [nome, setNome] = useState('');
  const [ocupado, executar] = useAcao();
  async function salvar() {
    if (nome.trim().length < 3) return avisar('Escreva a razão social do fornecedor.', 'erro');
    const id = await executar(() => api.rpc('pre_cadastrar_fornecedor', { p: { nome } }), 'Fornecedor pré-cadastrado. O comprador vai completar o cadastro.');
    if (id) { await recarregar(); aoFechar(id); }
  }
  return html`<${Modal} titulo="Pré-cadastro de fornecedor" aoFechar=${() => aoFechar(null)}
    rodape=${html`<button class="btn btn-sec" onClick=${() => aoFechar(null)}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>Salvar pré-cadastro</button>`}>
    <${Campo} rotulo="Razão social (como está na nota)" obrigatorio><input class="entrada" maxlength="150" value=${nome} onInput=${(e) => setNome(e.target.value)} autoFocus /></${Campo}>
    <p class="nota">O comprador recebe um aviso no sininho para completar CNPJ, contato e condição de pagamento.</p>
  </${Modal}>`;
}

// pré-cadastro do produto: nome curto + unidade + tipo (o comprador completa depois)
const TIPOS_PRE = [['materia_prima', 'Matéria-prima'], ['embalagem', 'Embalagem'], ['escritorio', 'Escritório'], ['limpeza', 'Limpeza'], ['outros', 'Outros']];
function PreProduto({ aoFechar, catInicial = 'outros' }) {
  const { api, recarregar } = useApp();
  const [desc, setDesc] = useState('');
  const [un, setUn] = useState('');
  const [cat, setCat] = useState(catInicial);
  const [ocupado, executar] = useAcao();
  async function salvar() {
    if (desc.trim().length < 3) return avisar('Escreva um nome curto para o produto. Ex.: Caneta azul.', 'erro');
    if (!un) return avisar('Escolha a unidade em que ele está chegando (kg, un, L…).', 'erro');
    const id = await executar(() => api.rpc('pre_cadastrar_produto', { p: { descricao: desc, unidade: un, categoria: cat } }), 'Produto pré-cadastrado. O comprador vai completar o cadastro.');
    if (id) { await recarregar(); aoFechar({ id, unidade: un }); }
  }
  return html`<${Modal} titulo="Pré-cadastro de produto" aoFechar=${() => aoFechar(null)}
    rodape=${html`<button class="btn btn-sec" onClick=${() => aoFechar(null)}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>Salvar pré-cadastro</button>`}>
    <${Campo} rotulo="Nome curto do produto" obrigatorio ajuda="Ex.: Caneta azul, Embalagem hot dog 10 un."><input class="entrada" maxlength="80" value=${desc} onInput=${(e) => setDesc(e.target.value)} autoFocus /></${Campo}>
    <fieldset class="motivos-perda"><legend>Unidade em que está chegando *</legend>
      <div class="chips grandes">${UNIDADES_ESTOQUE.map((u) => html`<button type="button" class=${'chip' + (un === u ? ' ativo' : '')} aria-pressed=${un === u} onClick=${() => setUn(u)}>${u}</button>`)}</div></fieldset>
    <fieldset class="motivos-perda"><legend>Tipo</legend>
      <div class="chips grandes">${TIPOS_PRE.map(([v, t]) => html`<button type="button" class=${'chip' + (cat === v ? ' ativo' : '')} aria-pressed=${cat === v} onClick=${() => setCat(v)}>${t}</button>`)}</div></fieldset>
    <p class="nota">O comprador recebe um aviso no sininho para completar grupo, unidade de compra, estoque mínimo e fornecedor.</p>
  </${Modal}>`;
}
