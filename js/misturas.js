// =====================================================================
// misturas.js — v2.43 (decisão 001 do chat, 13/12/2026)
// BASES pesadas ("lotes"; antes chamadas de baldes; 2ª revisão dos prints: "base" em todo o sistema): faixas de data, cards, passo − / + e os POP-UPS de confirmação
// (usar do estoque, enviar, remarcar, cancelar envio, receber devolução, devolver da masseira, descartar a base,
// perder a massa) e os ALERTAS da produção para a engenharia.
// Paleta (cada cor um só significado): AMARELO = olhe aqui · AZUL = toque aqui · VERMELHO = cuidado ·
// VERDE = hoje / concluído · CINZA = secundário. Exceção: "Sim, devolver N bases" é amarelo.
// Quem protege é o banco (funções v2.43); a tela só mostra e pergunta.
// =====================================================================
import { html, useState, useEffect, useApp, Modal, EtiquetaPendencia, useAcao, avisar } from './ui.js';
import { num, hojeISO, somarDias, mensagemErro } from './util.js';
import { Icone } from './icones.js';
import { useFluxo } from './producao-util.js';

const DIAS = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];
export const diaSem = (iso) => DIAS[new Date(iso + 'T12:00:00').getDay()];
export const ddmm = (iso) => (iso ? `${String(iso).slice(8, 10)}/${String(iso).slice(5, 7)}` : '');
export const nq = (q) => num(q, Number(q) % 1 ? 1 : 0);
export const umSo = (q) => Math.abs(Math.abs(Number(q)) - 1) < 0.00005;
export const bases = (q) => `${nq(q)} ${umSo(q) ? 'base' : 'bases'}`;
// concordância: concorda(q, 'pesada', 'pesadas')
export const concorda = (q, um, varios) => (umSo(q) ? um : varios);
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
// texto do botão: SEMPRE dia da semana + data, nunca só "amanhã" (2ª revisão dos prints): "Enviar p/ terça 15/12"
export const paraQuando = (iso) => (iso === hojeISO() ? 'hoje' : `${diaSem(iso)} ${ddmm(iso)}`);
// etiqueta curta: "ter 15/12"
export const diaCurto = (iso) => `${diaSem(iso).slice(0, 3)} ${ddmm(iso)}`;
// dias inteiros entre uma data/hora e hoje (horário de Brasília)
export function diasDesde(ts) {
  if (!ts) return 0;
  const d = diaBr(ts);
  return Math.max(0, Math.round((new Date(hojeISO() + 'T12:00:00') - new Date(d + 'T12:00:00')) / 864e5));
}
// dia (AAAA-MM-DD) de uma data/hora no horário de Brasília
export const diaBr = (ts) => (ts ? new Date(ts).toLocaleDateString('sv-SE', { timeZone: 'America/Sao_Paulo' }) : '');
// quando as bases foram pesadas (3ª revisão dos prints: a MESMA data no pop-up Usar e no card):
// uma data só = "em 11/12"; datas diferentes = a mais antiga, "desde 11/12"
export function pesadasQuando(lotes) {
  const dias = [...new Set(lotes.map((l) => diaBr(l.pesado_em)).filter(Boolean))].sort();
  return dias.length ? `${dias.length > 1 ? 'desde' : 'em'} ${ddmm(dias[0])}` : '';
}
// "há 2 dias" a partir de um horário (dia de Brasília; antes usava o dia em UTC e errava depois das 21h)
export function haQuanto(ts) {
  const d = diasDesde(ts);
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
// LEITURA "BATER O OLHO" (2ª revisão dos prints): linha 1 = NOME DA RECEITA (grande, negrito); linha 2 = o que fazer /
// situação (faz: { cor, icone, texto }); o número que importa grande (Numeros, "forte"); detalhes pequenos e cinza.
// status: etiquetas grandes à DIREITA com o que já aconteceu com as bases ([cor, icone, texto]).
export const ST = {
  transferido: (q) => ['azul', 'setaDir', `Transferido ${nq(q)}`],
  agendado: (q, iso) => ['azul', 'relogio', `Agendado ${nq(q)} · ${diaCurto(iso)}`],
  recebido: (q) => ['verde', 'check', `Recebido ${nq(q)}`],
  voltando: (q) => ['amarelo', 'devolver', `Voltando ${nq(q)}`],
  aqui: (q) => ['cinza', 'caixa', `Aqui na pesagem ${nq(q)}`],
};
export function CardMistura({ cor = 'cinza', titulo, sobre, faz, etiquetas, status, children, acoes, destaque }) {
  const st = (status || []).filter(Boolean);
  return html`<div class=${'cm cm-' + cor + (destaque ? ' cm-destaque' : '')}>
    <div class="cm-info">${sobre && html`<small class="cm-sobre">${sobre}</small>`}<b class="cm-titulo">${titulo}</b>
      ${faz && html`<span class=${'cm-faz cf-' + faz.cor}>${faz.icone && html`<${Icone} nome=${faz.icone} tam=${20} />`}${faz.texto}</span>`}
      ${etiquetas && html`<span class="cm-etiquetas">${etiquetas}</span>`}${children}</div>
    ${st.length > 0 && html`<div class="cm-status" role="list" aria-label="O que já aconteceu com as bases">${st.map(([c, ic, t]) => html`<span role="listitem" key=${t} class=${'cm-st cs-' + c}><${Icone} nome=${ic} tam=${18} />${t}</span>`)}</div>`}
    ${acoes && html`<div class="cm-acoes">${acoes}</div>`}
  </div>`;
}
export const Selo = ({ cor, children }) => html`<span class=${'selo selo-' + cor}>${children}</span>`;
export const Marca = ({ cor, icone, children }) => html`<span class=${'marca-m mm-' + cor}>${icone && html`<${Icone} nome=${icone} tam=${15} />`}${children}</span>`;
export function Numeros({ itens }) {
  return html`<div class="cm-nums">${itens.filter(Boolean).map(([r, v, forte]) => html`<span key=${r} class=${forte ? 'forte' : ''}><small>${r}</small><b>${v}</b></span>`)}</div>`;
}

// passo − / + com o número grande (28px) na cor do aviso
// v2.49 (decisão 005): o número também é um CAMPO para digitar (validado de "min" até "max"); − e + continuam
export function Passo({ valor, aoMudar, max, min = 1, cor = 'amarelo', rotulo }) {
  const v = Number(valor) || 0;
  const minimo = Math.min(min, max);
  const [txt, setTxt] = useState(null);           // o que está sendo digitado (null = mostra o valor)
  const ajustar = (x) => { setTxt(null); aoMudar(Math.round(Math.max(minimo, Math.min(max, x)) * 10) / 10); };
  const lido = txt === null ? v : Number(String(txt).replace(',', '.'));
  const fora = txt !== null && (txt.trim() === '' || !Number.isFinite(lido) || lido < minimo - 0.00001 || lido > max + 0.00001);
  function digitar(t) {
    setTxt(t);
    const x = Number(String(t).replace(',', '.'));
    if (t.trim() !== '' && Number.isFinite(x) && x >= minimo - 0.00001 && x <= max + 0.00001) aoMudar(Math.round(x * 10) / 10);
  }
  return html`<div class=${'passo passo-' + cor} role="group" aria-label=${rotulo || 'Quantidade'}>
    <button type="button" class="passo-btn" aria-label="Menos 1" disabled=${v <= minimo + 0.00001} onClick=${() => ajustar(v % 1 ? Math.floor(v) : v - 1)}>−</button>
    <input class="passo-num" type="text" inputmode="decimal" aria-label=${(rotulo || 'Quantidade') + ` (de ${nq(minimo)} a ${nq(max)})`} aria-invalid=${fora}
      value=${txt === null ? nq(v) : txt} onFocus=${(e) => e.target.select()} onInput=${(e) => digitar(e.target.value)}
      onBlur=${() => setTxt(null)} onKeyDown=${(e) => { if (e.key === 'Enter') e.target.blur(); }} />
    <button type="button" class="passo-btn" aria-label="Mais 1" disabled=${v >= max - 0.00001} onClick=${() => ajustar(v % 1 ? Math.ceil(v) : v + 1)}>+</button>
  </div>
  ${fora && html`<p class="erro-campo passo-erro" role="alert"><${Icone} nome="aviso" tam=${16} /> Digite de ${nq(minimo)} a ${nq(max)}.</p>`}`;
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
export function Pop({ titulo, corTitulo = 'amarelo', icone = 'aviso', corIcone, aoFechar, children, botoes }) {
  return html`<${Modal} semProtecao titulo=${titulo} aoFechar=${aoFechar}
    icone=${html`<span class=${'pop-ico pi-' + (corIcone || corTitulo)}><${Icone} nome=${icone} tam=${22} /></span>`}
    rodape=${html`<div class="pop-botoes">${botoes}</div>`}>
    <div class=${'pop pop-t-' + corTitulo}>${children}</div>
  </${Modal}>`;
}
export const BotaoVoltar = ({ aoFechar, texto = 'Não, voltar' }) => html`<button type="button" class="btn btn-pop btn-cinza" onClick=${aoFechar}>${texto}</button>`;
const operadorDe = (op) => (op ? { operador_id: op.id, pin: op.pin } : {});

// ------------------------------ 6) USAR as bases já pesadas ------------------------------
// 2ª revisão dos prints (13/12): o pop-up NÃO força a operadora a explicar nada. Só 3 botões grandes:
// "Usar as bases" (azul; aí escolhe quantas) · "Pesar sem usar" (abre o Pesar normal) · "Voltar".
// As bases não usadas continuam "Sem programação" (a engenharia vê "parada há N dias" no card).
// lotesSem: bases "Sem programação" desta massa (bons); pg: a programação; info: { programado, pesado, doEstoque }
export function ModalUsar({ pg, nome, lotesSem, info, operador, aoFechar, aoPesar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const disp = somar(lotesSem);
  const falta = Math.max(Number(info.programado) - Number(info.pesado), 0);
  const max = Math.min(disp, falta);
  const [q, setQ] = useState(max);
  const [passo, setPasso] = useState('escolher');
  const troca = lotesSem.some((l) => l.troca_ingrediente);
  async function ok() {
    const r = await executar(() => api.rpc('usar_mistura', { p: { programacao_id: pg.id, quantidade: q, ...operadorDe(operador) } }),
      `${bases(q)} de ${nome} ${concorda(q, 'ligada', 'ligadas')} a esta programação. ${concorda(q, 'Está', 'Estão')} na aba "Na pesagem" para enviar.`);
    if (r === null) return;
    await recarregar(true);
    aoFechar();
  }
  if (passo === 'escolher') {
    return html`<${Pop} titulo="Usar as bases que já estão aqui?" aoFechar=${aoFechar}
      botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} texto="Voltar" />`}>
      <p class="pop-texto">Há <b>${bases(disp)}</b> de <b>${nome}</b> sem programação, ${concorda(disp, 'pesada', 'pesadas')} ${pesadasQuando(lotesSem)}.</p>
      ${troca && html`<p class="pop-aviso-amarelo"><${Icone} nome="aviso" tam=${18} /> Atenção: há base pesada com troca de ingrediente.</p>`}
      <div class="pop-escolha">
        <button type="button" class="btn btn-pop btn-azul" onClick=${() => setPasso('quantas')}><${Icone} nome="balde" tam=${22} /> Usar as bases</button>
        <button type="button" class="btn btn-pop btn-contorno" onClick=${() => { aoFechar(); if (aoPesar) setTimeout(aoPesar, 0); }}><${Icone} nome="saidas" tam=${22} /> Pesar sem usar</button>
      </div>
    </${Pop}>`;
  }
  return html`<${Pop} titulo="Quantas bases vai usar?" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${() => setPasso('escolher')} texto="Voltar" />
      <button type="button" class="btn btn-pop btn-azul" disabled=${ocupado || !(q > 0)} onClick=${ok}><${Icone} nome="balde" tam=${20} /> Usar ${bases(q)}</button>`}>
    <p class="pop-texto"><b>${nome}</b>: há <b>${bases(disp)}</b> aqui sem programação.</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${max} rotulo="Bases para usar" />
    <div class="pop-conta" role="status">
      <span><small>Programado</small><b>${nq(info.programado)}</b></span>
      <span><small>Do estoque</small><b>${nq(Number(info.doEstoque || 0) + q)}</b></span>
      <span><small>Falta pesar</small><b>${nq(Math.max(falta - q, 0))}</b></span>
    </div>
    ${q < disp - 0.00005 && html`<p class="nota">${concorda(disp - q, 'A outra base continua', `As outras ${bases(disp - q)} continuam`)} sem programação, para a próxima vez.</p>`}
  </${Pop}>`;
}

// ------------------------------ pesar ACIMA do programado (v2.42, R15; 2ª revisão dos prints) ------------------------------
// Paleta: título e pergunta em AMARELO, ícone de alerta, números grandes; motivo em BOTÕES (só "Outro" pede texto).
export const MOTIVOS_ACIMA = [['engenharia', 'Engenharia pediu'], ['adiantar', 'Adiantar a produção de amanhã'], ['perda', 'Repor perda'], ['outro', 'Outro motivo (escrever)']];
export function PopAcima({ programado, pesado, agora, aoFim }) {
  const [mot, setMot] = useState('');
  const [txt, setTxt] = useState('');
  const [erro, setErro] = useState('');
  const rec = (q) => `${nq(q)} ${umSo(q) ? 'receita' : 'receitas'}`;
  function ok() {
    if (!mot) return setErro('Escolha o motivo.');
    if (mot === 'outro' && txt.trim().length < 5) return setErro('Escreva o motivo (quem pediu e por quê).');
    aoFim(mot === 'outro' ? txt.trim() : MOTIVOS_ACIMA.find(([c]) => c === mot)[1]);
  }
  return html`<${Pop} titulo="Acima do programado" aoFechar=${() => aoFim(null)}
    botoes=${html`<${BotaoVoltar} aoFechar=${() => aoFim(null)} />
      <button type="button" class="btn btn-pop btn-azul" onClick=${ok}><${Icone} nome="saidas" tam=${20} /> Sim, pesar ${rec(agora)}</button>`}>
    <p class="pop-pergunta pp-amarelo">Vai pesar MAIS que o programado. Continuar?</p>
    <div class="pop-conta pop-conta-amarela" role="status">
      <span><small>Programado</small><b>${nq(programado)}</b></span>
      <span><small>Já pesado</small><b>${nq(pesado)}</b></span>
      <span><small>Agora</small><b>${nq(agora)}</b></span>
    </div>
    <${Motivos} legenda="Por que vai pesar a mais? (escolha um)" opcoes=${MOTIVOS_ACIMA} valor=${mot} aoMudar=${(m) => { setMot(m); setErro(''); }}
      texto=${txt} aoTexto=${(v) => { setTxt(v); setErro(''); }} erro=${erro} />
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
      hoje ? `${bases(q)} ${concorda(q, 'enviada', 'enviadas')} para as masseiras.` : `${bases(q)} ${concorda(q, 'agendada', 'agendadas')}: os padeiros recebem a partir das 00:00 de ${diaTexto(data)}.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo=${hoje ? 'Enviar para as masseiras?' : 'Agendar o envio?'} icone="caminhao" corIcone="azul" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-azul" disabled=${ocupado || !(q > 0)} onClick=${ok}><${Icone} nome="caminhao" tam=${20} />
        ${hoje ? `Enviar ${bases(q)} agora` : `Agendar ${bases(q)} p/ ${paraQuando(data)}`}</button>`}>
    <p class="pop-texto"><b>${nome}</b> · produção de <b>${diaTexto(data)}</b>.</p>
    ${hoje ? html`<p class="pop-dica"><${Icone} nome="caminhao" tam=${18} /><span>As bases saem agora da pesagem e aparecem no tablet das masseiras para receber.</span></p>`
      : html`<p class="pop-dica"><${Icone} nome="calendario" tam=${18} /><span>As bases ficam guardadas e só aparecem para os padeiros a partir das <b>00:00 de ${diaTexto(data)}</b>.</span></p>`}
    <p class="pop-pergunta pp-amarelo">Quantas bases vão?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${total} rotulo="Bases para enviar" />
    ${q < total - 0.00005 && html`<p class="nota">Os outros ${bases(total - q)} continuam aqui na pesagem, para outro envio.</p>`}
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
      `${bases(Math.min(q, max))} de ${nome} ${antecipa ? concorda(Math.min(q, max), 'antecipada', 'antecipadas') : concorda(Math.min(q, max), 'remarcada', 'remarcadas')} para ${diaTexto(d.data)}.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Mudar o dia destas bases?" icone="calendario" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      ${destinos.length > 0 && html`<button type="button" class="btn btn-pop btn-azul" disabled=${ocupado || !d} onClick=${ok}><${Icone} nome="calendario" tam=${20} />
        ${d ? `${antecipa ? 'Antecipar' : 'Remarcar'} ${bases(Math.min(q, max))} p/ ${paraQuando(d.data)}` : 'Escolha o dia'}</button>`}`}>
    <p class="pop-texto"><b>${bases(total)}</b> de <b>${nome}</b>${dataAtual ? html` da produção de <b>${diaTexto(dataAtual)}</b>` : ''}.
      Elas saem desta programação e entram na programação do dia escolhido.</p>
    ${!destinos.length ? html`<p class="pop-aviso-amarelo"><${Icone} nome="aviso" tam=${18} /> Não há programação de ${nome} em outro dia (de hoje em diante) que ainda falte pesar. Peça à engenharia para programar antes.</p>`
      : html`<fieldset class="pop-motivos"><legend class="pop-pergunta pp-amarelo">Para qual dia?</legend>
        <div class="pm-grade">${destinos.map((x) => html`<button type="button" key=${x.id} class=${'pm-op' + (dest === x.id ? ' ativo' : '')} aria-pressed=${dest === x.id}
          onClick=${() => { setDest(x.id); setQ(Math.min(total, x.falta)); setErro(''); }}>${dest === x.id && html`<${Icone} nome="finalizar" tam=${18} />`}
          <span>Produção de <b>${diaTexto(x.data)}</b><small> · falta pesar ${nq(x.falta)}</small></span></button>`)}</div></fieldset>
      ${d && html`<p class="pop-pergunta pp-amarelo">Quantas bases?</p><${Passo} valor=${Math.min(q, max)} aoMudar=${setQ} max=${max} rotulo="Bases para mudar de dia" />`}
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
      `Envio cancelado: ${bases(qtd)} ${concorda(qtd, 'voltou', 'voltaram')} para "Na pesagem".`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Cancelar o envio agendado?" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-amarelo" disabled=${ocupado} onClick=${ok}>Sim, cancelar o envio</button>`}>
    <p class="pop-texto"><b>${bases(qtd)}</b> de <b>${nome}</b> ${concorda(qtd, 'agendada', 'agendadas')} para <b>${diaTexto(data)}</b> ${concorda(qtd, 'volta', 'voltam')} para a pesagem ("Na pesagem").</p>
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
      menos ? `Recebido ${bases(q)}. A diferença ficou pendente e a engenharia foi avisada.`
        : problema ? `Recebido: ${bases(q)} de ${nome} com problema. Agora descarte (botão Descartar no card).` : `Recebido: ${bases(q)} de ${nome} ${concorda(q, 'voltou', 'voltaram')} para a pesagem (Sem programação).`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Receber a devolução?" icone="devolver" corIcone="azul" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-azul" disabled=${ocupado} onClick=${ok}><${Icone} nome="finalizar" tam=${20} /> Receber ${bases(q)}</button>`}>
    <p class="pop-texto"><b>${bases(total)}</b> de <b>${nome}</b> ${concorda(total, 'devolvida', 'devolvidas')} pela masseira${motivo ? html`: <b>${motivo}</b>` : ''}.</p>
    <p class="pop-pergunta pp-amarelo">Quantas bases chegaram?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${total} min=${0} rotulo="Bases que chegaram" />
    ${menos && html`<label class="campo"><span class="campo-rotulo pop-pergunta pp-vermelho">Chegou menos: o que aconteceu? (obrigatório)</span>
      <input class="entrada entrada-grande" maxlength="300" value=${obs} onInput=${(e) => { setObs(e.target.value); setErro(''); }} /></label>`}
    ${problema
      ? html`<p class="cm-aviso-vermelho"><${Icone} nome="aviso" tam=${18} /> Volta marcado com problema: depois de receber, descarte.</p>`
      : html`<p class="nota">As bases voltam como "Sem programação" e podem ser usadas na próxima programação desta massa.</p>`}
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
      `${bases(q)} de ${nome} ${concorda(q, 'devolvida', 'devolvidas')} para a pesagem.`);
    if (r !== null) { await recarregar(true); aoFechar(true); }
  }
  return html`<${Pop} titulo="Devolver massa para a pesagem?" corIcone="vermelho" aoFechar=${() => aoFechar(false)}
    botoes=${html`<${BotaoVoltar} aoFechar=${() => aoFechar(false)} />
      <button type="button" class="btn btn-pop btn-amarelo" disabled=${ocupado} onClick=${ok}><${Icone} nome="devolver" tam=${20} /> Sim, devolver ${bases(q)}</button>`}>
    <p class="pop-texto">Esta massa de <b class="destaque-amarelo">${nome}</b> estava programada para <b class="destaque-amarelo">${diaTexto(data)}</b>.
      Se você devolver, ela sai da sua lista e volta para a pesagem.</p>
    <p class="pop-pergunta pp-amarelo">Quantas bases você está devolvendo?</p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${sobra} rotulo="Bases para devolver" />
    <${Motivos} legenda="Por que não foi produzido? (escolha um)" opcoes=${MOTIVOS_DEVOLVER} valor=${mot} aoMudar=${(m) => { setMot(m); setErro(''); }}
      texto=${txt} aoTexto=${(v) => { setTxt(v); setErro(''); }} erro=${erro} />
  </${Pop}>`;
}

// ------------------------------ 8) APONTAR PERDA da base (só na pesagem; antes "Descartar") ------------------------------
// v2.49 (decisão 005): botão direto no card, quantidade começa em 1 (− / + e campo para digitar)
export const MOTIVOS_DESCARTE = [['contaminacao', 'Contaminação'], ['caiu', 'Caiu ou derramou'], ['sujeira', 'Sujeira ou corpo estranho'],
  ['tempo', 'Passou do tempo de uso'], ['outro', 'Outro motivo (escrever)']];
export function ModalDescartar({ lotes, nome, padrao, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const total = somar(lotes);
  const [q, setQ] = useState(Math.min(padrao || 1, total));
  const [mot, setMot] = useState('');
  const [txt, setTxt] = useState('');
  const [erro, setErro] = useState('');
  async function ok() {
    if (!mot) return setErro('Escolha o motivo da perda.');
    if (mot === 'outro' && txt.trim().length < 3) return setErro('Escreva o motivo.');
    const r = await executar(() => api.rpc('descartar_mistura', { p: { lotes: lotes.map((l) => l.id), quantidade: q, motivo_codigo: mot, motivo_texto: mot === 'outro' ? txt.trim() : null, ...operadorDe(operador) } }),
      `Perda apontada: ${bases(q)} de ${nome}. A engenharia foi avisada.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Pop} titulo="Apontar perda?" corTitulo="vermelho" icone="lixeira" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      <button type="button" class="btn btn-pop btn-vermelho" disabled=${ocupado || !(q > 0)} onClick=${ok}><${Icone} nome="lixeira" tam=${20} /> Sim, apontar perda de ${bases(q)}</button>`}>
    <p class="pop-texto"><b>${nome}</b>: a base perdida sai do estoque e conta como perda. <b>Isso não pode ser desfeito.</b> A engenharia será avisada.</p>
    <p class="pop-pergunta pp-vermelho">Quantas bases foram perdidas? <small>(há ${bases(total)} aqui)</small></p>
    <${Passo} valor=${q} aoMudar=${setQ} max=${total} cor="vermelho" rotulo="Bases perdidas" />
    <${Motivos} legenda="O que aconteceu? (escolha um)" cor="vermelho" opcoes=${MOTIVOS_DESCARTE} valor=${mot} aoMudar=${(m) => { setMot(m); setErro(''); }}
      texto=${txt} aoTexto=${(v) => { setTxt(v); setErro(''); }} erro=${erro} />
  </${Pop}>`;
}

// ------------------------------ DIFERENÇA NO RECEBIMENTO: a pesagem resolve (v2.49, decisão 005) ------------------------------
// A masseira recebeu menos do que foi enviado. Os baldes que faltaram: achou = "Enviar de novo"; perdeu = "Apontar perda".
// Nada volta a ser pó: a base continua base (se a produção era de um dia que passou, fica na pesagem esperando a engenharia).
export function ModalResolverDiferenca({ transferenciaId, lotes, nome, operador, aoFechar }) {
  const { api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const total = somar(lotes);
  const [acao, setAcao] = useState('');
  const [mot, setMot] = useState('');
  const [txt, setTxt] = useState('');
  const [erro, setErro] = useState('');
  async function ok() {
    if (!acao) return setErro('Escolha: enviar de novo ou apontar perda.');
    if (acao === 'perda' && !mot) return setErro('Escolha o motivo da perda.');
    if (acao === 'perda' && mot === 'outro' && txt.trim().length < 3) return setErro('Escreva o motivo.');
    const r = await executar(() => api.rpc('resolver_diferenca_mistura', { p: { transferencia_id: transferenciaId, acao,
      motivo_codigo: acao === 'perda' ? mot : null, motivo_texto: acao === 'perda' && mot === 'outro' ? txt.trim() : null, ...operadorDe(operador) } }), null);
    if (r === null) return;
    avisar(r === 'enviado' ? `${bases(total)} de ${nome} ${concorda(total, 'enviada', 'enviadas')} de novo para as masseiras.`
      : r === 'perda' ? `Perda apontada: ${bases(total)} de ${nome}. A engenharia foi avisada.`
        : `${bases(total)} de ${nome} ${concorda(total, 'ficou', 'ficaram')} na pesagem: a produção era de um dia que passou, a engenharia remarca.`, 'ok');
    await recarregar(true); aoFechar();
  }
  return html`<${Pop} titulo="Diferença no recebimento" corTitulo="vermelho" aoFechar=${aoFechar}
    botoes=${html`<${BotaoVoltar} aoFechar=${aoFechar} />
      ${acao === 'reenviar' && html`<button type="button" class="btn btn-pop btn-azul" disabled=${ocupado} onClick=${ok}><${Icone} nome="caminhao" tam=${20} /> Sim, enviar ${bases(total)} de novo</button>`}
      ${acao === 'perda' && html`<button type="button" class="btn btn-pop btn-vermelho" disabled=${ocupado} onClick=${ok}><${Icone} nome="lixeira" tam=${20} /> Sim, apontar perda de ${bases(total)}</button>`}`}>
    <p class="pop-texto">A masseira recebeu <b>${bases(total)} a menos</b> de <b>${nome}</b> (envio nº ${transferenciaId}).</p>
    <p class="pop-pergunta pp-vermelho">O que aconteceu com ${concorda(total, 'esta base', 'estas bases')}?</p>
    <div class="pop-escolha">
      <button type="button" class=${'btn btn-pop ' + (acao === 'reenviar' ? 'btn-azul' : 'btn-contorno')} aria-pressed=${acao === 'reenviar'} onClick=${() => { setAcao('reenviar'); setErro(''); }}>
        <${Icone} nome="caminhao" tam=${22} /> Achei: enviar de novo</button>
      <button type="button" class=${'btn btn-pop ' + (acao === 'perda' ? 'btn-vermelho' : 'btn-perigo-contorno')} aria-pressed=${acao === 'perda'} onClick=${() => { setAcao('perda'); setErro(''); }}>
        <${Icone} nome="lixeira" tam=${22} /> Perdeu: apontar perda</button>
    </div>
    ${acao === 'perda' && html`<${Motivos} legenda="O que aconteceu? (escolha um)" cor="vermelho" opcoes=${MOTIVOS_DESCARTE} valor=${mot} aoMudar=${(m) => { setMot(m); setErro(''); }}
      texto=${txt} aoTexto=${(v) => { setTxt(v); setErro(''); }} />`}
    ${erro && html`<p class="erro-campo" role="alert"><${Icone} nome="aviso" tam=${16} /> ${erro}</p>`}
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
const TIPO_AVISO = { descarte: 'Perda apontada na pesagem', perda_massa: 'Perda de massa na masseira', divergencia: 'Diferença no recebimento', remarcacao: 'Remarcação de bases',
  parada: 'Masseira parada para manutenção', emprestimo: 'Massa de outra linha' };

// avisos COMPACTOS (vermelhos) na linha dos outros avisos; "Ver" abre a lista
// etiquetas (v2.49): na aba Pesagem viram ETIQUETAS DE PENDÊNCIA na mesma linha das da pesagem (sem repetir avisos)
export function AlertasProducao({ engenharia, etiquetas }) {
  const { dados, api, recarregar, podeFazer } = useApp();
  const a = useAlertasProducao(!!engenharia);
  const [ver, setVer] = useState(null);
  const [ocupado, executar] = useAcao();
  if (!engenharia || !a) return null;
  const ficha = (id) => dados.mapa.ficha.get(id)?.nome || 'Massa';
  const sobras = a.sobras || [], nr = a.nao_recebidas || [], atras = a.na_pesagem_atrasada || [], div = a.divergencias || [], av = a.avisos || [];
  const chips = [
    sobras.length && { id: 'sobras', txt: `${bases(somar(sobras, 'sobra'))} de ontem na masseira sem devolver` },
    nr.length && { id: 'nr', txt: `${nr.length === 1 ? '1 envio liberado' : `${nr.length} envios liberados`} e não recebido${nr.length === 1 ? '' : 's'}` },
    atras.length && { id: 'atras', txt: `${bases(somar(atras))} de dia que passou ${concorda(somar(atras), 'parada', 'paradas')} na pesagem`, botao: 'Remarcar' },
    div.length && { id: 'div', txt: `${bases(somar(div))} com diferença no recebimento` },
    av.length && { id: 'av', txt: `${av.length === 1 ? '1 aviso' : `${av.length} avisos`} da produção (perda, parada, remarcação)` },
  ].filter(Boolean);
  if (!chips.length) return null;
  async function ciente() {
    if (await executar(() => api.rpc('ciente_avisos_engenharia', { p: { ids: av.map((x) => x.id) } }), 'Ciente registrado.')) { await recarregar(true); setVer(null); }
  }
  const linhas = {
    sobras: sobras.map((s) => `${ficha(s.ficha_id)} · ${bases(s.sobra)} · produção de ${diaTexto(s.data)}${s.situacao === 'cancelada' ? ' (programação cancelada)' : ''}${s.recebido_em ? ` · recebido às ${hora(s.recebido_em)}` : ''}`),
    nr: nr.map((t) => `${t.devolucao ? 'Devolução da masseira' : 'Envio da pesagem'} nº ${t.transferencia_id} · ${bases(t.quantidade)} · liberado ${diaTexto(t.liberado)}`),
    atras: atras.map((l) => `${ficha(l.ficha_id)} · ${bases(l.quantidade)} · eram para ${diaTexto(l.data_producao)}`),
    div: div.map((l) => `${ficha(l.ficha_id)} · ${bases(l.quantidade)} · transferência nº ${l.transferencia_id}`),
    av: av.map((x) => `${TIPO_AVISO[x.tipo] || 'Aviso'} · ${new Date(x.criado_em).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })} · ${x.texto}`),
  };
  const titulos = { sobras: 'Bases de ontem na masseira sem devolver', nr: 'Envios liberados e não recebidos', atras: 'Bases de dia que passou na pesagem', div: 'Diferenças no recebimento', av: 'Avisos da produção' };
  const dicas = { sobras: 'O padeiro devolve pelo tablet (caixa amarela "Sobra de ontem"). Sem devolver, a conta não fecha.',
    nr: 'Quem deve receber é a masseira (envios) ou a pesagem (devoluções).', atras: 'Só a engenharia muda o dia das bases. A pesagem vê "Esperando a engenharia remarcar" no card.',
    div: 'Envio da pesagem: a própria pesagem resolve (envia de novo ou aponta a perda). Devolução da masseira: confira com a pesagem e a masseira.', av: '' };
  const lista = etiquetas
    ? chips.map((c) => html`<${EtiquetaPendencia} key=${c.id} cor="vermelho" texto=${c.txt} acao=${c.botao || 'Ver'} aoTocar=${() => setVer(c.id)} />`)
    : html`<div class="avisos-linha" role="status">${chips.map((c) => html`<div class="aviso-chip aviso-chip-vermelho" key=${c.id}>
      <${Icone} nome="aviso" tam=${18} /><span>${c.txt}</span><button type="button" class="btn btn-sec btn-peq" onClick=${() => setVer(c.id)}>${c.botao || 'Ver'}</button></div>`)}</div>`;
  return html`${lista}
    ${ver && html`<${Modal} titulo=${titulos[ver]} aoFechar=${() => setVer(null)}
      rodape=${ver === 'av' && podeFazer('programacao') ? html`<button class="btn btn-sec" onClick=${() => setVer(null)}>Fechar</button>
        <button class="btn btn-azul" disabled=${ocupado} onClick=${ciente}>Ciente de todos</button>` : null}>
      ${dicas[ver] && html`<p class="nota">${dicas[ver]}</p>`}
      ${ver === 'atras' && podeFazer('programacao') ? html`<${RemarcarAtrasadas} atras=${atras} ficha=${ficha} />`
        : html`<ul class="lista-alertas">${linhas[ver].map((t, i) => html`<li key=${i}>${t}</li>`)}</ul>`}
    </${Modal}>`}`;
}

// v2.49 (decisão 005, resposta 4): base de dia que passou parada na pesagem: SÓ a engenharia remarca (aqui, item por item)
function RemarcarAtrasadas({ atras, ficha }) {
  const { dados } = useApp();
  const h = hojeISO();
  const fluxo = useFluxo(h, somarDias(h, 14));
  const [pop, setPop] = useState(null);
  if (!fluxo) return html`<p class="nota">Carregando…</p>`;
  const fx = new Map((fluxo.fluxo || []).map((x) => [x.programacao_id, x]));
  const falta = (p) => Math.max(Number(p.quantidade) - Number(fx.get(p.id)?.pesado || 0), 0);
  const grupos = [...atras.reduce((m, l) => { const k = `${l.programacao_id || 0}|${l.data_producao}`; return m.set(k, [...(m.get(k) || []), l]); }, new Map()).values()];
  const destinosDe = (fichaId) => dados.programacoes.filter((p) => p.situacao === 'ativa' && !p.finalizada_em && p.ficha_id === fichaId && p.data >= h && falta(p) > 0.0001)
    .sort((a, b) => a.data.localeCompare(b.data) || a.id - b.id).map((p) => ({ id: p.id, data: p.data, falta: falta(p) }));
  return html`<ul class="lista-alertas lista-acoes">${grupos.map((g) => html`<li key=${g[0].id}>
      <span><b>${ficha(g[0].ficha_id)}</b> · ${bases(somar(g))} · eram para ${diaTexto(g[0].data_producao)}</span>
      <button type="button" class="btn btn-azul btn-peq" onClick=${() => setPop({ lotes: g, nome: ficha(g[0].ficha_id), dataAtual: g[0].data_producao, destinos: destinosDe(g[0].ficha_id) })}>
        <${Icone} nome="calendario" tam=${18} /> Remarcar</button></li>`)}</ul>
    ${pop && html`<${ModalRemarcar} ...${pop} operador=${null} aoFechar=${() => setPop(null)} />`}`;
}

// erro de rede no meio de uma lista: só avisa
export const avisarErro = (e) => avisar(mensagemErro(e), 'erro');

// ------------------------------ 10) LINHA DO TEMPO de uma programação (Diário da produção) ------------------------------
const EVENTO = {
  programou: 'Programou', alterou_qtd: 'Mudou a quantidade', alterou_data: 'Mudou a data', cancelou: 'Cancelou', pesou: 'Pesou',
  usou_estoque: 'Usou do estoque', enviou: 'Enviou para as masseiras', agendou: 'Agendou o envio', cancelou_envio: 'Cancelou o envio',
  recebeu: 'Masseira recebeu', iniciou_batelada: 'Iniciou batelada', produziu: 'Finalizou batelada', devolveu: 'Masseira devolveu',
  recebeu_devolucao: 'Pesagem recebeu a devolução', divergencia: 'Diferença no recebimento', descartou: 'Descartou bases',
  remarcou: 'Remarcou bases', antecipou: 'Antecipou bases', finalizou: 'Finalizou a programação', perdeu_massa: 'Perdeu a massa',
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
    <span class="dr-o-que"><b>${e.detalhe?.origem_programacao_id ? (e.evento === 'antecipou' ? 'Recebeu bases antecipadas' : 'Recebeu bases remarcadas') : (EVENTO[e.evento] || e.evento)}</b>${e.quantidade !== null && e.quantidade !== undefined ? ` · ${bases(e.quantidade)}` : ''}
      ${e.valor_de && e.valor_para ? html` <small>(${e.valor_de} → ${e.valor_para})</small>` : e.valor_para ? html` <small>(para ${e.valor_para})</small>` : e.valor_de ? html` <small>(de ${e.valor_de})</small>` : ''}
      ${e.motivo_texto ? html`<small class="dr-motivo">Motivo: ${e.motivo_texto}</small>` : ''}</span>
    <span class="dr-quem">${quem(e)}</span>
  </li>`)}</ol>`;
}
