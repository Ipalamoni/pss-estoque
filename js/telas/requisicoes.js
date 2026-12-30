// =====================================================================
// REQUISIÇÕES (embalagens: o PCP pede em kg/bobinas, o almoxarifado separa e envia)
// + CONSUMO NO SETOR (baixa manual por bobina ou por kg)
// =====================================================================
import { html, useState, useEffect, useApp, Cabecalho, Abas, Tabela, Etiqueta, Modal, Campo, Numero, Escolher, Vazio, Carregando, useAcao, confirmar, avisar, n, useFiltroMudou, Busca } from '../ui.js';
import { num, qu, plural, dataHora, hojeISO, somarDias, operaLocal, pode, SITUACAO_REQ, mensagemErro, contem, CATEGORIAS } from '../util.js';
import { Icone } from '../icones.js';
import { nomeLocal, saldoLocal, localTipo, minutos, tempoTexto, horaDia } from '../producao-util.js';
import { Exportar } from '../exportar.js';
import { pdfSeparacao, imprimirPDF, salvarPDF } from '../export.js';

const COR = { pendente: 'laranja', parcial: 'azul', atendida: 'verde', encerrada: 'cinza', cancelada: 'cinza' };
const inicioDia = (iso) => new Date(iso + 'T00:00:00').toISOString();
// v2.44.1: no cartão, kg sempre com 3 casas (20,450 kg = 20 kg e 450 g); unidade sem casas à toa
const qtdReq = (q, un) => `${num(q, 3, Number(q) && String(un || '').toLowerCase() === 'kg' ? 3 : 0)} ${plural(un, q)}`;
// "20 kg e 450 g" embaixo do número em kg quebrado (para quem lê 20,450 e não tem certeza)
const kgEmGramas = (q, un) => {
  if (String(un || '').toLowerCase() !== 'kg') return '';
  const g = Math.round(Number(q) * 1000); const kg = Math.floor(g / 1000); const resto = g % 1000;
  return resto && kg ? `${kg} kg e ${resto} g` : '';
};
// v2.44.3: almoxarifado e depósito só guardam (não consomem): não aparecem no Consumo no setor
const ARMAZENAGEM = new Set(['almoxarifado', 'deposito']);
const localDeConsumo = (papeis, l) => l.ativo && !ARMAZENAGEM.has(l.tipo) && operaLocal(papeis, l);
const mediaBobina = (s) => (s && s.qtd2 > 0 ? s.disponivel / s.qtd2 : null);

export function TelaRequisicoes() {
  const { dados, papeis, estadoRota, setEstadoRota } = useApp();
  const admin = papeis.includes('admin');
  const meus = new Set(dados.locais.filter((l) => operaLocal(papeis, l)).map((l) => l.id));
  const podePedir = pode(papeis, 'requisicao');
  const podeConsumir = pode(papeis, 'consumo') && dados.locais.some((l) => localDeConsumo(papeis, l));
  const comItens = (r) => ({ ...r, itens: dados.reqItens.filter((i) => i.requisicao_id === r.id) });
  const atender = dados.requisicoes.filter((r) => admin || meus.has(r.origem_id)).map(comItens);
  const minhas = dados.requisicoes.filter((r) => podePedir || meus.has(r.destino_id)).map(comItens);
  const abas = [
    ...(atender.length || !podePedir ? [{ id: 'atender', icone: 'requisicoes', titulo: 'A atender', conta: atender.length, cor: 'amarelo' }] : []),
    ...(podePedir ? [{ id: 'minhas', icone: 'relogio', titulo: 'Pedidas em aberto', conta: minhas.length }] : []),
    ...(podeConsumir ? [{ id: 'consumo', icone: 'saidas', titulo: 'Consumo no setor' }] : []),
    { id: 'historico', icone: 'historico', titulo: 'Histórico' },
  ];
  const [aba, setAba] = useState(abas[0].id);
  const [nova, setNova] = useState(false);
  const [atendendo, setAtendendo] = useState(null);
  const [imprimir, setImprimir] = useState(false);
  useEffect(() => { if (estadoRota?.abrir?.id) { const r = atender.find((x) => x.id === estadoRota.abrir.id); if (r) { setAba('atender'); setAtendendo(r.id); } setEstadoRota(null); } }, []);
  return html`
    <${Cabecalho} titulo="Requisições"  ajuda="O PCP pede o material (ex.: bobinas de embalagem), o almoxarifado separa e envia, o PCP recebe e dá baixa no consumo.">
      ${podePedir && html`<button class="btn btn-pri" onClick=${() => setNova(true)}><${Icone} nome="mais" tam=${16} /> Nova requisição</button>`}
    </${Cabecalho}>
    <${Abas} abas=${abas} ativa=${aba} aoMudar=${setAba} />
    ${aba === 'atender' && (!atender.length ? html`<${Vazio} texto="Nenhuma requisição esperando atendimento." />`
      : html`<div class="req-barra"><button class="btn btn-sec" onClick=${() => setImprimir(true)}><${Icone} nome="imprimir" tam=${16} /> Imprimir para separar</button></div>
        <div class="lista-transf">${atender.map((r) => html`<${CartaoReq} r=${r} key=${r.id} acao=${html`<button class="btn btn-pri btn-grande" onClick=${() => setAtendendo(r.id)}>Separar e enviar</button>`} />`)}</div>`)}
    ${aba === 'minhas' && (!minhas.length ? html`<${Vazio} texto="Nenhuma requisição em aberto. Toque em “Nova requisição” para pedir material." />`
      : html`<div class="lista-transf">${minhas.map((r) => html`<${CartaoReq} r=${r} key=${r.id} />`)}</div>`)}
    ${aba === 'consumo' && html`<${Consumo} />`}
    ${aba === 'historico' && html`<${Historico} />`}
    ${nova && html`<${NovaRequisicao} aoFechar=${() => setNova(false)} />`}
    ${imprimir && html`<${ImprimirSeparar} reqs=${atender} aoFechar=${() => setImprimir(false)} />`}
    ${atendendo && html`<${Atender} r=${atender.find((x) => x.id === atendendo)} aoFechar=${() => setAtendendo(null)} />`}`;
}

// v2.48.3: folha "Requisições para separar" (Carlos imprime e entrega a quem separa; anota à caneta o que pegou).
// Sai só o que FALTA enviar de cada item; todas marcadas, dá para desmarcar.
function ImprimirSeparar({ reqs, aoFechar }) {
  const { dados, usuario } = useApp();
  const abertas = reqs.filter((r) => r.situacao === 'pendente' || r.situacao === 'parcial').sort((a, b) => a.id - b.id);
  const [marcadas, setMarcadas] = useState(() => new Set(abertas.map((r) => r.id)));
  const [gerando, setGerando] = useState(false);
  const nome1 = (id) => (dados.mapa.perfil.get(id)?.nome || '').split(' ')[0];
  const qtdTxt = (q, un) => `${num(q, 3)} ${plural(un, q)}`;
  const montar = (r) => {
    const itens = r.itens.map((i) => {
      const p = dados.mapa.produto.get(i.produto_id); const un = p?.unidade_estoque;
      const ped = Number(i.quantidade); const env = Number(i.atendido) || 0; const falta = ped - env;
      if (falta <= 0.0001) return null;
      return { codigo: p?.codigo || '', descricao: p?.descricao || '', qtd: qtdTxt(falta, un),
        qtd2: !env && Number(i.qtd2) ? `${num(i.qtd2, 0)} ${p?.unidade2 || 'vol.'}` : '',
        sub: env > 0 ? `pedido ${qtdTxt(ped, un)} · já enviado ${qtdTxt(env, un)}` : '' };
    }).filter(Boolean);
    const info = [nome1(r.solicitante_id), dataHora(r.criado_em), `${nomeLocal(dados, r.origem_id)} para ${nomeLocal(dados, r.destino_id)}`,
      `${itens.length} ${itens.length === 1 ? 'item' : 'itens'}`, r.observacao && `Obs.: ${r.observacao}`].filter(Boolean).join(' · ');
    return { id: r.id, info, itens };
  };
  const escolhidas = abertas.filter((r) => marcadas.has(r.id)).map(montar).filter((r) => r.itens.length);
  const alternar = (id) => setMarcadas((m) => { const x = new Set(m); if (x.has(id)) x.delete(id); else x.add(id); return x; });
  async function gerar(tipo) {
    setGerando(true);
    try {
      const origens = [...new Set(abertas.filter((r) => marcadas.has(r.id)).map((r) => nomeLocal(dados, r.origem_id)))].join(', ');
      const doc = await pdfSeparacao({ reqs: escolhidas, titulo: `REQUISIÇÕES PARA SEPARAR${origens ? ' · ' + origens : ''}`,
        impresso: `${dataHora(new Date())} · ${(usuario?.nome || '').split(' ')[0]}` });
      if (tipo === 'pdf') salvarPDF(doc, `requisicoes-para-separar-${hojeISO()}.pdf`); else imprimirPDF(doc);
    } catch (e) { avisar(mensagemErro(e), 'erro'); } finally { setGerando(false); }
  }
  const nItens = escolhidas.reduce((s, r) => s + r.itens.length, 0);
  return html`<${Modal} titulo="Imprimir para separar" aoFechar=${aoFechar} semProtecao
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Fechar</button>
      <button class="btn btn-sec" disabled=${gerando || !nItens} onClick=${() => gerar('pdf')}>Baixar PDF</button>
      <button class="btn btn-pri" disabled=${gerando || !nItens} onClick=${() => gerar('imprimir')}><${Icone} nome="imprimir" tam=${16} /> ${gerando ? 'Preparando…' : 'Imprimir'}</button>`}>
    <p class="nota">Sai uma folha com cada item e um quadro para quem separa anotar a quantidade que pegou. Só vai o que ainda falta enviar.</p>
    <div class="req-imp-topo"><b>${escolhidas.length} ${escolhidas.length === 1 ? 'requisição' : 'requisições'} · ${nItens} ${nItens === 1 ? 'item' : 'itens'}</b>
      <button class="btn-link" onClick=${() => setMarcadas(new Set(marcadas.size === abertas.length ? [] : abertas.map((r) => r.id)))}>${marcadas.size === abertas.length ? 'Desmarcar todas' : 'Marcar todas'}</button></div>
    <div class="req-imp-lista">${abertas.map((r) => html`<label class="check req-imp-item" key=${r.id}>
      <input type="checkbox" checked=${marcadas.has(r.id)} onChange=${() => alternar(r.id)} />
      <span><b>Requisição nº ${r.id}</b> · ${nome1(r.solicitante_id)} · ${horaDia(r.criado_em)} · ${((k) => `${k} ${k === 1 ? 'item' : 'itens'}`)(montar(r).itens.length)}</span></label>`)}</div>
  </${Modal}>`;
}

function CartaoReq({ r, acao }) {
  const { dados, api, papeis, usuario, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const chegando = dados.transferencias.filter((t) => t.requisicao_id === r.id && (t.situacao === 'separada' || t.situacao === 'enviada'));
  // v2.44.4 (banco v2.44): só QUEM PEDIU (ou o administrador) cancela; nunca com separação/envio em andamento.
  // Quem atende (almoxarifado) não cancela: se não puder atender, a requisição fica pendente.
  const podeEncerrar = (papeis.includes('admin') || (usuario?.user_id && usuario.user_id === r.solicitante_id)) && !chegando.length;
  async function encerrar() {
    let motivo = '';
    const parcial = r.itens.some((i) => Number(i.atendido) > 0);
    const ok = await confirmar({ titulo: parcial ? 'Encerrar o que falta' : 'Cancelar a requisição', ok: 'Confirmar', perigo: true, cancelar: 'Voltar',
      mensagem: html`<p>${parcial ? 'O que já foi enviado continua valendo; o restante deixa de ser pedido.' : 'A requisição será cancelada.'}</p>
        <${Campo} rotulo="Motivo" obrigatorio><input class="entrada" onInput=${(e) => { motivo = e.target.value; }} /></${Campo}>` });
    if (ok && (await executar(() => api.rpc('cancelar_requisicao', { p_id: r.id, p_motivo: motivo }), 'Pronto.')) !== null) await recarregar(true);
  }
  return html`<div class=${'transf-cartao s-req-' + r.situacao}>
    <div class="transf-topo"><span class="transf-num">Requisição nº ${r.id}</span><${Etiqueta} cor=${COR[r.situacao]}>${SITUACAO_REQ[r.situacao]}</${Etiqueta}>
      <small class="transf-tempo">pedido <b>${horaDia(r.criado_em)}</b> · ${(dados.mapa.perfil.get(r.solicitante_id)?.nome || '').split(' ')[0]}</small></div>
    <div class="transf-rota"><span>Atende: ${nomeLocal(dados, r.origem_id)}</span><span class="seta">→</span><b>${nomeLocal(dados, r.destino_id)}</b></div>
    <ul class="req-itens">${r.itens.map((i) => {
      const p = dados.mapa.produto.get(i.produto_id); const un = p?.unidade_estoque;
      const ped = Number(i.quantidade); const env = Number(i.atendido); const falta = Math.max(0, ped - env);
      const pct = Math.min(100, (env / ped) * 100);
      const aberta = r.situacao === 'pendente' || r.situacao === 'parcial';
      const disp = saldoLocal(dados, i.produto_id, r.origem_id).disponivel;
      const origem = nomeLocal(dados, r.origem_id);
      // v2.44.2: cor do Enviado = situação (laranja: nada ainda · azul: parte · verde: tudo)
      const tom = falta <= 0.0001 ? 'verde' : env > 0 ? 'azul' : 'laranja';
      return html`<li class=${'req-item t-' + tom}>
        <div class="req-prod"><b>${p?.descricao}</b>${p?.codigo && html`<small>${p.codigo}</small>`}</div>
        <div class="req-numeros">
          <div class="req-num"><small>Pedido</small><b>${qtdReq(ped, un)}</b>${kgEmGramas(ped, un) && html`<span>${kgEmGramas(ped, un)}</span>`}${i.qtd2 ? html`<span>${num(i.qtd2, 0)} ${p?.unidade2 || 'vol.'}</span>` : ''}</div>
          <div class="req-num enviado"><small>Enviado</small><b>${qtdReq(env, un)}</b>${aberta && env > 0 && falta > 0.0001 ? html`<span>faltam ${qtdReq(falta, un)}</span>` : ''}</div>
        </div>
        <div class="barra-fina"><i style=${`width:${pct}%`}></i></div>
        ${falta <= 0.0001 ? html`<p class="req-situ verde"><${Icone} nome="check" tam=${15} /> Enviado tudo</p>`
          : aberta && env <= 0 ? html`<p class="req-situ"><${Icone} nome="relogio" tam=${15} /> Aguardando o almoxarifado enviar</p>`
          : aberta ? html`<p class="req-situ azul"><${Icone} nome="caminhao" tam=${15} /> Enviado em parte</p>` : ''}
        ${aberta && falta > 0.0001 && (disp <= 0
          ? html`<p class="req-estoque laranja"><${Icone} nome="aviso" tam=${15} /> Sem estoque no ${origem}</p>`
          : disp < falta - 0.0001
            ? html`<p class="req-estoque laranja"><${Icone} nome="aviso" tam=${15} /> No ${origem} só tem ${qtdReq(disp, un)}</p>`
            : html`<p class="req-estoque">No ${origem}: <b>${qtdReq(disp, un)}</b></p>`)}
      </li>`; })}</ul>
    ${r.observacao && html`<p class="nota">${r.observacao}</p>`}
    ${chegando.length > 0 && html`<p class="nota azul"><${Icone} nome="caminhao" tam=${14} /> ${chegando.map((t) => `nº ${t.id} ${t.situacao === 'enviada' ? `enviada ${horaDia(t.enviado_em)}` : `separada ${horaDia(t.separado_em)}`}`).join(' · ')}</p>`}
    <div class="transf-acoes">${acao}${podeEncerrar && html`<button class="btn btn-perigo-sec" disabled=${ocupado} onClick=${encerrar}>${r.itens.some((i) => Number(i.atendido) > 0) ? 'Encerrar o que falta' : 'Cancelar'}</button>`}</div>
  </div>`;
}

function NovaRequisicao({ aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const almox = localTipo(dados, 'almoxarifado');
  const pcp = localTipo(dados, 'pcp');
  const [org, setOrg] = useState(almox?.id || null);
  const [dst, setDst] = useState(pcp?.id || null);
  const [linhas, setLinhas] = useState([{ k: 1, produto_id: null, q: '', q2: '' }]);
  const [obs, setObs] = useState('');
  const [ocupado, executar] = useAcao();
  // v2.42 (R20): por enquanto a requisição é só de embalagem (parâmetro requisicao_categorias; o banco também confere)
  const cats = String(dados.params.requisicao_categorias || 'embalagem').split(',').map((x) => x.trim()).filter(Boolean);
  const prods = dados.produtos.filter((p) => p.ativo && p.controla_estoque && p.baixa_requisicao && cats.includes(p.categoria));
  const nomesCats = cats.map((c) => (CATEGORIAS[c] || c).toLowerCase()).join(' e ');   // v2.49.2: o texto segue o parâmetro
  const mudar = (k, ch) => setLinhas((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  async function salvar() {
    const itens = linhas.filter((l) => l.produto_id && n(l.q) > 0).map((l) => ({ produto_id: l.produto_id, quantidade: n(l.q), qtd2: l.q2 === '' ? null : n(l.q2) }));
    if (!itens.length) return avisar('Informe pelo menos um item com quantidade.', 'erro');
    if (await executar(() => api.rpc('criar_requisicao', { p: { origem_id: org, destino_id: dst, itens, observacao: obs || null } }), 'Requisição enviada ao almoxarifado.')) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo="Nova requisição" aoFechar=${aoFechar} largo
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>Enviar requisição</button>`}>
    <div class="grade">
      <${Campo} rotulo="Quem atende"><select class="entrada" value=${org} onChange=${(e) => setOrg(Number(e.target.value))}>${dados.locais.filter((l) => l.ativo).map((l) => html`<option value=${l.id}>${nomeLocal(dados, l.id)}</option>`)}</select></${Campo}>
      <${Campo} rotulo="Entregar em"><select class="entrada" value=${dst} onChange=${(e) => setDst(Number(e.target.value))}>${dados.locais.filter((l) => l.ativo && l.id !== org).map((l) => html`<option value=${l.id}>${nomeLocal(dados, l.id)}</option>`)}</select></${Campo}>
    </div>
    ${!prods.length && html`<p class="aviso-amarelo">Nenhum produto (${nomesCats}) está marcado como “Por requisição / consumo no setor”. Ajuste no cadastro do produto.</p>`}
    <p class="nota">Pode pedir <b>${nomesCats}</b>. Só aparecem os produtos marcados no cadastro como “Por requisição / consumo no setor”.</p>
    <div class="linhas-itens">${linhas.map((l) => { const p = dados.mapa.produto.get(l.produto_id); const s = p ? saldoLocal(dados, p.id, org) : null;
      return html`<div class="linha-item linha-transf" key=${l.k}>
        <${Escolher} itens=${prods} valor=${l.produto_id} aoMudar=${(id) => mudar(l.k, { produto_id: id })} rotuloDe=${(x) => `${x.codigo} · ${x.descricao}`}
          detalheDe=${(x) => `no ${nomeLocal(dados, org)}: ${qu(saldoLocal(dados, x.id, org).disponivel, x.unidade_estoque)}`} />
        <div class="qtd-un"><${Numero} valor=${l.q} aoMudar=${(v) => mudar(l.k, { q: v })} placeholder=${p ? p.unidade_estoque : 'qtd'} />
          ${p?.unidade2 && html`<${Numero} valor=${l.q2} aoMudar=${(v) => mudar(l.k, { q2: v })} placeholder=${`${p.unidade2}s (opcional)`} />`}</div>
        <button class="btn-icone" onClick=${() => setLinhas((x) => x.filter((y) => y.k !== l.k))}>✕</button>
        ${s && html`<small class="larga">no ${nomeLocal(dados, org)}: ${qu(s.disponivel, p.unidade_estoque)}${p.unidade2 && s.qtd2 ? ` · ${num(s.qtd2, 0)} ${p.unidade2}s` : ''}</small>`}</div>`; })}</div>
    <button class="btn btn-sec btn-peq" onClick=${() => setLinhas((x) => [...x, { k: Math.random(), produto_id: null, q: '', q2: '' }])}>+ Item</button>
    <${Campo} rotulo="Observação"><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} placeholder="ex.: para a produção de amanhã" /></${Campo}>
  </${Modal}>`;
}

function Atender({ r, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [vals, setVals] = useState(() => Object.fromEntries((r?.itens || []).map((i) => {
    const falta = Math.max(0, Number(i.quantidade) - Number(i.atendido));
    return [i.id, { marcado: falta > 0, q: falta > 0 ? String(Number(falta.toFixed(3))).replace('.', ',') : '', q2: '' }];
  })));
  const [enviar, setEnviar] = useState(true);
  const [obs, setObs] = useState('');
  const [ocupado, executar] = useAcao();
  if (!r) return null;
  const mudar = (id, ch) => setVals((v) => ({ ...v, [id]: { ...v[id], ...ch } }));
  async function ok() {
    const itens = r.itens.filter((i) => vals[i.id].marcado && n(vals[i.id].q) > 0).map((i) => ({ produto_id: i.produto_id, quantidade: n(vals[i.id].q),
      unidade: dados.mapa.produto.get(i.produto_id).unidade_estoque, qtd2: vals[i.id].q2 === '' ? null : n(vals[i.id].q2), requisicao_item_id: i.id }));
    if (!itens.length) return avisar('Marque pelo menos um item e informe a quantidade separada.', 'erro');
    const falta = itens.find((it) => { const p = dados.mapa.produto.get(it.produto_id); return p.unidade2 && it.qtd2 == null; });
    if (falta) return avisar(`Informe quantas ${dados.mapa.produto.get(falta.produto_id).unidade2}s de ${dados.mapa.produto.get(falta.produto_id).descricao} foram separadas.`, 'erro');
    // v2.44.5/2.44.6 (pedido do dono): MAIS DO QUE TEM no estoque NÃO trava, mas pede confirmação (pode ser erro de
    // digitação ou de inventário; se ficar negativo, o acerto é por inventário). Mais do que foi PEDIDO é normal (bobina
    // não é padronizada: pediu 20 kg, vai a bobina inteira de 21 ou 19 kg) e não avisa nada.
    const origem = nomeLocal(dados, r.origem_id);
    const conferir = itens.flatMap((it) => {
      const p = dados.mapa.produto.get(it.produto_id); const un = p.unidade_estoque;       const tem = saldoLocal(dados, it.produto_id, r.origem_id).disponivel;
      return it.quantidade > tem + 0.0001 ? [html`<li><b>${p.descricao}</b>: vai enviar <b>${qtdReq(it.quantidade, un)}</b> e o ${origem} tem <b>${qtdReq(tem, un)}</b> no sistema.</li>`] : [];
    });
    if (conferir.length && !(await confirmar({ titulo: 'Confira antes de enviar', ok: 'Sim, contei certo', cancelar: 'Voltar e corrigir',
      mensagem: html`<p>Você está enviando mais do que tem no estoque:</p><ul class="lista-conferir">${conferir}</ul>
        <p><b>É isso mesmo? Você contou certo?</b></p><p class="nota">Se o estoque ficar negativo, o acerto é feito depois pelo inventário.</p>` }))) return;
    if (await executar(() => api.rpc('criar_transferencia', { p: { origem_id: r.origem_id, destino_id: r.destino_id, requisicao_id: r.id, itens, enviar, observacao: obs || r.observacao || null } }),
      enviar ? 'Separado e enviado. O PCP precisa receber.' : 'Separado. Envie quando sair.')) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo=${`Atender requisição nº ${r.id}`} aoFechar=${aoFechar} largo
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri btn-grande" disabled=${ocupado} onClick=${ok}>${enviar ? 'Separar e enviar' : 'Separar'}</button>`}>
    <p>Marque o que vai mandar. Se mandar menos ou mais do que foi pedido (ex.: bobina com peso fechado), a requisição fica <b>atendida</b> do mesmo jeito; o Histórico mostra o pedido e o enviado. Para bobinas, pese e conte: o sistema guarda o peso médio.</p>
    <div class="lista-conferencia">${r.itens.map((i) => { const p = dados.mapa.produto.get(i.produto_id); const v = vals[i.id]; const s = saldoLocal(dados, i.produto_id, r.origem_id);
      const falta = Math.max(0, Number(i.quantidade) - Number(i.atendido)); const m = mediaBobina(s);
      return html`<div class=${'conf-item ' + (v.marcado ? 'ok' : 'off')}>
        <label class="conf-cab check"><input type="checkbox" checked=${v.marcado} onChange=${(e) => mudar(i.id, { marcado: e.target.checked })} />
          <b>${p?.descricao}</b><span class="conf-info">pediu ${qu(i.quantidade, p?.unidade_estoque)}${i.qtd2 ? ` (${num(i.qtd2, 0)} ${p?.unidade2})` : ''} · já foi ${qu(i.atendido, p?.unidade_estoque)} · falta ${qu(falta, p?.unidade_estoque)}</span></label>
        ${v.marcado && html`<div class="conf-entrada"><span>Separado</span><${Numero} valor=${v.q} aoMudar=${(x) => mudar(i.id, { q: x })} /><span>${p?.unidade_estoque}</span>
          ${p?.unidade2 && html`<${Numero} valor=${v.q2} aoMudar=${(x) => mudar(i.id, { q2: x })} placeholder="qtd" /><span>${p.unidade2}s</span>`}</div>
          ${n(v.q) > 0 && html`<small class="conf-entendido">Vai enviar: <b>${qtdReq(n(v.q), p?.unidade_estoque)}</b>${kgEmGramas(n(v.q), p?.unidade_estoque) ? ` (${kgEmGramas(n(v.q), p?.unidade_estoque)})` : ''}</small>`}
          <small class=${s.disponivel < (n(v.q) || 0) ? 'texto-vermelho' : 'texto-cinza'}>${s.disponivel < (n(v.q) || 0) ? html`<${Icone} nome="aviso" tam=${13} /> ` : ''}Aqui tem ${qu(s.disponivel, p?.unidade_estoque)}${p?.unidade2 && s.qtd2 ? ` em ${num(s.qtd2, 0)} ${p.unidade2}s${m ? ` (média ${num(m, 2)} ${p.unidade_estoque} cada)` : ''}` : ''}</small>`}
      </div>`; })}</div>
    <label class="check destaque"><input type="checkbox" checked=${enviar} onChange=${(e) => setEnviar(e.target.checked)} /> Já sair agora (separar e enviar juntos)</label>
    <${Campo} rotulo="Observação"><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} /></${Campo}>
  </${Modal}>`;
}

function Consumo() {
  const { dados, papeis, api, recarregar } = useApp();
  const locais = dados.locais.filter((l) => localDeConsumo(papeis, l));
  const pcp = localTipo(dados, 'pcp');
  const [loc, setLoc] = useState(locais.find((l) => l.id === pcp?.id)?.id || locais[0]?.id || null);
  const [vals, setVals] = useState({});
  const [modo, setModo] = useState({});
  const [obs, setObs] = useState('');
  const [busca, setBusca] = useState('');
  const [ocupado, executar] = useAcao();
  const prods = dados.produtos.filter((p) => p.ativo && p.controla_estoque && p.baixa_requisicao).map((p) => ({ p, s: saldoLocal(dados, p.id, loc) })).filter((x) => x.s.disponivel > 0.0001 || x.s.qtd2 > 0);
  // v2.48.2 (dono, 23/12): com muitos itens, as matérias-primas ficavam no fim da lista. Busca + grupos por tipo
  // (matéria-prima primeiro, depois embalagem e o resto), cada grupo em ordem alfabética. A busca só esconde: o que já
  // foi digitado em outro item continua valendo na baixa.
  const ORDEM_CAT = ['materia_prima', 'embalagem'];
  const posCat = (c) => { const i = ORDEM_CAT.indexOf(c); return i < 0 ? 9 : i; };
  const vistos = prods.filter(({ p }) => contem(`${p.descricao} ${p.codigo || ''}`, busca))
    .sort((a, b) => posCat(a.p.categoria) - posCat(b.p.categoria) || String(a.p.categoria).localeCompare(String(b.p.categoria)) || String(a.p.descricao).localeCompare(String(b.p.descricao), 'pt-BR'));
  const grupos = [];
  vistos.forEach((x) => { const g = grupos[grupos.length - 1]; if (g && g.cat === x.p.categoria) g.itens.push(x); else grupos.push({ cat: x.p.categoria, itens: [x] }); });
  const preenchidos = prods.filter(({ p }) => n(vals[p.id]) > 0).length;
  async function baixar() {
    const itens = prods.filter(({ p }) => n(vals[p.id]) > 0).map(({ p }) => ((modo[p.id] || (p.unidade2 ? 'vol' : 'qtd')) === 'vol'
      ? { produto_id: p.id, qtd2: n(vals[p.id]) } : { produto_id: p.id, quantidade: n(vals[p.id]), unidade: p.unidade_estoque }));
    if (!itens.length) return avisar('Informe quanto foi consumido.', 'erro');
    if (await executar(() => api.rpc('registrar_consumo', { p: { local_id: loc, itens, observacao: obs || null } }), 'Consumo baixado.')) { setVals({}); setObs(''); await recarregar(true); }
  }
  if (!locais.length) return html`<${Vazio} texto="Você não trabalha em nenhum local de consumo." />`;
  return html`<div class="cartao-bloco">
    <div class="filtros"><span>Local:</span><select class="entrada" value=${loc} onChange=${(e) => { setLoc(Number(e.target.value)); setVals({}); }}>${locais.map((l) => html`<option value=${l.id}>${nomeLocal(dados, l.id)}</option>`)}</select></div>
    ${!prods.length ? html`<${Vazio} texto="Nada para consumir neste local. O material chega por requisição/transferência." />`
      : html`<div class="filtros"><${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Buscar produto (nome ou código)" /><span class="nota">${prods.length} ${prods.length === 1 ? 'item' : 'itens'} neste local${preenchidos ? ` · ${preenchidos} com quantidade` : ''}</span></div>
      ${!vistos.length && html`<${Vazio} texto="Nenhum produto com esse nome neste local." />`}
      ${grupos.map((g) => html`<h3 class="consumo-grupo" key=${'g' + g.cat}>${CATEGORIAS[g.cat] || 'Outros'} <small>${g.itens.length}</small></h3><div class="lista-consumo">${g.itens.map(({ p, s }) => { const md = modo[p.id] || (p.unidade2 ? 'vol' : 'qtd'); const m = mediaBobina(s); const v = n(vals[p.id]) || 0;
        const kg = md === 'vol' ? (m ? Math.min(s.disponivel, v * m) : 0) : v;
        return html`<div class="consumo-item" key=${p.id}>
          <div class="consumo-info"><b>${p.descricao}</b><small>tem ${qu(s.disponivel, p.unidade_estoque)}${p.unidade2 ? ` · ${num(s.qtd2, 0)} ${p.unidade2}s${m ? ` · média ${num(m, 2)} ${p.unidade_estoque}` : ''}` : ''}</small></div>
          ${p.unidade2 && html`<div class="seg"><button class=${md === 'vol' ? 'ativo' : ''} onClick=${() => setModo({ ...modo, [p.id]: 'vol' })}>${p.unidade2}s</button><button class=${md === 'qtd' ? 'ativo' : ''} onClick=${() => setModo({ ...modo, [p.id]: 'qtd' })}>${p.unidade_estoque}</button></div>`}
          <div class="passo"><button class="btn-passo" onClick=${() => setVals({ ...vals, [p.id]: String(Math.max(0, v - 1)) })}>−</button>
            <${Numero} valor=${vals[p.id] || ''} aoMudar=${(x) => setVals({ ...vals, [p.id]: x })} placeholder="0" />
            <button class="btn-passo" onClick=${() => setVals({ ...vals, [p.id]: String(v + 1) })}>+</button></div>
          ${v > 0 && md === 'vol' && html`<small class="texto-azul">≈ ${qu(kg, p.unidade_estoque)} pela média</small>`}
        </div>`; })}</div>`)}
        <${Campo} rotulo="Observação (opcional)"><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} /></${Campo}>
        <button class="btn btn-pri btn-grande" disabled=${ocupado} onClick=${baixar}>Baixar consumo</button>`}
  </div>`;
}

function Historico() {
  const { dados, api } = useApp();
  const [de, setDe] = useState(somarDias(hojeISO(), -30));
  const [ate, setAte] = useState(hojeISO());
  const [busca, setBusca] = useState('');
  const [r, setR] = useState(null);
  const mudou = useFiltroMudou([de, ate]);
  useEffect(() => {
    let vivo = true; if (mudou()) setR(null);
    api.listar('requisicoes', { campoData: 'criado_em', desde: inicioDia(de), ate: inicioDia(somarDias(ate, 1)), ordem: ['id', 'desc'] })
      .then(async (rs) => { const its = rs.length ? await api.listar('requisicao_itens', { em: { requisicao_id: rs.map((x) => x.id) } }) : []; if (vivo) setR({ rs, its }); })
      .catch((e) => { avisar(mensagemErro(e), 'erro'); if (vivo) setR({ rs: [], its: [] }); });
    return () => { vivo = false; };
  }, [de, ate, dados.carregadoEm]);
  if (!r) return html`<${Carregando} />`;
  // v2.46: pedido × enviado × recebido (a diferença fica só como informação; a requisição continua atendida)
  const texto = (x) => x.itens.map((i) => { const p = dados.mapa.produto.get(i.produto_id); const un = p?.unidade_estoque;
    const rec = i.recebido == null ? null : Number(i.recebido); const faltou = rec == null ? 0 : Number(i.atendido) - rec;
    return `${p?.descricao}: pedido ${qtdReq(i.quantidade, un)} · enviado ${qtdReq(i.atendido, un)}${rec != null ? ` · recebido ${qtdReq(rec, un)}` : ''}${faltou > 0.0001 ? ` (não chegou ${qtdReq(faltou, un)}, voltou ao estoque)` : ''}`; }).join(' · ');
  // v2.52: atendida com menos do que o pedido em algum item = "Atendida (parcial)" (fica junto com as atendidas)
  const rotulo = (x) => (x.situacao === 'atendida' && x.itens.some((i) => Number(i.atendido) < Number(i.quantidade) - 0.0005) ? 'Atendida (parcial)' : SITUACAO_REQ[x.situacao]);
  const linhas = r.rs.map((x) => ({ ...x, itens: r.its.filter((i) => i.requisicao_id === x.id) })).filter((x) => contem(`${x.id} ${rotulo(x)} ${texto(x)} ${x.observacao || ''}`, busca));
  return html`<div class="filtros filtros-com-acoes"><label class="campo-inline">De <input class="entrada" type="date" value=${de} onChange=${(e) => setDe(e.target.value)} /></label> <label class="campo-inline">até <input class="entrada" type="date" value=${ate} onChange=${(e) => setAte(e.target.value)} /></label>
      <div class="busca"><input class="entrada busca" type="search" aria-label="Buscar" placeholder="Buscar" value=${busca} onInput=${(e) => setBusca(e.target.value)} /></div>
      <div class="filtros-acoes"><${Exportar} titulo="Relatório de requisições" filtros=${`${de} a ${ate}`} arquivo="requisicoes" linhas=${linhas} colunas=${[
        { titulo: 'Nº', valor: (x) => x.id }, { titulo: 'Data', valor: (x) => dataHora(x.criado_em) }, { titulo: 'Situação', valor: rotulo },
        { titulo: 'Pediu', valor: (x) => dados.mapa.perfil.get(x.solicitante_id)?.nome || '' }, { titulo: 'Atende', valor: (x) => nomeLocal(dados, x.origem_id) },
        { titulo: 'Para', valor: (x) => nomeLocal(dados, x.destino_id) }, { titulo: 'Itens (pedido · enviado · recebido)', valor: texto, largura: 70 }, { titulo: 'Motivo encerramento', valor: (x) => x.encerrada_motivo || '' }]} /></div></div>
    <${Tabela} linhas=${linhas} vazio="Nenhuma requisição no período." colunas=${[
      { chave: 'id', titulo: 'Nº', num: true }, { chave: 'criado_em', titulo: 'Data', render: (x) => dataHora(x.criado_em) },
      { chave: 'sit', titulo: 'Situação', valor: rotulo, render: (x) => html`<${Etiqueta} cor=${COR[x.situacao]}>${rotulo(x)}</${Etiqueta}>` },
      { chave: 'quem', titulo: 'Pediu', render: (x) => dados.mapa.perfil.get(x.solicitante_id)?.nome || '' },
      { chave: 'it', titulo: 'Itens', render: (x) => html`<small>${texto(x)}</small>` },
    ]} />`;
}
