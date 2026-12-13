// =====================================================================
// misturas.js — v2.43 (decisão 001 do chat, 13/12/2026)
// Baldes de mistura ("lotes"): faixas de data, cards, passo − / + e os POP-UPS de confirmação
// (usar do estoque, enviar, remarcar, cancelar envio, receber devolução, devolver da masseira, descartar o balde,
// perder a massa) e os ALERTAS da produção para a engenharia.
// Paleta (cada cor um só significado): AMARELO = olhe aqui · AZUL = toque aqui · VERMELHO = cuidado ·
// VERDE = hoje / concluído · CINZA = secundário. Exceção: "Sim, devolver N baldes" é amarelo.
// Quem protege é o banco (funções v2.43); a tela só mostra e pergunta.
// =====================================================================
import { html, useState, useEffect, useApp, Modal, useAcao, avisar } from './ui.js';
import { num, hojeISO, somarDias, mensagemErro } from './util.js';
import { Icone } from './icones.js';

const DIAS = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];
export const diaSem = (iso) => DIAS[new Date(iso + 'T12:00:00').getDay()];
export const ddmm = (iso) => (iso ? `${String(iso).slice(8, 10)}/${String(iso).slice(5, 7)}` : '');
export const nq = (q) => num(q, Number(q) % 1 ? 1 : 0);
export const baldes = (q) => `${nq(q)} ${Math.abs(Math.abs(Number(q)) - 1) < 0.00005 ? 'balde' : 'baldes'}`;
export const hora = (ts) => (ts ? new Date(ts).toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' }) : '');
const somar = (l, c = 'quantidade') => l.reduce((s, x) => s + Number(x[c] || 0), 0);

// "hoje, domingo 13/12" · "amanhã, segunda 14/12" · "terça 15/12"
export function diaTexto(iso) {
  const h = hojeISO();
  if (iso === h) return `hoje, ${diaSem(iso)} ${ddmm(iso)}`;
  if (iso === somarDias(h, 1)) return `amanhã, ${diaSem(iso)} ${ddmm(iso)}`;
  if (iso === somarDias(h, -1)) return `ontem, ${diaSem(iso)} ${ddmm(iso)}`;
  return `${diaSem(iso)} ${ddmm(iso)}`;
}
// texto curto do botão: "Enviar agora" · "Enviar p/ amanhã" · "Enviar p/ segunda"
export const paraQuando = (iso) => (iso === hojeISO() ? 'hoje' : iso === somarDias(hojeISO(), 1) ? 'amanhã' : diaSem(iso));
// "há 2 dias" a partir de um horário
export function haQuanto(ts) {
  const d = Math.round((new Date(hojeISO() + 'T12:00:00') - new Date(new Date(ts).toISOString().slice(0, 10) + 'T12:00:00')) / 864e5);
  return d <= 0 ? 'hoje' : d === 1 ? 'ontem' : `há ${d} dias`;
}
// faixa (cor + título) de um grupo por data de produção
export function faixaDaData(iso) {
  const h = hojeISO();
  if (!iso) return { cor: 'cinza', titulo: 'Sem programação' };
  if (iso < h) return { cor: 'vermelho', titulo: `Dia que já passou · ${diaSem(iso)} ${ddmm(iso)}` };
  if (iso === h) return { cor: 'verde', titulo: `Produção de hoje · ${diaSem(iso)} ${ddmm(iso)}` };
  if (iso === somarDias(h, 1)) return { cor: 'amarelo', titulo: `Produção de amanhã · ${diaSem(iso)} ${ddmm(iso)}` };
  return { cor: 'amarelo', titulo: `Produção de ${diaSem(iso)} · ${ddmm(iso)}` };
}

// ------------------------------ peças visuais ------------------------------
export function FaixaGrupo({ cor, titulo, icone, qtd, children }) {
  return html`<h3 class=${'faixa-grupo fg-' + cor}>${icone && html`<${Icone} nome=${icone} tam=${20} />`}<span>${titulo}</span>
    ${qtd !== undefined && html`<span class="fg-qtd">${qtd}</span>`}${children}</h3>`;
}
// card com barra lateral grossa na cor do grupo; ações à direita (no celular, embaixo e com largura total)
export function CardMistura({ cor = 'cinza', titulo, etiquetas, children, acoes, destaque }) {
  return html`<div class=${'cm cm-' + cor + (destaque ? ' cm-destaque' : '')}>
    <div class="cm-info"><b class="cm-titulo">${titulo}</b>${etiquetas && html`<span class="cm-etiquetas">${etiquetas}</span>`}${children}</div>
    ${acoes && html`<div class="cm-acoes">${acoes}</div>`}
  </div>`;
}
export const Selo = ({ cor, children }) => html`<span class=${'selo selo-' + cor}>${children}</span>`;
export const Marca = ({ cor, icone, children }) => html`<span class=${'marca-m mm-' + cor}>${icone && html`<${Icone} nome=${icone} tam=${15} />`}${children}</span>`;
export function Numeros({ itens }) {
  return html`<div class="cm-nums">${itens.filter(Boolean).map(([r, v, forte]) => html`<span key=${r} class=${forte ? 'forte' : ''}><small>${r}</small><b>${v}</b></span>`)}</div>`;
}

// passo − / + com o número grande (28px) na cor do aviso
export function Passo({ valor, aoMudar, max, min = 1, cor = 'amarelo', rotulo }) {
  const v = Number(valor) || 0;
  const minimo = Math.min(min, max);
  const ajustar = (x) => aoMudar(Math.round(Math.max(minimo, Math.min(max, x)) * 10) / 10);
  return html`<div class=${'passo passo-' + cor} role="group" aria-label=${rotulo || 'Quantidade'}>
    <button type="button" class="passo-btn" aria-label="Menos 1" disabled=${v <= minimo + 0.00001} onClick=${() => ajustar(v % 1 ? Math.floor(v) : v - 1)}>−</button>
    <span class="passo-num" aria-live="polite">${nq(v)}</span>
    <button type="button" class="passo-btn" aria-label="Mais 1" disabled=${v >= max - 0.00001} onClick=${() => ajustar(v % 1 ? Math.ceil(v) : v + 1)}>+</button>
  </div>`;
}

// motivos em botões grandes (escolher um); "outro" abre o texto obrigatório
// quem escolhe "Outro motivo" já vê o campo (no celular ele ficava escondido atrás dos botões)
const mostrarCampo = (el) => { if (el && !el.dataset.visto) { el.dataset.visto = '1'; setTimeout(() => { el.scrollIntoView({ block: 'center', behavior: 'smooth' }); el.focus({ preventScroll: true }); }, 60); } };
export function Motivos({ opcoes, valor, aoMudar, texto, aoTexto, erro, legenda, cor = 'amarelo' }) {
  return html`<fieldset class="pop-motivos"><legend class=${'pop-pergunta pp-' + cor}>${legenda}</legend>
    <div class="pm-grade">${opcoes.map(([cod, rot]) => html`<button type="button" key=${cod} class=${'pm-op' + (valor === cod ? ' ativo' : '')} aria-pressed=${valor === cod}
      onClick=${() => aoMudar(cod)}>${valor === cod && html`<${Icone} nome="finalizar" tam=${18} />`}${rot}</button>`)}</div>
    ${valor === 'outro' && html`<label class="campo"><span class="campo-rotulo">Escreva o motivo</span>
      <textarea class="entrada" rows="2" maxlength="300" value=${texto} ref=${mostrarCampo} onInput=${(e) => aoTexto(e.target.value)} /></label>`}
    ${erro && html`<p class="erro-campo" role="alert"><${Icone} nome="aviso" tam=${16} /> ${erro}</p>`}
  </fieldset>`;
}

// pop-up grande de confirmação: ícone + título na cor do significado; botões de 52px
function Pop({ titulo, corTitulo = 'amarelo', icone = 'aviso', corIcone, aoFechar, children, botoes }) {
  return html`<${Modal} semProtecao titulo=${titulo} aoFechar=${aoFechar}
    icone=${html`<span class=${'pop-ico pi-' + (corIcone || corTitulo)}><${Icone} nome=${icone} tam=${22} /></span>`}
    rodape=${html`<div class="pop-botoes">${botoes}</div>`}>
    <div class=${'pop pop-t-' + corTitulo}>${children}</div>
  </${Modal}>`;
}
const BotaoVoltar = ({ aoFechar, texto = 'Não, voltar' }) => html`<button type="button" class="btn btn-pop btn-cinza" onClick=${aoFechar}>${texto}</button>`;
const operadorDe = (op) => (op ? { operador_id: op.id, pin: op.pin } : {});

// ------------------------------ 6) USAR do estoque ------------------------------
// lotesSem: baldes "Sem programação" desta massa (bons); pg: a programação; info: { programado, pesado, doEstoque }
export function ModalUsar({ pg, nome, lotesSem, info, operador, aoFechar, aoDescartar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const disp = somar(lotesSem);
  const falta = Math.max(Number(info.programado) - Number(info.pesado), 0);
  const max = Math.min(disp, falta);
  const [q, setQ] = useState(max);
  const [outros, setOutros] = useState('bons');
  const resto = Math.round((disp - q) * 10) / 10;
  const datas = [...new Set(lotesSem.map((l) => ddmm(String(l.pesado_em).slice(0, 10))))];
  const troca = lotesSem.some((l) => l.troca_ingrediente);
  async function ok() {
    const r = await executar(() => api.rpc('usar_mistura', { p: { programacao_id: pg.id, quantidade: q, ...operadorDe(operador) } }),
      `${baldes(q)} de ${nome} ligados a esta programação (do estoque). Estão na aba "Na pesagem" para enviar.`);
    if (r === null) return;
    await recarregar(true);
    aoFechar();
    if (resto > 0.00005 && q < max - 0.00005 && outros === 'descartar' && aoDescartar) aoDescartar(resto);
  }
  return html`<${Pop} titulo="Usar massa já pesada?" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} texto="Cancelar" />
      <button type="button" class="btn btn-pop btn-azul" disabled=${ocupado || !(q > 0)} onClick=${ok}><${Icone} nome="balde" tam=${20} /> Usar ${baldes(q)}</button>`}>
    <p class="pop-texto">Há <b>${baldes(disp)}</b> de <b>${nome}</b> sem programação, ${Number(disp) === 1 ? 'pesado' : 'pesados'} em ${datas.join(', ')}. Confira os baldes antes de confirmar.</p>
    ${troca && html`<p class="pop-aviso-amarelo"><${Icone} nome="aviso" tam=${18} /> Atenção: há balde pesado com troca de ingrediente.</p>`}
    <p class="pop-pergunta pp-amarelo">Quantos baldes estão bons para usar?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${max} rotulo="Baldes para usar" />
    <div class="pop-conta" role="status">
      <span><small>Programado</small><b>${nq(info.programado)}</b></span>
      <span><small>Do estoque</small><b>${nq(Number(info.doEstoque || 0) + q)}</b></span>
      <span><small>Falta pesar</small><b>${nq(Math.max(falta - q, 0))}</b></span>
    </div>
    ${q < max - 0.00005 && resto > 0.00005 && html`<fieldset class="pop-motivos"><legend class="pop-pergunta pp-amarelo">${Number(resto) === 1 ? 'E o outro balde?' : `E os outros ${baldes(resto)}?`}</legend>
      <div class="pm-grade">
        <button type="button" class=${'pm-op' + (outros === 'bons' ? ' ativo' : '')} aria-pressed=${outros === 'bons'} onClick=${() => setOutros('bons')}>${Number(resto) === 1 ? 'Está bom, continua sem programação' : 'Estão bons, continuam sem programação'}</button>
        <button type="button" class=${'pm-op pm-perigo' + (outros === 'descartar' ? ' ativo' : '')} aria-pressed=${outros === 'descartar'} onClick=${() => setOutros('descartar')}>${Number(resto) === 1 ? 'Está com problema, quero descartar' : 'Estão com problema, quero descartar'}</button>
      </div></fieldset>`}
  </${Pop}>`;
}

// ------------------------------ 4) ENVIAR (hoje = na hora; data futura = agendado) ------------------------------
export function ModalEnviar({ lotes, nome, data, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const total = somar(lotes);
  const [q, setQ] = useState(total);
  const hoje = data === hojeISO();
  async function ok() {
    const r = await executar(() => api.rpc('enviar_mistura', { p: { lotes: lotes.map((l) => l.id), quantidade: q, ...operadorDe(operador) } }),
      hoje ? `${baldes(q)} enviados para as masseiras.` : `${baldes(q)} agendados: os padeiros recebem a partir das 00:00 de ${diaTexto(data)}.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo=${hoje ? 'Enviar para as masseiras?' : 'Agendar o envio?'} icone="caminhao" corIcone="azul" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-azul" disabled=${ocupado || !(q > 0)} onClick=${ok}><${Icone} nome="caminhao" tam=${20} />
        ${hoje ? `Enviar ${baldes(q)} agora` : `Agendar ${baldes(q)} p/ ${paraQuando(data)}`}</button>`}>
    <p class="pop-texto"><b>${nome}</b> · produção de <b>${diaTexto(data)}</b>.</p>
    ${hoje ? html`<p class="pop-dica"><${Icone} nome="caminhao" tam=${18} /><span>Os baldes saem agora da pesagem e aparecem no tablet das masseiras para receber.</span></p>`
      : html`<p class="pop-dica"><${Icone} nome="calendario" tam=${18} /><span>Os baldes ficam guardados e só aparecem para os padeiros a partir das <b>00:00 de ${diaTexto(data)}</b>.</span></p>`}
    <p class="pop-pergunta pp-amarelo">Quantos baldes vão?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${total} rotulo="Baldes para enviar" />
    ${q < total - 0.00005 && html`<p class="nota">Os outros ${baldes(total - q)} continuam aqui na pesagem, para outro envio.</p>`}
  </${Pop}>`;
}

// ------------------------------ 5) REMARCAR / ANTECIPAR ------------------------------
// destinos: programações ativas da MESMA massa em outro dia (de hoje em diante), com o que falta pesar
export function ModalRemarcar({ lotes, nome, dataAtual, destinos, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const total = somar(lotes);
  const [dest, setDest] = useState(destinos.length === 1 ? destinos[0].id : null);
  const d = destinos.find((x) => x.id === dest);
  const max = d ? Math.min(total, d.falta) : total;
  const [q, setQ] = useState(Math.min(total, d ? d.falta : total));
  const [motivo, setMotivo] = useState('');
  const [erro, setErro] = useState('');
  const antecipa = d && dataAtual && d.data < dataAtual;
  async function ok() {
    if (!d) return setErro('Escolha para qual dia.');
    if (motivo.trim().length < 3) return setErro('Escreva o motivo.');
    const r = await executar(() => api.rpc('remarcar_mistura', { p: { lotes: lotes.map((l) => l.id), quantidade: Math.min(q, max), destino_id: d.id, motivo: motivo.trim(), ...operadorDe(operador) } }),
      `${baldes(Math.min(q, max))} de ${nome} ${antecipa ? 'antecipados' : 'remarcados'} para ${diaTexto(d.data)}.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Mudar o dia destes baldes?" icone="calendario" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      ${destinos.length > 0 && html`<button type="button" class="btn btn-pop btn-azul" disabled=${ocupado || !d} onClick=${ok}><${Icone} nome="calendario" tam=${20} />
        ${d ? `${antecipa ? 'Antecipar' : 'Remarcar'} ${baldes(Math.min(q, max))} p/ ${paraQuando(d.data)}` : 'Escolha o dia'}</button>`}`}>
    <p class="pop-texto"><b>${baldes(total)}</b> de <b>${nome}</b>${dataAtual ? html` da produção de <b>${diaTexto(dataAtual)}</b>` : ''}.
      Eles saem desta programação e entram na programação do dia escolhido.</p>
    ${!destinos.length ? html`<p class="pop-aviso-amarelo"><${Icone} nome="aviso" tam=${18} /> Não há programação de ${nome} em outro dia (de hoje em diante) que ainda falte pesar. Peça à engenharia para programar antes.</p>`
      : html`<fieldset class="pop-motivos"><legend class="pop-pergunta pp-amarelo">Para qual dia?</legend>
        <div class="pm-grade">${destinos.map((x) => html`<button type="button" key=${x.id} class=${'pm-op' + (dest === x.id ? ' ativo' : '')} aria-pressed=${dest === x.id}
          onClick=${() => { setDest(x.id); setQ(Math.min(total, x.falta)); setErro(''); }}>${dest === x.id && html`<${Icone} nome="finalizar" tam=${18} />`}
          <span>Produção de <b>${diaTexto(x.data)}</b><small> · falta pesar ${nq(x.falta)}</small></span></button>`)}</div></fieldset>
      ${d && html`<p class="pop-pergunta pp-amarelo">Quantos baldes?</p><${Passo} valor=${Math.min(q, max)} aoMudar=${setQ} max=${max} rotulo="Baldes para mudar de dia" />`}
      <label class="campo"><span class="campo-rotulo pop-pergunta pp-amarelo">Por que mudou? (obrigatório)</span>
        <input class="entrada entrada-grande" maxlength="300" value=${motivo} onInput=${(e) => { setMotivo(e.target.value); setErro(''); }} placeholder="Ex.: cliente adiou o pedido" /></label>
      <p class="nota">A programação antiga diminui sozinha (chegou a zero, fica "Cancelada por remarcação"). A engenharia é avisada.</p>`}
    ${erro && html`<p class="erro-campo" role="alert"><${Icone} nome="aviso" tam=${16} /> ${erro}</p>`}
  </${Pop}>`;
}

// ------------------------------ cancelar um envio agendado (ainda não recebido) ------------------------------
export function ModalCancelarEnvio({ transferenciaId, qtd, nome, data, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const [motivo, setMotivo] = useState('');
  const [erro, setErro] = useState('');
  async function ok() {
    if (motivo.trim().length < 3) return setErro('Escreva o motivo.');
    const r = await executar(() => api.rpc('cancelar_envio_mistura', { p: { transferencia_id: transferenciaId, motivo: motivo.trim(), ...operadorDe(operador) } }),
      `Envio cancelado: ${baldes(qtd)} voltaram para "Na pesagem".`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Cancelar o envio agendado?" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-amarelo" disabled=${ocupado} onClick=${ok}>Sim, cancelar o envio</button>`}>
    <p class="pop-texto"><b>${baldes(qtd)}</b> de <b>${nome}</b> agendados para <b>${diaTexto(data)}</b> voltam para a pesagem ("Na pesagem").</p>
    <label class="campo"><span class="campo-rotulo pop-pergunta pp-amarelo">Por que vai cancelar? (obrigatório)</span>
      <input class="entrada entrada-grande" maxlength="300" value=${motivo} onInput=${(e) => { setMotivo(e.target.value); setErro(''); }} placeholder="Ex.: vamos mudar o dia" /></label>
    ${erro && html`<p class="erro-campo" role="alert"><${Icone} nome="aviso" tam=${16} /> ${erro}</p>`}
  </${Pop}>`;
}

// ------------------------------ 7) RECEBER A DEVOLUÇÃO (na pesagem) ------------------------------
export function ModalReceberDevolucao({ t, itens, nome, motivo, problema, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const total = somar(itens);
  const [q, setQ] = useState(total);
  const [obs, setObs] = useState('');
  const [erro, setErro] = useState('');
  const menos = q < total - 0.00005;
  async function ok() {
    if (menos && obs.trim().length < 3) return setErro('Chegou menos: escreva o que aconteceu.');
    // um item por devolução (a tela distribui a quantidade recebida pelos itens, na ordem)
    let resto = q;
    const its = itens.map((i) => { const r = Math.min(Number(i.quantidade), resto); resto -= r; return { item_id: i.id, recebido: Math.round(r * 10000) / 10000 }; });
    const r = await executar(() => api.rpc('receber_transferencia', { p: { id: t.id, itens: its, observacao: obs.trim() || null, ...operadorDe(operador) } }),
      menos ? `Recebido ${baldes(q)}. A diferença ficou pendente e a engenharia foi avisada.`
        : problema ? `Recebido: ${baldes(q)} de ${nome} com problema. Agora descarte (botão Descartar no card).` : `Recebido: ${baldes(q)} de ${nome} voltaram para a pesagem (Sem programação).`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Receber a devolução?" icone="devolver" corIcone="azul" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-azul" disabled=${ocupado} onClick=${ok}><${Icone} nome="finalizar" tam=${20} /> Receber ${baldes(q)}</button>`}>
    <p class="pop-texto"><b>${baldes(total)}</b> de <b>${nome}</b> ${Number(total) === 1 ? 'devolvido' : 'devolvidos'} pela masseira${motivo ? html`: <b>${motivo}</b>` : ''}.</p>
    <p class="pop-pergunta pp-amarelo">Quantos baldes chegaram?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${total} min=${0} rotulo="Baldes que chegaram" />
    ${menos && html`<label class="campo"><span class="campo-rotulo pop-pergunta pp-vermelho">Chegou menos: o que aconteceu? (obrigatório)</span>
      <input class="entrada entrada-grande" maxlength="300" value=${obs} onInput=${(e) => { setObs(e.target.value); setErro(''); }} /></label>`}
    ${problema
      ? html`<p class="cm-aviso-vermelho"><${Icone} nome="aviso" tam=${18} /> Volta marcado com problema: depois de receber, descarte.</p>`
      : html`<p class="nota">Os baldes voltam como "Sem programação" e podem ser usados na próxima programação desta massa.</p>`}
    ${erro && html`<p class="erro-campo" role="alert"><${Icone} nome="aviso" tam=${16} /> ${erro}</p>`}
  </${Pop}>`;
}

// ------------------------------ 7) DEVOLVER da masseira para a pesagem ------------------------------
export const MOTIVOS_DEVOLVER = [['sem_tempo', 'Não houve tempo para produzir hoje'], ['maquina', 'Máquina parada ou com defeito'],
  ['pessoal', 'Faltou pessoal na produção'], ['massa_problema', 'Massa com problema (contaminada, caiu)'], ['outro', 'Outro motivo (escrever)']];
export function ModalDevolver({ programacaoId, nome, data, sobra, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const [q, setQ] = useState(sobra);
  const [mot, setMot] = useState('');
  const [txt, setTxt] = useState('');
  const [erro, setErro] = useState('');
  async function ok() {
    if (!mot) return setErro('Escolha o motivo: por que não foi produzido?');
    if (mot === 'outro' && txt.trim().length < 3) return setErro('Escreva o motivo.');
    const r = await executar(() => api.rpc('devolver_mistura', { p: { programacao_id: programacaoId, quantidade: q, motivo_codigo: mot, motivo_texto: mot === 'outro' ? txt.trim() : null, ...operadorDe(operador) } }),
      `${baldes(q)} de ${nome} devolvidos para a pesagem.`);
    if (r !== null) { await recarregar(true); aoFechar(true); }
  }
  return html`<${Pop} titulo="Devolver massa para a pesagem?" corIcone="vermelho" aoFechar=${() => aoFechar(false)}
    botoes=${html`<${BotaoVoltar} aoFechar=${() => aoFechar(false)} />
      <button type="button" class="btn btn-pop btn-amarelo" disabled=${ocupado} onClick=${ok}><${Icone} nome="devolver" tam=${20} /> Sim, devolver ${baldes(q)}</button>`}>
    <p class="pop-texto">Esta massa de <b class="destaque-amarelo">${nome}</b> estava programada para <b class="destaque-amarelo">${diaTexto(data)}</b>.
      Se você devolver, ela sai da sua lista e volta para a pesagem.</p>
    <p class="pop-pergunta pp-amarelo">Quantos baldes você está devolvendo?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${sobra} rotulo="Baldes para devolver" />
    <${Motivos} legenda="Por que não foi produzido? (escolha um)" opcoes=${MOTIVOS_DEVOLVER} valor=${mot} aoMudar=${(m) => { setMot(m); setErro(''); }}
      texto=${txt} aoTexto=${(v) => { setTxt(v); setErro(''); }} erro=${erro} />
  </${Pop}>`;
}

// ------------------------------ 8) DESCARTAR o balde (só na pesagem) ------------------------------
export const MOTIVOS_DESCARTE = [['contaminacao', 'Contaminação'], ['caiu', 'Caiu ou derramou'], ['sujeira', 'Sujeira ou corpo estranho'],
  ['tempo', 'Passou do tempo de uso'], ['outro', 'Outro motivo (escrever)']];
export function ModalDescartar({ lotes, nome, padrao, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const total = somar(lotes);
  const [q, setQ] = useState(Math.min(padrao || total, total));
  const [mot, setMot] = useState('');
  const [txt, setTxt] = useState('');
  const [erro, setErro] = useState('');
  async function ok() {
    if (!mot) return setErro('Escolha o motivo do descarte.');
    if (mot === 'outro' && txt.trim().length < 3) return setErro('Escreva o motivo.');
    const r = await executar(() => api.rpc('descartar_mistura', { p: { lotes: lotes.map((l) => l.id), quantidade: q, motivo_codigo: mot, motivo_texto: mot === 'outro' ? txt.trim() : null, ...operadorDe(operador) } }),
      `${baldes(q)} de ${nome} descartados. A engenharia foi avisada.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Descartar massa?" corTitulo="vermelho" icone="lixeira" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-vermelho" disabled=${ocupado} onClick=${ok}><${Icone} nome="lixeira" tam=${20} /> Sim, descartar ${baldes(q)}</button>`}>
    <p class="pop-texto"><b>${nome}</b>: a massa descartada sai do estoque e conta como perda. <b>Isso não pode ser desfeito.</b> A engenharia será avisada.</p>
    <p class="pop-pergunta pp-vermelho">Quantos baldes você vai descartar?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${total} cor="vermelho" rotulo="Baldes para descartar" />
    <${Motivos} legenda="Por que vai descartar? (escolha um)" cor="vermelho" opcoes=${MOTIVOS_DESCARTE} valor=${mot} aoMudar=${(m) => { setMot(m); setErro(''); }}
      texto=${txt} aoTexto=${(v) => { setTxt(v); setErro(''); }} erro=${erro} />
  </${Pop}>`;
}

// ------------------------------ perda da MASSA (na masseira, sobre a batelada que está batendo) ------------------------------
export const MOTIVOS_PERDA_MASSA = [['ponto', 'Passou do ponto / fermentou demais'], ['temperatura', 'Temperatura errada'],
  ['maquina', 'Máquina deu problema'], ['caiu', 'Caiu ou contaminou'], ['outro', 'Outro motivo (escrever)']];
export function ModalPerderMassa({ batelada, nome, masseira, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const [mot, setMot] = useState('');
  const [txt, setTxt] = useState('');
  const [erro, setErro] = useState('');
  async function ok() {
    if (!mot) return setErro('Escolha o motivo da perda.');
    if (mot === 'outro' && txt.trim().length < 3) return setErro('Escreva o motivo.');
    const r = await executar(() => api.rpc('perder_massa', { p: { batelada_id: batelada.id, motivo_codigo: mot, motivo_texto: mot === 'outro' ? txt.trim() : null, ...operadorDe(operador) } }),
      `Perda registrada: massa de ${nome}. A engenharia foi avisada.`);
    if (r !== null) { await recarregar(true); aoFechar(true); }
  }
  return html`<${Pop} titulo="Perdeu esta massa?" corTitulo="vermelho" aoFechar=${() => aoFechar(false)}
    botoes=${html`<${BotaoVoltar} aoFechar=${() => aoFechar(false)} />
      <button type="button" class="btn btn-pop btn-vermelho" disabled=${ocupado} onClick=${ok}><${Icone} nome="lixeira" tam=${20} /> Sim, perdi a massa</button>`}>
    <p class="pop-texto">A massa de <b>${nome}</b> que está batendo na <b>${masseira}</b> (começou às ${hora(batelada.iniciada_em)}) vai contar como perda.${' '}
      <b>Isso não pode ser desfeito.</b> A engenharia será avisada.</p>
    <${Motivos} legenda="O que aconteceu? (escolha um)" cor="vermelho" opcoes=${MOTIVOS_PERDA_MASSA} valor=${mot} aoMudar=${(m) => { setMot(m); setErro(''); }}
      texto=${txt} aoTexto=${(v) => { setTxt(v); setErro(''); }} erro=${erro} />
  </${Pop}>`;
}

// ------------------------------ "Mais ações" do card (ações raras/perigosas) ------------------------------
export function MaisAcoes({ titulo, acoes }) {
  const [aberto, setAberto] = useState(false);
  const lista = acoes.filter(Boolean);
  if (!lista.length) return null;
  return html`<button type="button" class="btn btn-contorno btn-mais" onClick=${() => setAberto(true)} aria-haspopup="dialog">Mais ações</button>
    ${aberto && html`<${Modal} semProtecao titulo=${titulo || 'Mais ações'} aoFechar=${() => setAberto(false)}>
      <div class="mais-acoes">${lista.map((a) => html`<button type="button" key=${a.rotulo} class=${'btn btn-pop ' + (a.perigo ? 'btn-perigo-contorno' : 'btn-contorno')}
        onClick=${() => { setAberto(false); setTimeout(a.aoTocar, 0); }}><${Icone} nome=${a.icone} tam=${20} /> ${a.rotulo}</button>`)}</div>
    </${Modal}>`}`;
}

// ------------------------------ 9) ALERTAS da produção (engenharia) ------------------------------
export function useAlertasProducao(ativo = true) {
  const { api, dados } = useApp();
  const [r, setR] = useState(null);
  useEffect(() => {
    if (!ativo) return undefined;
    let vivo = true;
    api.rpc('alertas_producao').then((x) => { if (vivo) setR(x || {}); }).catch(() => { if (vivo) setR({}); });
    return () => { vivo = false; };
  }, [ativo, dados.carregadoEm]);
  return r;
}
const TIPO_AVISO = { descarte: 'Descarte na pesagem', perda_massa: 'Perda de massa na masseira', divergencia: 'Diferença no recebimento', remarcacao: 'Remarcação de baldes' };

// avisos COMPACTOS (vermelhos) na linha dos outros avisos; "Ver" abre a lista
export function AlertasProducao({ engenharia }) {
  const { dados, api, recarregar, podeFazer } = useApp();
  const a = useAlertasProducao(!!engenharia);
  const [ver, setVer] = useState(null);
  const [ocupado, executar] = useAcao();
  if (!engenharia || !a) return null;
  const ficha = (id) => dados.mapa.ficha.get(id)?.nome || 'Massa';
  const sobras = a.sobras || [], nr = a.nao_recebidas || [], atras = a.na_pesagem_atrasada || [], div = a.divergencias || [], av = a.avisos || [];
  const chips = [
    sobras.length && { id: 'sobras', txt: `${baldes(somar(sobras, 'sobra'))} de ontem na masseira sem devolver` },
    nr.length && { id: 'nr', txt: `${nr.length === 1 ? '1 envio liberado' : `${nr.length} envios liberados`} e não recebido${nr.length === 1 ? '' : 's'}` },
    atras.length && { id: 'atras', txt: `${baldes(somar(atras))} de dia que passou parados na pesagem` },
    div.length && { id: 'div', txt: `${baldes(somar(div))} com diferença no recebimento` },
    av.length && { id: 'av', txt: `${av.length === 1 ? '1 aviso' : `${av.length} avisos`} da produção (descarte, perda, remarcação)` },
  ].filter(Boolean);
  if (!chips.length) return null;
  async function ciente() {
    if (await executar(() => api.rpc('ciente_avisos_engenharia', { p: { ids: av.map((x) => x.id) } }), 'Ciente registrado.')) { await recarregar(true); setVer(null); }
  }
  const linhas = {
    sobras: sobras.map((s) => `${ficha(s.ficha_id)} · ${baldes(s.sobra)} · produção de ${diaTexto(s.data)}${s.situacao === 'cancelada' ? ' (programação cancelada)' : ''}${s.recebido_em ? ` · recebido às ${hora(s.recebido_em)}` : ''}`),
    nr: nr.map((t) => `${t.devolucao ? 'Devolução da masseira' : 'Envio da pesagem'} nº ${t.transferencia_id} · ${baldes(t.quantidade)} · liberado ${diaTexto(t.liberado)}`),
    atras: atras.map((l) => `${ficha(l.ficha_id)} · ${baldes(l.quantidade)} · eram para ${diaTexto(l.data_producao)}`),
    div: div.map((l) => `${ficha(l.ficha_id)} · ${baldes(l.quantidade)} · transferência nº ${l.transferencia_id}`),
    av: av.map((x) => `${TIPO_AVISO[x.tipo] || 'Aviso'} · ${new Date(x.criado_em).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })} · ${x.texto}`),
  };
  const titulos = { sobras: 'Baldes de ontem na masseira sem devolver', nr: 'Envios liberados e não recebidos', atras: 'Baldes de dia que passou na pesagem', div: 'Diferenças no recebimento', av: 'Avisos da produção' };
  const dicas = { sobras: 'O padeiro devolve pelo tablet (caixa amarela "Sobra de ontem"). Sem devolver, a conta não fecha.',
    nr: 'Quem deve receber é a masseira (envios) ou a pesagem (devoluções).', atras: 'A pesagem remarca para hoje (ou outro dia) pelo "Mais ações" do card.',
    div: 'Confira com a pesagem e a masseira o que aconteceu.', av: '' };
  return html`<div class="avisos-linha" role="status">${chips.map((c) => html`<div class="aviso-chip aviso-chip-vermelho" key=${c.id}>
      <${Icone} nome="aviso" tam=${18} /><span>${c.txt}</span><button type="button" class="btn btn-sec btn-peq" onClick=${() => setVer(c.id)}>Ver</button></div>`)}</div>
    ${ver && html`<${Modal} titulo=${titulos[ver]} aoFechar=${() => setVer(null)}
      rodape=${ver === 'av' && podeFazer('programacao') ? html`<button class="btn btn-sec" onClick=${() => setVer(null)}>Fechar</button>
        <button class="btn btn-azul" disabled=${ocupado} onClick=${ciente}>Ciente de todos</button>` : null}>
      ${dicas[ver] && html`<p class="nota">${dicas[ver]}</p>`}
      <ul class="lista-alertas">${linhas[ver].map((t, i) => html`<li key=${i}>${t}</li>`)}</ul>
    </${Modal}>`}`;
}

// erro de rede no meio de uma lista: só avisa
export const avisarErro = (e) => avisar(mensagemErro(e), 'erro');

// ------------------------------ 10) LINHA DO TEMPO de uma programação (Diário da produção) ------------------------------
const EVENTO = {
  programou: 'Programou', alterou_qtd: 'Mudou a quantidade', alterou_data: 'Mudou a data', cancelou: 'Cancelou', pesou: 'Pesou',
  usou_estoque: 'Usou do estoque', enviou: 'Enviou para as masseiras', agendou: 'Agendou o envio', cancelou_envio: 'Cancelou o envio',
  recebeu: 'Masseira recebeu', iniciou_batelada: 'Iniciou batelada', produziu: 'Finalizou batelada', devolveu: 'Masseira devolveu',
  recebeu_devolucao: 'Pesagem recebeu a devolução', divergencia: 'Diferença no recebimento', descartou: 'Descartou baldes',
  remarcou: 'Remarcou baldes', antecipou: 'Antecipou baldes', finalizou: 'Finalizou a programação', perdeu_massa: 'Perdeu a massa',
  cancelou_batelada: 'Cancelou batelada',
};
const COR_EVENTO = { cancelou: 'vermelho', descartou: 'vermelho', perdeu_massa: 'vermelho', divergencia: 'vermelho', cancelou_batelada: 'vermelho',
  devolveu: 'amarelo', remarcou: 'amarelo', antecipou: 'amarelo', alterou_qtd: 'amarelo', alterou_data: 'amarelo', cancelou_envio: 'amarelo',
  produziu: 'verde', recebeu: 'verde', finalizou: 'verde', recebeu_devolucao: 'verde' };
export function DiarioProgramacao({ programacaoId }) {
  const { api, dados } = useApp();
  const [l, setL] = useState(null);
  useEffect(() => {
    let vivo = true;
    api.listar('producao_diario', { eq: { programacao_id: programacaoId } }).then((r) => { if (vivo) setL(r); }).catch(() => { if (vivo) setL([]); });
    return () => { vivo = false; };
  }, [programacaoId, dados.carregadoEm]);
  if (!l) return html`<p class="nota">Carregando a linha do tempo…</p>`;
  if (!l.length) return html`<p class="nota">Sem registros no Diário da produção (programação de antes da versão 2.43). Veja as baixas da pesagem abaixo.</p>`;
  const quem = (e) => dados.mapa.operador.get(e.operador_id)?.nome || dados.mapa.perfil.get(e.usuario_id)?.nome || '';
  const quando = (ts) => new Date(ts).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' });
  return html`<ol class="diario">${l.map((e) => html`<li key=${e.id} class=${'dr-' + (COR_EVENTO[e.evento] || 'azul')}>
    <span class="dr-quando">${quando(e.data_hora)}</span>
    <span class="dr-o-que"><b>${e.detalhe?.origem_programacao_id ? (e.evento === 'antecipou' ? 'Recebeu baldes antecipados' : 'Recebeu baldes remarcados') : (EVENTO[e.evento] || e.evento)}</b>${e.quantidade !== null && e.quantidade !== undefined ? ` · ${baldes(e.quantidade)}` : ''}
      ${e.valor_de && e.valor_para ? html` <small>(${e.valor_de} → ${e.valor_para})</small>` : e.valor_para ? html` <small>(para ${e.valor_para})</small>` : e.valor_de ? html` <small>(de ${e.valor_de})</small>` : ''}
      ${e.motivo_texto ? html`<small class="dr-motivo">Motivo: ${e.motivo_texto}</small>` : ''}</span>
    <span class="dr-quem">${quem(e)}</span>
  </li>`)}</ol>`;
}
