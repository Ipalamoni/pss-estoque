// =====================================================================
// resumos.js: contas e avisos pequenos usados no Início e nas telas de pedidos/financeiro/produção.
// Ficam aqui (DESEMPENHO, v2.26.1) para o Início não precisar carregar essas telas inteiras.
// =====================================================================
import { html, useState, useEffect } from './vendor/preact-htm.js';
import { hojeISO, diasEntre, diaLocal, data, pl, num } from './util.js';
import { useApp, Modal, Campo, Carregando, Etiqueta, useAcao } from './ui.js';
import { Icone } from './icones.js';

export function resumoPedido(pedido, dados) {
  // pelo índice montado na carga (antes varria todos os itens/recebimentos para cada pedido)
  const itens = dados.mapa?.itensPedido ? (dados.mapa.itensPedido.get(pedido.id) || []) : dados.pedidoItens.filter((i) => i.pedido_id === pedido.id);
  const recebimentos = (dados.mapa?.recPedido ? (dados.mapa.recPedido.get(pedido.id) || []) : (dados.recebimentos || []).filter((r) => r.pedido_id === pedido.id))
    .slice().sort((a, b) => b.id - a.id);
  const valor = itens.reduce((s, i) => s + Number(i.valor_total), 0);
  const base = itens.reduce((s, i) => s + Number(i.quantidade_base), 0);
  const rec = itens.reduce((s, i) => s + Math.min(Number(i.qtd_recebida_base), Number(i.quantidade_base)), 0);
  const hoje = hojeISO();
  const pendente = pedido.status === 'aberto' || pedido.status === 'parcial';
  const dias = pendente && pedido.previsao_entrega ? diasEntre(hoje, pedido.previsao_entrega) : null;
  const divergentes = recebimentos.filter((r) => r.divergencia);
  return { itens, recebimentos, valor, perc: base ? (rec / base) * 100 : 0, dias, pendente, atrasado: dias !== null && dias < 0,
    fornecedor: dados.mapa.fornecedor.get(pedido.fornecedor_id),
    divergencia: divergentes.length > 0, divPendente: divergentes.some((r) => !r.ciente_por),
    recebidoPor: recebimentos[0] ? dados.mapa.perfil.get(recebimentos[0].usuario_id) : null };
}

// Situação da entrega, do jeito que o financeiro precisa
export function entregaFin(p) {
  if (p.status === 'cancelado') return { id: 'cancelado', rotulo: 'Cancelado', cor: 'cinza' };
  if (p.status === 'recebido' || p.status === 'encerrado') return { id: 'recebido', rotulo: 'Recebido', cor: 'verde' };
  if (p.status === 'parcial') return { id: 'parcial', rotulo: 'Parcial', cor: 'laranja' };
  return { id: 'pendente', rotulo: 'Pendente', cor: 'azul' };
}

// Linhas do financeiro (usadas também no Início)
export function linhasFinanceiro(dados) {
  const hoje = hojeISO();
  return dados.pedidos.map((p) => {
    const r = resumoPedido(p, dados);
    const ent = entregaFin(p);
    const diasPgto = p.previsao_pagamento ? diasEntre(hoje, p.previsao_pagamento) : null;
    const aberto = ent.id === 'pendente' || ent.id === 'parcial';
    return { ...p, r, ent, diasPgto, criadoDia: p.criado_em ? diaLocal(p.criado_em) : p.data_pedido,
      // pagamento vence até hoje e a mercadoria ainda não chegou toda → falar com o comprador
      alertaEntrega: aberto && diasPgto !== null && diasPgto <= 0,
      // pedido cancelado que já foi lançado → precisa estornar no sistema
      alertaCancelado: p.status === 'cancelado' && p.fin_lancado };
  });
}

// v2.37 · FINALIZAR O DIA (decisão do dono): no dia seguinte o engenheiro dá um OK de que está ciente de como ficou a
// produção do dia (ex.: programado 100, feito 90). A pendência some e o histórico fica guardado (finalizar_dia no
// banco). Para recuperar o que faltou, ele aumenta a programação de hoje. Aviso compacto: um por dia em aberto.
export function AvisoFinalizar({ progs }) {
  const [abrir, setAbrir] = useState(null);
  const dias = [...new Set(progs.map((p) => p.data))].sort();
  return html`<div class="avisos-linha" role="status">${dias.map((d) => {
    const n = progs.filter((p) => p.data === d).length;
    return html`<div class="aviso-chip" key=${d}><${Icone} nome="aviso" tam=${18} />
      <span>Produção de <b>${data(d).slice(0, 5)}</b> para finalizar (${pl(n, 'programação', 'programações')})</span>
      <button type="button" class="btn btn-destaque btn-peq" onClick=${() => setAbrir(d)}>Finalizar o dia</button></div>`;
  })}</div>
  ${abrir && html`<${ModalFinalizarDia} dia=${abrir} aoFechar=${() => setAbrir(null)} />`}`;
}

const nQtd = (v) => { const x = Number(v) || 0; return num(x, Number.isInteger(x) ? 0 : 1); };

function ModalFinalizarDia({ dia, aoFechar }) {
  const { api, recarregar, ir } = useApp();
  const [linhas, setLinhas] = useState(null);
  const [erro, setErro] = useState(null);
  const [obs, setObs] = useState('');
  const [ocupado, executar] = useAcao();
  useEffect(() => {
    api.rpc('programacao_dia_resumo', { p_data: dia }).then((r) => setLinhas(r || []))
      .catch(() => setErro('Não consegui carregar a produção desse dia. Confira a internet e tente de novo.'));
  }, [dia]);
  const lista = linhas || [];
  const prog = lista.reduce((s, l) => s + Number(l.programado), 0);
  const feito = lista.reduce((s, l) => s + Math.min(Number(l.feito), Number(l.programado)), 0);
  const batendo = lista.reduce((s, l) => s + Number(l.batendo), 0);
  const faltou = feito < prog - 0.0005;
  const dd = data(dia).slice(0, 5);
  const semana = new Date(dia + 'T12:00:00').toLocaleDateString('pt-BR', { weekday: 'long' });
  async function ok() {
    const r = await executar(() => api.rpc('finalizar_dia', { p_data: dia, p_obs: obs.trim() || null }),
      `Produção de ${dd} finalizada. O histórico ficou guardado.`);
    if (r) { await recarregar(); aoFechar(); }
  }
  const pode = linhas && lista.length > 0 && batendo === 0 && !ocupado;
  return html`<${Modal} titulo=${`Finalizar o dia ${dd} (${semana})`} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button>
      <button class="btn btn-pri" disabled=${!pode} onClick=${ok}>${ocupado ? 'Finalizando…' : `Finalizar o dia ${dd}`}</button>`}>
    ${erro ? html`<p class="alerta">${erro}</p>` : !linhas ? html`<${Carregando} />` : !lista.length ? html`<p class="nota">Não há programação aberta nesse dia.</p>` : html`
      <p class="nota">Confira como ficou a produção. Ao finalizar, a pendência some e o histórico fica guardado: o que estava programado, o que foi feito e quem finalizou.</p>
      <div class="tabela-rolagem"><table class="tabela">
        <thead><tr><th scope="col">Massa</th><th scope="col" class="n">Programado</th><th scope="col" class="n">Feito</th><th scope="col">Situação</th></tr></thead>
        <tbody>${lista.map((l) => { const falta = Number(l.programado) - Number(l.feito);
          return html`<tr key=${l.id}><td data-rotulo="Massa"><span class="td-v">${l.ficha}</span></td>
            <td class="n" data-rotulo="Programado"><span class="td-v">${nQtd(l.programado)}</span></td>
            <td class="n" data-rotulo="Feito"><span class="td-v">${nQtd(l.feito)}</span></td>
            <td data-rotulo="Situação"><span class="td-v">${Number(l.batendo) > 0 ? html`<${Etiqueta} cor="laranja">batendo</${Etiqueta}>`
              : falta > 0.0005 ? html`<${Etiqueta} cor="laranja">faltaram ${nQtd(falta)}</${Etiqueta}>` : html`<${Etiqueta} cor="verde">completo</${Etiqueta}>`}</span></td></tr>`; })}</tbody>
        <tfoot><tr><td><b>Total do dia</b></td><td class="n" data-rotulo="Programado"><b>${nQtd(prog)}</b></td><td class="n" data-rotulo="Feito"><b>${nQtd(feito)}</b></td>
          <td data-rotulo="Cumprido"><b>${prog > 0 ? `${num(Math.round((feito / prog) * 100), 0)}%` : ''}</b></td></tr></tfoot>
      </table></div>
      ${batendo > 0 && html`<div class="alerta">Ainda ${batendo === 1 ? 'há 1 batelada' : `há ${batendo} bateladas`} desse dia batendo. Finalize antes de fechar o dia.
        <button type="button" class="btn btn-sec btn-peq" onClick=${() => { aoFechar(); ir('finalizar'); }}>Ir para Finalizar bateladas</button></div>`}
      ${faltou && batendo === 0 && html`<p class="nota">Se for fazer o que faltou, depois de finalizar aumente a programação de hoje.</p>`}
      <${Campo} rotulo="Observação (opcional)"><input class="entrada" maxlength="500" value=${obs} onInput=${(e) => setObs(e.target.value)}
        placeholder="ex.: atraso na masseira 2" /></${Campo}>`}
  </${Modal}>`;
}

// v2.40.1 (dono, 02/12): RECEBIMENTO PARA O COMPRADOR DAR CIÊNCIA (preço/quantidade diferente do pedido ou recebido SEM
// pedido; o banco marca os dois como "divergência"). Aviso COMPACTO e discreto no Painel do comprador, Pedidos de
// compra, Posição de estoque e Kardex (o sininho e o Início já mostram). Só para quem dá a ciência (comprador/admin).
export const recebimentosParaCiencia = (dados) => (dados?.recebimentos || []).filter((r) => r.divergencia && !r.ciente_por);
export function AvisoRecebimentos({ aoVer }) {
  const { dados, podeFazer, ir } = useApp();
  if (!podeFazer || !podeFazer('pedido')) return null;
  const pend = recebimentosParaCiencia(dados);
  if (!pend.length) return null;
  const sem = pend.filter((r) => !r.pedido_id).length;
  // v2.48: "sem nota" conta à parte; "com diferença" = com pedido e com alguma diferença além da falta da nota
  const semNF = pend.filter((r) => !r.nota_fiscal).length;
  const dif = pend.filter((r) => r.pedido_id && String(r.divergencia_detalhe || '').split('\n').some((l) => l && !l.startsWith('SEM NOTA FISCAL'))).length;
  const det = [dif && `${dif} com diferença do pedido`, sem && `${sem} sem pedido`, semNF && `${semNF} sem nota fiscal`].filter(Boolean).join(' · ');
  return html`<div class="avisos-linha" role="status"><div class="aviso-chip"><${Icone} nome="aviso" tam=${18} />
    <span><b>${pl(pend.length, 'recebimento', 'recebimentos')}</b> para dar ciência (${det})</span>
    <button type="button" class="btn btn-destaque btn-peq" onClick=${() => (aoVer ? aoVer() : ir('pedidos', { pendencias: true }))}>Ver e dar ciência</button></div></div>`;
}

