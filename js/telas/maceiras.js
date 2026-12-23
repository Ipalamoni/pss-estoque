// =====================================================================
// PRODUÇÃO MASSEIRAS — tela do padeiro (pensada para tablet)
// v2.49 (decisão 005): um BLOCO por LINHA (as masseiras da mesma linha puxam a MESMA fila), um quadrado por
// masseira com o estado. NOVAS CORES (decisão do chat 21/12/2026): VERMELHO = o padeiro precisa agir agora
// (batendo há muito tempo · inativa há muito tempo) · AMARELO = parada (não depende dele) · verde batendo ·
// azul livre · cinza aguardando (programação, pesagem, base chegando). Paradas (manutenção / sem carrinho ou forma) e massa de outra linha
// (empréstimo) ficam registradas no banco, com o padeiro (nome + senha de 6 números).
// v2.27.1: cada AÇÃO pede o padeiro e ele SAI sozinho depois da ação. Olhar a tela é livre, sem senha.
// =====================================================================
import { html, useState, useEffect, useRef, useApp, Cabecalho, EtiquetaPendencia, Modal, Campo, Numero, Escolher, Etiqueta, Carregando, Vazio, useAcao, confirmar, avisar, n } from '../ui.js';
import { qtd, num, qu, hojeISO, mensagemErro, pl } from '../util.js';
import { Icone } from '../icones.js';
import { EntrarOperador } from '../entrar-operador.js';
import { itensDaMasseira, emCascata } from '../estrutura.js';
import { FaixaAviso, useAlertaSonoro, avisosPendentes, linhaDoAviso } from '../aviso-producao.js';
import { prazoBatelada, duracaoBatelada, estadoTempo, SeloTempo, useFluxo, semaforos, linhaDaMasseira, saldoLocal, localTipo, tempoTexto, useRelogio, somar, minutos, hora, diaDe } from '../producao-util.js';
import { ModalDevolver, ModalPerderMassa, diaTexto, bases, nq } from '../misturas.js';

const ehFermento = (p) => /ferment/i.test(`${p?.grupo || ''} ${p?.descricao || ''}`);
const ehFarinha = (p) => /farinha/i.test(`${p?.grupo || ''} ${p?.descricao || ''}`);
const SAIR_APOS_MIN = 2;   // rede de segurança: ninguém fica identificado parado no tablet
const ICONE_ESTADO = { parada: null, batendo: 'play', batendo_muito: 'aviso', livre: 'finalizar', inativa: 'aviso', aguardando: 'balanca', chegando: 'caminhao', concluida: 'check', sem_programacao: 'relogio' };
const iconeMasseira = (s) => (s.estado === 'parada' ? (s.parada?.tipo === 'manutencao' ? 'masseira-quebrada' : 'carrinho') : 'masseira');
// título da masseira: "Pão de forma · Masseira 1" (sem repetir quando o nome já começa pela linha)
const tituloMasseira = (dados, m) => {
  const l = dados.mapa.linha.get(linhaDaMasseira(m))?.nome;
  return !l || m.nome.toLowerCase().startsWith(l.toLowerCase()) ? m.nome : `${l} · ${m.nome}`;
};

export function TelaMaceiras() {
  const { dados, podeFazer, papeis, api, recarregar } = useApp();
  const { quiosque } = useApp();
  const soPadeiro = quiosque || ((papeis || []).length === 1 && papeis[0] === 'padeiro');
  const opera = podeFazer('batelada');
  const [operador, setOperador] = useState(null);       // { id, nome, pin }
  const [trocar, setTrocar] = useState(false);
  const pendente = useRef(null);   // o que o padeiro tocou antes de entrar: continua sozinho depois da senha
  const fluxo = useFluxo(hojeISO());
  const agora = useRelogio(20);
  const ultimo = useRef(Date.now());
  useEffect(() => {   // troca rápida: sem uso por alguns minutos, pede o nome de novo
    const marcar = () => { ultimo.current = Date.now(); };
    ['click', 'touchstart', 'keydown'].forEach((e) => document.addEventListener(e, marcar, { passive: true }));
    const t = setInterval(() => { if (operador && Date.now() - ultimo.current > SAIR_APOS_MIN * 60000 && !document.querySelector('.modal-fundo')) setOperador(null); }, 30000);
    return () => { clearInterval(t); ['click', 'touchstart', 'keydown'].forEach((e) => document.removeEventListener(e, marcar)); };
  }, [operador]);
  const [aberta, setAberta] = useState(null);           // id da masseira aberta
  const [iniciar, setIniciar] = useState(null);
  const [finalizar, setFinalizar] = useState(null);   // { bs, depois? }
  const [receber, setReceber] = useState(false);
  const [avulsa, setAvulsa] = useState(false);
  const [devolver, setDevolver] = useState(null);   // v2.43: { programacaoId, nome, data, sobra }
  const [perder, setPerder] = useState(null);       // v2.43: batelada que está batendo
  const [parar, setParar] = useState(null);         // v2.49: { m, tipo }
  const [voltar, setVoltar] = useState(null);       // v2.49: { m, parada }
  const [emprestar, setEmprestar] = useState(null); // v2.49: masseira
  const [pararEmp, setPararEmp] = useState(null);   // v2.49: { m, emprestimo }
  const [ciente, setCiente] = useState(false);   // "Entendi" do aviso: escolher nome + senha
  const sobras = useSobras();
  const avisos = avisosPendentes(dados, 'masseira');
  useAlertaSonoro(opera ? avisos.length : 0);
  const mac = localTipo(dados, 'maceiras');
  const maceiras = dados.maceiras.filter((m) => m.ativa).sort((a, b) => (a.ordem ?? 999) - (b.ordem ?? 999) || a.id - b.id);
  if (!mac) return html`<${Vazio} texto="Cadastre o local Produção Masseiras em Configurações." />`;
  if (!fluxo) return html`<${Carregando} texto="Carregando a produção de hoje…" />`;

  const hoje = hojeISO();
  // v2.43: envio AGENDADO só aparece a partir das 00:00 do dia da produção (o banco também só deixa receber nesse dia)
  const chegando = dados.transferencias.filter((t) => t.situacao === 'enviada' && t.destino_id === mac.id && (!t.liberar_em || t.liberar_em <= hoje));
  const qChegando = dados.transfItens.filter((i) => chegando.some((t) => t.id === i.transferencia_id)).reduce((s, i) => s + Number(i.quantidade), 0);
  // bateladas batendo agora (as de hoje e as esquecidas de ontem)
  const emProd = fluxo.bateladas.filter((b) => b.situacao === 'em_producao').sort((a, b) => String(a.iniciada_em).localeCompare(String(b.iniciada_em)));
  const sair = () => setOperador(null);   // depois de cada ação o padeiro sai (a próxima pede a senha de novo)
  const exigir = (f) => () => { if (!opera) return avisar('Só o padeiro (ou o PCP) opera esta tela.', 'aviso'); if (!operador) { pendente.current = f; return setTrocar(true); } f(); };
  const exigirAcao = (f) => exigir2(opera, operador, setTrocar, f, pendente);
  const sems = semaforos(dados, maceiras, fluxo.fluxo, fluxo.bateladas, agora);
  const blocos = blocosDasLinhas(dados, maceiras, fluxo.fluxo.filter((l) => l.data === hoje));
  const mAberta = aberta && dados.mapa.maceira.get(aberta);

  // v2.49 (premissa de 17/12): "Chegando da pesagem" é ETIQUETA DE PENDÊNCIA ao lado do título (nada de faixa);
  // só aparece quando chegou base. "Saída avulsa" fica à direita do título, como botão discreto.
  // v2.49 (mudança na resposta 2, dono 18/12): sem a faixa "Masseiras em produção" no topo; finalizar SÓ pela
  // masseira (o pop-up abre com FINALIZAR BATELADA no topo; o quadrado mostra "Batendo · N min" + quem iniciou).
  const etiquetaChegando = chegando.length > 0 && html`<${EtiquetaPendencia} cor="azul" icone="caminhao" numero=${num(qChegando, 0)}
    texto=${`${qChegando === 1 ? 'base chegando' : 'bases chegando'} da pesagem`} acao="Receber" aoTocar=${exigir(() => setReceber(true))} />`;
  return html`<${Cabecalho} titulo="Produção Masseiras" semVoltar=${soPadeiro} semTrilha=${soPadeiro} pendencias=${etiquetaChegando}>
    <button class="btn btn-discreto lm-atalho" onClick=${exigir(() => setAvulsa(true))}><${Icone} nome="saidas" tam=${20} /> Saída avulsa</button>
  </${Cabecalho}>
  <div class="maceiras-tela">
    ${sobras.length > 0 && html`<section class="sobra-ontem" aria-labelledby="tit-sobra">
      <div class="so-cab"><span class="so-ico" aria-hidden="true"><${Icone} nome="aviso" tam=${26} /></span>
        <div><h2 id="tit-sobra">Sobra de ontem: devolva para a pesagem</h2><p>Estas bases eram de ontem e não podem ser batidas hoje.</p></div></div>
      <div class="so-lista">${sobras.map((x) => { const nome = dados.mapa.ficha.get(x.ficha_id)?.nome || 'Massa'; return html`<div class="so-item" key=${x.programacao_id}>
        <div class="so-info"><b>${nome} · <span class="so-qtd">${bases(x.sobra)}</span></b>
          <small>${x.situacao === 'cancelada' ? `Programação cancelada (${diaTexto(x.data)})` : `Produção de ${diaTexto(x.data)}`}${x.recebido_em ? ` · recebido ${diaLocalTexto(x.recebido_em)} às ${hora(x.recebido_em)}` : ''}</small></div>
        <button type="button" class="btn btn-amarelo so-botao" onClick=${exigir(() => setDevolver({ programacaoId: x.programacao_id, nome, data: x.data, sobra: Number(x.sobra) }))}>
          <${Icone} nome="devolver" tam=${24} /> Devolver</button></div>`; })}</div>
    </section>`}
    ${avisos.length > 0 && html`<${FaixaAviso} avisos=${avisos} setor="masseira" podeConfirmar=${opera} esperando="Aguardando o padeiro confirmar no tablet." aoEntendi=${() => setCiente(true)} />`}
    ${!opera && html`<p class="nota lm-so-ver">Visualização: só o padeiro (ou o PCP) inicia bateladas nesta tela.</p>`}

    ${!maceiras.length && html`<${Vazio} texto="Nenhuma masseira cadastrada. Cadastre em Cadastros › Masseiras e operadores." />`}
    <div class="lm-blocos">${blocos.map((bl) => html`<${BlocoLinha} key=${bl.l?.id || 'sem'} bl=${bl} sems=${sems} fluxo=${fluxo} agora=${agora}
      mudou=${avisos.some((a) => linhaDoAviso(dados, a) === (bl.l?.id ?? null))} aoAbrir=${(m) => setAberta(m.id)} />`)}</div>
    <p class="nota lm-legenda"><span class="leg s-vermelho">precisa agir agora (finalize ou inicie)</span><span class="leg s-verde">batendo</span><span class="leg s-azul">livre, pode iniciar</span><span class="leg s-amarelo">parada</span><span class="leg s-cinza">aguardando</span><span>Toque na masseira para ver a fila.</span></p>
    ${api.modo === 'demo' && html`<${DemoEstados} />`}

    ${mAberta && html`<${MaceiraAberta} m=${mAberta} s=${sems.get(mAberta.id)} fluxo=${fluxo} agora=${agora} opera=${opera} aoFechar=${() => setAberta(null)}
      aoIniciar=${exigirAcao((p) => {
        const abertas = emProd.filter((b) => b.maceira_id === mAberta.id);
        if (abertas.length) setFinalizar({ bs: abertas, depois: () => setIniciar({ prog: p, maceira: mAberta }) });
        else setIniciar({ prog: p, maceira: mAberta });
      })}
      aoFinalizar=${exigirAcao((bs) => setFinalizar({ bs }))} aoPerder=${exigirAcao((b) => setPerder(b))}
      aoParar=${(tipo) => exigirAcao(() => setParar({ m: mAberta, tipo }))()}
      aoVoltar=${(parada) => exigirAcao(() => setVoltar({ m: mAberta, parada }))()}
      aoEmprestar=${() => exigirAcao(() => setEmprestar(mAberta))()}
      aoPararEmprestimo=${(e) => exigirAcao(() => setPararEmp({ m: mAberta, emprestimo: e }))()}
      operador=${operador} exigirAcao=${exigirAcao} aoTerminarAcao=${sair} />`}
    ${finalizar && html`<${FinalizarBatelada} bs=${finalizar.bs} operador=${operador} antes=${!!finalizar.depois}
      aoFechar=${(ok) => { const d = finalizar.depois; setFinalizar(null); if (ok && d) d(); else sair(); }} />`}
    ${iniciar && html`<${IniciarBatelada} prog=${iniciar.prog} maceira=${iniciar.maceira} operador=${operador} fluxo=${fluxo} agora=${agora}
      aoFechar=${(ok) => { setIniciar(null); sair(); if (ok) setAberta(null); }} />`}
    ${receber && html`<${ReceberMisturas} chegando=${chegando} operador=${operador} aoFechar=${() => { setReceber(false); sair(); }} />`}
    ${avulsa && html`<${SaidaAvulsaPadeiro} operador=${operador} aoFechar=${() => { setAvulsa(false); sair(); }} />`}
    ${devolver && html`<${ModalDevolver} ...${devolver} operador=${operador} aoFechar=${() => { setDevolver(null); sair(); }} />`}
    ${perder && html`<${ModalPerderMassa} batelada=${perder} nome=${dados.mapa.ficha.get(perder.ficha_id)?.nome} masseira=${dados.mapa.maceira.get(perder.maceira_id)?.nome || 'masseira'}
      operador=${operador} aoFechar=${() => { setPerder(null); sair(); }} />`}
    ${parar && html`<${ModalParada} m=${parar.m} tipo=${parar.tipo} sems=${sems} operador=${operador} aoFechar=${() => { setParar(null); sair(); }} />`}
    ${voltar && html`<${ModalVoltar} m=${voltar.m} parada=${voltar.parada} operador=${operador} aoFechar=${() => { setVoltar(null); sair(); }} />`}
    ${emprestar && html`<${ModalEmprestimo} m=${emprestar} fluxo=${fluxo} operador=${operador}
      aoFechar=${(prog) => { const m = emprestar; setEmprestar(null); if (prog) setIniciar({ prog: { ...prog, maceira_destino: m.id }, maceira: m }); else sair(); }} />`}
    ${pararEmp && html`<${ModalPararEmprestimo} ...${pararEmp} operador=${operador} aoFechar=${() => { setPararEmp(null); sair(); }} />`}
    ${/* telas de nome + senha por ÚLTIMO: abrem por cima de qualquer janela */''}
    ${trocar && html`<${EntrarOperador} aoFechar=${() => { pendente.current = null; setTrocar(false); }}
      aoEntrar=${(o) => { setOperador(o); setTrocar(false); ultimo.current = Date.now(); const f = pendente.current; pendente.current = null; if (f) setTimeout(f, 0); }} />`}
    ${ciente && html`<${EntrarOperador} titulo="Quem viu o aviso?" aoFechar=${() => setCiente(false)}
      aoEntrar=${async (o) => { const r = await confirmarAvisos({ api, recarregar }, o, avisos); if (r !== null) setCiente(false); }} />`}
  </div>`;
}

// blocos: um por linha ativa que tem masseira (ou programação hoje); por último "Sem linha"
function blocosDasLinhas(dados, maceiras, hoje) {
  const r = [];
  const ordemLinha = (l) => Math.min(...maceiras.filter((m) => linhaDaMasseira(m) === l.id).map((m) => m.ordem ?? 999), 999);
  [...dados.linhas].filter((l) => maceiras.some((m) => linhaDaMasseira(m) === l.id) || hoje.some((x) => x.linha_id === l.id))
    .sort((a, b) => ordemLinha(a) - ordemLinha(b) || a.id - b.id)
    .forEach((l) => r.push({ l, macs: maceiras.filter((m) => linhaDaMasseira(m) === l.id), progs: hoje.filter((x) => x.linha_id === l.id) }));
  const semMac = maceiras.filter((m) => linhaDaMasseira(m) == null); const semProg = hoje.filter((x) => x.linha_id == null);
  if (semMac.length || semProg.length) r.push({ l: null, macs: semMac, progs: semProg });
  return r;
}
// quantas bateladas cada masseira bateu destas programações hoje: [[masseira, n], …]
function porMasseira(dados, bateladas, progIds) {
  const hoje = hojeISO(); const m = new Map();
  bateladas.filter((b) => progIds.has(b.programacao_id) && b.situacao !== 'cancelada' && diaDe(b.iniciada_em) === hoje)
    .forEach((b) => m.set(b.maceira_id, (m.get(b.maceira_id) || 0) + 1));
  return [...m.entries()].map(([id, q]) => [dados.mapa.maceira.get(id), q]).sort((a, b) => (a[0]?.ordem ?? 999) - (b[0]?.ordem ?? 999));
}

function BlocoLinha({ bl, sems, fluxo, agora, mudou, aoAbrir }) {
  const { dados } = useApp();
  const programado = somar(bl.progs, 'programado');
  const batido = somar(bl.progs, 'iniciado');
  // "Na fila" (decisão 005, item 12): bases JÁ RECEBIDAS na masseira esperando bater (nunca "o que falta" nem a pesagem)
  const naFila = somar(bl.progs, 'pronto');
  const pct = programado > 0 ? Math.min(Math.round((batido / programado) * 100), 100) : 0;
  const quem = porMasseira(dados, fluxo.bateladas, new Set(bl.progs.map((x) => x.programacao_id)));
  const deFora = quem.some(([m]) => m && linhaDaMasseira(m) !== (bl.l?.id ?? null));
  const nome = bl.l ? bl.l.nome : 'Sem linha';
  return html`<section class=${'lm-bloco' + (bl.l ? '' : ' sem')} aria-labelledby=${'lm-tit-' + (bl.l?.id || 'sem')}>
    <header class="lm-cab">
      <h2 class="lm-nome" id=${'lm-tit-' + (bl.l?.id || 'sem')}><${Icone} nome="linhas" tam=${24} /> ${nome}</h2>
      ${mudou && html`<span class="lm-mudou"><${Icone} nome="aviso" tam=${16} /> MUDANÇA</span>`}
      ${!bl.l && html`<p class="lm-sem-txt">Masseira ou produção sem linha: avise o PCP.</p>`}
      ${programado > 0 ? html`
        <p class="lm-prog">Programado <b>${nq(programado)}</b></p>
        <div class="lm-barra" role="img" aria-label=${`${pct}% já batido`}><i style=${{ width: `${pct}%` }}></i></div>
        <p class="lm-pct">${pct}% já batido</p>
        <div class="lm-nums">
          <div class="lm-num verde"><small>Já batido</small><b>${nq(batido)}</b></div>
          <div class="lm-num"><small>Na fila</small><b>${nq(naFila)}</b></div>
        </div>
        ${deFora && html`<p class="lm-quem">${quem.map(([m, q]) => `${m?.nome || 'Masseira'}: ${q}`).join(' · ')}</p>`}`
      : html`<p class="lm-prog">Nada programado hoje</p>`}
    </header>
    ${bl.macs.length ? html`<div class="lm-grade">${bl.macs.map((m) => html`<${Quadrado} key=${m.id} m=${m} s=${sems.get(m.id)} agora=${agora} aoAbrir=${aoAbrir} />`)}</div>`
      : html`<p class="nota lm-sem-mac">Nenhuma masseira nesta linha.</p>`}
  </section>`;
}

// texto do quadrado em 3 linhas curtas: estado · detalhe · tempo
const semQuebra = (t) => String(t).replace(/ /g, '\u00a0');   // "12 min" nunca se parte
function textoEstado(dados, s) {
  switch (s.estado) {
    case 'batendo': return [`Batendo · ${semQuebra(tempoTexto(s.min))}`, dados.mapa.ficha.get(s.batendo.ficha_id)?.nome,
      dados.mapa.operador.get(s.batendo.b?.operador_id)?.nome || ''];
    case 'batendo_muito': return ['Batendo há muito tempo', dados.mapa.ficha.get(s.batendo.ficha_id)?.nome, `${semQuebra(tempoTexto(s.min))} · Finalize`];
    case 'livre': return ['Livre', 'pode iniciar', `livre há ${tempoTexto(s.min)}`];
    case 'inativa': return ['Inativa há muito tempo', '', `${semQuebra(tempoTexto(s.min))} · Inicie`];
    case 'parada': return ['Parada', s.parada?.tipo === 'manutencao' ? 'manutenção' : 'sem carrinho ou forma', `há ${tempoTexto(s.min)}`];
    case 'aguardando': return ['Aguardando', 'pesagem', ''];
    case 'chegando': return ['Base chegando', 'receba', ''];
    case 'concluida': return ['Concluída', 'tudo batido', ''];
    default: return s.linha == null ? ['Sem linha', 'avise o PCP', ''] : ['Aguardando', 'programação', ''];
  }
}
function Quadrado({ m, s, aoAbrir }) {
  const { dados } = useApp();
  const fEmp = s.emprestimo && dados.mapa.ficha.get(s.emprestimo.ficha_id)?.nome;
  const icoEstado = s.estado === 'batendo' || s.estado === 'batendo_muito' ? null : ICONE_ESTADO[s.estado];   // batendo: o texto precisa do espaço
  const [t, sub, tempo] = textoEstado(dados, s);
  // v2.49 (dono 18/12 + chat 21/12): entre o tempo e a tolerância da receita → linha discreta, sem botão (finalizar é no pop-up)
  const prontaFinalizar = s.estado === 'batendo' && s.prontaFinalizar;
  const agir = s.estado === 'batendo_muito' || s.estado === 'inativa';
  return html`<button type="button" class=${'lm-mac s-' + s.cor} onClick=${() => aoAbrir(m)} aria-label=${`${m.nome}: ${t}${sub ? ', ' + sub : ''}${tempo ? ', ' + tempo : ''}${prontaFinalizar ? ', pronta para finalizar?' : ''}. ${s.abertas.length ? 'Toque para finalizar a batelada.' : 'Toque para ver a fila.'}`}>
    <span class="lm-mac-ico" aria-hidden="true"><${Icone} nome=${iconeMasseira(s)} tam=${40} /></span>
    <b class="lm-mac-nome">${m.nome}</b>
    <span class="lm-mac-estado">${icoEstado && html`<${Icone} nome=${icoEstado} tam=${18} />`}<span>${t}</span></span>
    ${sub && html`<span class="lm-mac-massa">${sub}</span>`}
    ${tempo && html`<span class=${'lm-mac-tempo' + (agir ? ' agir' : '')}>${tempo}</span>`}
    ${prontaFinalizar && html`<span class="lm-mac-pronta">Pronta para finalizar?</span>`}
    ${fEmp && html`<span class="lm-emp-tag"><${Icone} nome="trocar" tam=${14} /> De outra linha · ${fEmp}</span>`}
  </button>`;
}

// SÓ NO MODO DEMONSTRAÇÃO: monta uma masseira em cada estado das novas cores (o arquivo nem é carregado no site oficial)
function DemoEstados() {
  const { api, recarregar } = useApp();
  const [ocupado, setOcupado] = useState(false);
  async function montar() {
    setOcupado(true);
    try {
      const { montarEstados } = await import('../demo/estados-masseiras.js');
      const erros = await montarEstados(api);
      await recarregar(true);
      if (erros.length) avisar(`Alguns passos não deram certo (${erros.length}). Use "reiniciar dados" no topo e tente de novo. ${erros[0]}`, 'erro');
      else avisar('Pronto: uma masseira em cada estado.');
    } catch (e) { avisar(mensagemErro(e), 'erro'); } finally { setOcupado(false); }
  }
  return html`<div class="demo-estados" role="group" aria-label="Demonstração">
    <span><b>Demonstração:</b> ver uma masseira em cada estado (batendo, batendo há muito tempo, livre, inativa, paradas e aguardando).</span>
    <button type="button" class="btn btn-sec" disabled=${ocupado} onClick=${montar}><${Icone} nome="masseira" tam=${18} /> ${ocupado ? 'Montando…' : 'Montar os 9 estados'}</button>
  </div>`;
}

// v2.43: o que a masseira recebeu e não bateu nem devolveu, de dia que passou (ou de programação cancelada)
function useSobras() {
  const { api, dados } = useApp();
  const [l, setL] = useState([]);
  useEffect(() => {
    let vivo = true;
    api.rpc('sobras_masseira').then((r) => { if (vivo) setL((r || []).filter((x) => x.data < hojeISO() || x.situacao === 'cancelada')); }).catch(() => { if (vivo) setL([]); });
    return () => { vivo = false; };
  }, [dados.carregadoEm]);
  return l;
}
const DIAS_S = ['domingo', 'segunda', 'terça', 'quarta', 'quinta', 'sexta', 'sábado'];
function diaLocalTexto(ts) {
  const d = diaDe(ts); const h = hojeISO();
  const dt = new Date(d + 'T12:00:00');
  const dm = `${String(dt.getDate()).padStart(2, '0')}/${String(dt.getMonth() + 1).padStart(2, '0')}`;
  return d === h ? 'hoje' : `${diaTexto(d).startsWith('ontem') ? 'ontem, ' : ''}${DIAS_S[dt.getDay()]} ${dm}`;
}
async function confirmarAvisos({ api, recarregar }, o, avisos) {
  try {
    await api.rpc('confirmar_avisos_producao', { p: { ids: avisos.map((a) => a.id), operador_id: o.id, pin: o.pin } });
    avisar(`Obrigado, ${o.nome.split(' ')[0]}! Aviso confirmado.`);
    await recarregar(true);
    return true;
  } catch (e) { avisar(mensagemErro(e), 'erro'); return null; }
}
// Ordem que vale NA PRÁTICA no tablet: primeiro o que já tem a BASE aqui na masseira (na ordem do PCP),
// depois o que está chegando, depois o que ainda está na pesagem; o que já foi todo iniciado vai para o fim.
const etapaFila = (l) => (l.iniciado >= l.programado ? 3 : l.pronto > 0 ? 0 : l.a_caminho > 0 ? 1 : 2);
const pri = (l) => l.prioridade ?? 999;
// junta lançamentos da mesma massa (e mesma receita) da fila, na posição do 1º
const agruparFila = (fila, dados) => { const m = new Map(); fila.forEach((l) => { const pg = dados.programacoes.find((x) => x.id === l.programacao_id) || l; const k = `${pg.ficha_id}|${JSON.stringify(pg.itens_alterados || null)}`; m.set(k, [...(m.get(k) || []), l]); }); return [...m.values()]; };
const CAMPOS_SOMA = ['programado', 'pronto', 'a_caminho', 'a_pesar', 'na_pesagem', 'finalizado', 'devolvido', 'perdido', 'iniciado', 'recebido'];
const somarFila = (g) => (g.length === 1 ? g[0] : { ...g[0], ...Object.fromEntries(CAMPOS_SOMA.map((c) => [c, g.reduce((t, x) => t + (Number(x[c]) || 0), 0)])) });
const filaReal = (progs) => progs.filter((l) => !l.finalizada).sort((a, b) => etapaFila(a) - etapaFila(b) || pri(a) - pri(b));

const exigir2 = (opera, operador, setTrocar, f, pendente) => (...a) => { if (!opera) return avisar('Só o padeiro (ou o PCP) opera esta tela.', 'aviso'); if (!operador) { if (pendente) pendente.current = () => f(...a); return setTrocar(true); } return f(...a); };

// ------------------------- masseira aberta: fila da LINHA -------------------------
function MaceiraAberta({ m, s, fluxo, agora, opera, aoFechar, aoIniciar, aoFinalizar, aoPerder, aoParar, aoVoltar, aoEmprestar, aoPararEmprestimo, operador, exigirAcao, aoTerminarAcao }) {
  const { dados } = useApp();
  const nomeOp = (id) => dados.mapa.operador.get(id)?.nome || '';
  const [acao, setAcao] = useState(null);
  const [foraOrdem, setForaOrdem] = useState(null);   // produção escolhida que não é a 1ª da fila
  const hoje = hojeISO();
  const parada = s.parada;
  const fila = filaReal(s.progs);
  const filaEmp = filaReal(s.progsEmp).filter((l) => etapaFila(l) < 3);
  const fEmp = s.emprestimo && dados.mapa.ficha.get(s.emprestimo.ficha_id);
  // "FAZER AGORA" = a 1ª (ordem do PCP) que já tem a base aqui (a mesma regra do banco)
  const primeira = fila.find((l) => etapaFila(l) === 0);
  const naOrdem = (l) => !primeira || l.programacao_id === primeira.programacao_id || (etapaFila(l) === 1 && pri(l) < pri(primeira));
  const iniciar = (l, extra, emp) => (emp || naOrdem(l) ? aoIniciar({ ...l, maceira_destino: m.id, ...extra }) : setForaOrdem({ l, extra }));
  const linhaNome = dados.mapa.linha.get(s.linha)?.nome;
  const icoEstado = ICONE_ESTADO[s.estado];
  const detalhe = s.estado === 'batendo' ? `há ${tempoTexto(s.min)}` : s.estado === 'parada' ? `desde ${hora(parada.inicio)} (há ${tempoTexto(s.min)})`
    : s.estado === 'batendo_muito' || s.estado === 'inativa' ? `${tempoTexto(s.min)} · ${s.acao}`
    : s.estado === 'livre' ? `livre há ${tempoTexto(s.min)}` : '';

  const itemFila = (g, i, emp) => {
    // lançamentos da MESMA massa aparecem somados; as ações usam o lançamento certo
    const l = somarFila(g);
    const f = dados.mapa.ficha.get(l.ficha_id);
    const podeIniciar = l.pronto > 0 && !parada;
    const comPronto = g.find((x) => x.pronto > 0); const comCaminho = g.find((x) => x.a_caminho > 0);
    const agoraEsta = !emp && primeira && g.some((x) => x.programacao_id === primeira.programacao_id);
    const ids = new Set(g.map((x) => x.programacao_id));
    const quem = porMasseira(dados, fluxo.bateladas, ids);
    const naFila = Number(l.pronto || 0);   // bases já recebidas esperando bater (decisão 005, itens 12 e 14)
    const passaNaFrente = !emp && !!primeira && etapaFila(l) > 0 && etapaFila(l) < 3 && pri(l) < pri(primeira);
    return html`<div class=${'lm-fila-item' + (podeIniciar ? ' pronto' : '') + (agoraEsta ? ' agora' : '') + (emp ? ' emp' : '')} key=${(emp ? 'e' : '') + l.programacao_id}>
      <div class="lm-fila-pos" aria-label=${emp ? 'Massa de outra linha' : `${i + 1}º da fila`}>${emp ? html`<${Icone} nome="trocar" tam=${22} />` : `${i + 1}º`}</div>
      <div class="lm-fila-info">
        ${emp && html`<span class="lm-emp-tag"><${Icone} nome="trocar" tam=${14} /> De outra linha · ${dados.mapa.linha.get(l.linha_id)?.nome || 'linha não informada'}</span>`}
        ${agoraEsta && html`<span class="fila-agora"><${Icone} nome="play" tam=${16} /> FAZER AGORA</span>`}
        <b class="lm-fila-nome">${f?.nome}</b>
        ${passaNaFrente && html`<span class="fila-prioridade"><${Icone} nome="aviso" tam=${16} /> PRIORIDADE: quando a base chegar, faça antes</span>`}
        <p class="lm-fila-nums">Programado <b>${nq(l.programado)}</b> · Já batido <b>${nq(l.iniciado)}</b>${quem.length ? html` <small>(${quem.map(([mm, q]) => `${mm?.nome || 'Masseira'}: ${q}`).join(' · ')})</small>` : ''} · Na fila <b>${nq(naFila)}</b></p>
        <p class="lm-fila-base">${l.a_caminho > 0 ? html`<span class="lm-base">${bases(l.a_caminho)} a caminho</span>` : ''}
          ${l.devolvido > 0 ? html`<span class="lm-base perda">${nq(l.devolvido)} devolvidas</span>` : ''}</p>
      </div>
      <div class="lm-fila-acoes">
        ${podeIniciar ? html`<button class="btn btn-azul btn-gigante" disabled=${!opera} onClick=${() => iniciar(comPronto, {}, emp)}><${Icone} nome="play" tam=${20} /> Iniciar</button>`
          : !parada && l.a_caminho > 0 ? html`<button class="btn btn-azul-contorno btn-gigante" disabled=${!opera} onClick=${() => iniciar(comCaminho, { receber: true }, emp)}>Receber e iniciar</button>`
          : html`<span class="fila-espera">${l.iniciado >= l.programado ? 'Tudo batido ✔' : parada ? 'Masseira parada' : 'Aguardando a pesagem'}</span>`}
        ${opera && l.pronto > 0 && !emp && html`<button type="button" class="btn btn-discreto" onClick=${exigirAcao(() => setAcao(comPronto))}><${Icone} nome="devolver" tam=${18} /> Devolver</button>`}
      </div>
    </div>`;
  };

  // "Hoje nesta masseira": bateladas, paradas e massas de outra linha, do mais novo para o mais antigo
  const bats = fluxo.bateladas.filter((b) => b.maceira_id === m.id && b.situacao !== 'cancelada' && diaDe(b.iniciada_em) === hoje)
    .sort((a, b) => String(a.iniciada_em).localeCompare(String(b.iniciada_em)));
  const eventos = [
    ...bats.map((b, i) => ({ k: `b${b.id}`, t: b.iniciada_em, tipo: 'batelada', b, n: i + 1 })),
    ...(dados.paradas || []).filter((p) => p.maceira_id === m.id && (diaDe(p.inicio) === hoje || !p.fim)).map((p) => ({ k: `p${p.id}`, t: p.inicio, tipo: 'parada', p })),
    ...(dados.emprestimos || []).filter((e) => e.maceira_id === m.id && (diaDe(e.inicio) === hoje || !e.fim)).map((e) => ({ k: `e${e.id}`, t: e.inicio, tipo: 'emp', e })),
  ].sort((a, b) => String(b.t).localeCompare(String(a.t)));

  return html`<${Modal} titulo=${tituloMasseira(dados, m)} icone=${html`<${Icone} nome=${iconeMasseira(s)} tam=${28} />`} aoFechar=${aoFechar} largo classe="modal-titulo-centro">
    <div class=${'lm-faixa s-' + s.cor}>${icoEstado ? html`<${Icone} nome=${icoEstado} tam=${22} />` : html`<${Icone} nome=${iconeMasseira(s)} tam=${22} />`}
      <b>${s.estado === 'batendo' ? (s.prontaFinalizar ? 'Batendo · Pronta para finalizar?' : 'Batendo') : s.rotulo}</b>${detalhe ? html`<span>${detalhe}</span>` : ''}</div>

    ${s.abertas.length > 0 && html`<div class="lm-batendo lm-batendo-topo">
      <button class="ep-botao" disabled=${!opera} onClick=${() => aoFinalizar(s.abertas)}><${Icone} nome="finalizar" tam=${28} /> FINALIZAR BATELADA</button>
      ${s.abertas.map((b) => html`<div class="lm-batendo-item" key=${b.id}><span><b>${dados.mapa.ficha.get(b.ficha_id)?.nome}</b>${b.emprestimo_id ? ' (de outra linha)' : ''}
        <small>começou ${hora(b.iniciada_em)}${b.operador_id ? ` · ${nomeOp(b.operador_id)}` : ''}</small></span>
        <${SeloTempo} estado=${estadoTempo(duracaoBatelada(b, agora), prazoBatelada(dados, b.ficha_id, m))} min=${duracaoBatelada(b, agora)} /></div>`)}
      <button type="button" class="btn btn-discreto" disabled=${!opera} onClick=${() => aoPerder(s.abertas[0])}><${Icone} nome="lixeira" tam=${16} /> Perda da massa</button>
    </div>`}

    ${parada && html`<div class="lm-parada">
      <p><b>${parada.tipo === 'manutencao' ? 'Parada para manutenção.' : 'Parada por falta de carrinho ou forma.'}</b>
        ${parada.tipo === 'manutencao' ? (parada.sabe_motivo ? ` O que aconteceu: ${parada.motivo_texto}` : ' A máquina parou (sem motivo informado).') : ' É só esperar liberar.'}</p>
      <p>Ninguém inicia batelada nesta masseira até ela voltar.</p>
      ${opera && html`<button class="btn btn-pri btn-gigante btn-bloco" onClick=${() => aoVoltar(parada)}><${Icone} nome="finalizar" tam=${24} />
        ${parada.tipo === 'manutencao' ? 'A máquina voltou a funcionar' : 'Voltar a produzir'}</button>`}
    </div>`}


    ${s.emprestimo && html`<section class="lm-emp" aria-label="Massa de outra linha">
      <h3><${Icone} nome="trocar" tam=${20} /> Massa de outra linha: ${fEmp?.nome}</h3>
      ${filaEmp.length ? html`<div class="lm-fila">${agruparFila(filaEmp, dados).map((g, i) => itemFila(g, i, true))}</div>`
        : html`<p class="nota">Esta massa não tem mais nada para bater hoje.</p>`}
      ${opera && html`<button type="button" class="btn btn-discreto" onClick=${() => aoPararEmprestimo(s.emprestimo)}><${Icone} nome="voltar" tam=${18} /> Parar de fazer esta massa</button>`}
    </section>`}

    <h3 class="lm-sub">Fila da linha ${linhaNome || ''}</h3>
    ${s.linha == null ? html`<p class="nota">Esta masseira está sem linha no cadastro: avise o PCP.</p>`
      : !fila.length ? html`<${Vazio} texto="Nada programado para esta linha hoje." />`
      : html`<div class="lm-fila">${agruparFila(fila, dados).map((g, i) => itemFila(g, i, false))}</div>`}

    <h3 class="lm-sub">Hoje nesta masseira</h3>
    ${eventos.length ? html`<ul class="lm-hoje">${eventos.slice(0, 20).map((ev) => {
      if (ev.tipo === 'batelada') {
        const b = ev.b;
        return html`<li key=${ev.k} class=${'lm-ev ' + b.situacao}><b>Batelada ${ev.n}</b> · ${hora(b.iniciada_em)}–${b.finalizada_em ? hora(b.finalizada_em) : 'batendo'} · ${dados.mapa.ficha.get(b.ficha_id)?.nome}${b.emprestimo_id ? html` · <span class="lm-emp-tag peq">de outra linha</span>` : ''} · ${nomeOp(b.operador_id)}</li>`;
      }
      if (ev.tipo === 'parada') {
        const p = ev.p;
        return html`<li key=${ev.k} class="lm-ev parada"><b>${p.tipo === 'manutencao' ? 'Parada: manutenção' : 'Parada: sem carrinho ou forma'}</b> · ${hora(p.inicio)}–${p.fim ? hora(p.fim) : 'agora'}${p.motivo_texto ? ` · ${p.motivo_texto}` : ''}${p.aberta_operador_id ? ` · ${nomeOp(p.aberta_operador_id)}` : ''}</li>`;
      }
      const e = ev.e;
      return html`<li key=${ev.k} class="lm-ev emp"><b>Massa de outra linha</b> · ${dados.mapa.ficha.get(e.ficha_id)?.nome} · ${hora(e.inicio)}–${e.fim ? hora(e.fim) : 'agora'} · ${MOTIVO_EMP[e.motivo_codigo] || ''}${e.motivo_codigo === 'outro' && e.motivo_texto ? `: ${e.motivo_texto}` : ''}</li>`;
    })}</ul>` : html`<p class="nota">Nada feito hoje nesta masseira.</p>`}

    ${opera && !parada && html`<div class="lm-rodape" role="group" aria-label="Outras ações">
      ${!s.emprestimo && html`<button type="button" class="btn btn-discreto" onClick=${aoEmprestar}><${Icone} nome="trocar" tam=${20} /> Fazer massa de outra linha</button>`}
      <button type="button" class="btn btn-discreto" onClick=${() => aoParar('falta_carrinho_forma')}><${Icone} nome="carrinho" tam=${20} /> Parada: sem carrinho ou forma</button>
      <button type="button" class="btn btn-discreto" onClick=${() => aoParar('manutencao')}><${Icone} nome="masseira-quebrada" tam=${20} /> Parada: manutenção</button>
    </div>`}

    ${acao && operador && html`<${ModalDevolver} programacaoId=${acao.programacao_id} nome=${dados.mapa.ficha.get(acao.ficha_id)?.nome} data=${acao.data} sobra=${Number(acao.pronto)}
      operador=${operador} aoFechar=${() => { setAcao(null); aoTerminarAcao(); }} />`}
    ${foraOrdem && html`<${Modal} semProtecao titulo="Atenção: esta não é a 1ª da fila" aoFechar=${() => setForaOrdem(null)}>
      <div class="fora-ordem">
        <p>A 1ª da fila agora é <b>${dados.mapa.ficha.get(primeira?.ficha_id)?.nome}</b>.</p>
        <p>Você escolheu <b>${dados.mapa.ficha.get(foraOrdem.l.ficha_id)?.nome}</b>.</p>
        <p class="fo-pergunta">Você <b>já colocou os ingredientes</b> na masseira?</p>
        <button class="btn btn-pri btn-gigante btn-bloco" onClick=${() => { const x = foraOrdem; setForaOrdem(null); aoIniciar({ ...x.l, maceira_destino: m.id, ...x.extra }); }}>
          SIM, iniciar mesmo assim</button>
        <button class="btn btn-sec btn-gigante btn-bloco" onClick=${() => setForaOrdem(null)}>NÃO, voltar</button>
        <p class="nota">Fica registrado que foi iniciada fora da ordem. O engenheiro acompanha.</p>
      </div></${Modal}>`}
  </${Modal}>`;
}
const MOTIVO_EMP = { quebrou: 'outra masseira quebrou', aumentar: 'aumentar a produção', outro: 'outro motivo' };

// ------------------------- PARADA (manutenção / sem carrinho ou forma) -------------------------
function ModalParada({ m, tipo, sems, operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const manut = tipo === 'manutencao';
  const [sabe, setSabe] = useState(null);       // manutenção: true = vai escrever, false = não sabe
  const [texto, setTexto] = useState('');
  const linha = linhaDaMasseira(m);
  const daLinha = dados.maceiras.filter((x) => x.ativa && (x.id === m.id || (linha != null && linhaDaMasseira(x) === linha)) && sems.get(x.id)?.estado !== 'parada')
    .sort((a, b) => (a.ordem ?? 999) - (b.ordem ?? 999));
  const [marcadas, setMarcadas] = useState(() => daLinha.map((x) => x.id));
  const agoraTxt = new Date().toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
  async function ok() {
    if (manut && sabe === null) return avisar('Diga se você sabe o que aconteceu.', 'erro');
    if (manut && sabe && texto.trim().length < 3) return avisar('Escreva o que aconteceu.', 'erro');
    if (!manut && !marcadas.length) return avisar('Marque as masseiras que vão parar.', 'erro');
    const r = await executar(() => api.rpc('abrir_parada_masseira', { p: { maceiras: manut ? [m.id] : marcadas, tipo, sabe_motivo: manut ? sabe : null,
      motivo_texto: manut && sabe ? texto.trim() : null, operador_id: operador.id, pin: operador.pin } }),
      manut ? `${m.nome} parada para manutenção. A engenharia foi avisada.` : `${pl(marcadas.length, 'masseira parada', 'masseiras paradas')} por falta de carrinho ou forma.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} semProtecao titulo=${manut ? `Parar a masseira ${m.nome} para manutenção?` : 'Parar por falta de carrinho ou forma?'}
    icone=${html`<${Icone} nome=${manut ? 'masseira-quebrada' : 'carrinho'} tam=${28} />`} aoFechar=${aoFechar}>
    <div class="lm-pop">
      ${manut ? html`<p class="lm-pop-txt">A parada começa agora, às <b>${agoraTxt}</b>. Ninguém inicia batelada nesta masseira até ela voltar.</p>
        <fieldset class="lm-escolha"><legend>Você sabe o que aconteceu?</legend>
          <button type="button" class=${'btn btn-gigante btn-bloco ' + (sabe === true ? 'btn-azul' : 'btn-sec')} aria-pressed=${sabe === true} onClick=${() => setSabe(true)}>Sim, vou escrever</button>
          <button type="button" class=${'btn btn-gigante btn-bloco ' + (sabe === false ? 'btn-azul' : 'btn-sec')} aria-pressed=${sabe === false} onClick=${() => setSabe(false)}>Não sei, a máquina parou</button>
        </fieldset>
        ${sabe === true && html`<${Campo} rotulo="O que aconteceu?"><textarea class="entrada" rows="3" maxlength="300" value=${texto} onInput=${(e) => setTexto(e.target.value)}
          placeholder="Ex.: correia soltou, barulho no motor"></textarea></${Campo}>`}`
      : html`<p class="lm-pop-txt">Use quando a massa não tem para onde ir. Não precisa chamar ninguém: é só esperar liberar.</p>
        <fieldset class="lm-escolha"><legend>Quais masseiras vão parar?</legend>
          ${daLinha.map((x) => html`<label class="lm-check" key=${x.id}><input type="checkbox" checked=${marcadas.includes(x.id)}
            onChange=${(e) => setMarcadas((l) => (e.target.checked ? [...l, x.id] : l.filter((i) => i !== x.id)))} /> <span>${x.nome}</span></label>`)}
        </fieldset>`}
      <div class="lm-pop-botoes">
        <button class="btn btn-sec btn-gigante" disabled=${ocupado} onClick=${aoFechar}>Não, voltar</button>
        <button class="btn btn-perigo btn-gigante" disabled=${ocupado} onClick=${ok}>${manut ? 'Sim, parar a masseira' : 'Sim, parar'}</button>
      </div>
      <p class="nota">Fica registrado quem parou, o dia e a hora.</p>
    </div></${Modal}>`;
}

// fim da parada: "A máquina voltou a funcionar" (manutenção) / "Voltar a produzir" (sem carrinho; volta todas as do mesmo grupo)
function ModalVoltar({ m, parada, operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const manut = parada.tipo === 'manutencao';
  const grupo = manut ? [parada] : (dados.paradas || []).filter((p) => !p.fim && (p.id === parada.id || (parada.grupo && p.grupo === parada.grupo)));
  const nomes = grupo.map((p) => dados.mapa.maceira.get(p.maceira_id)?.nome).filter(Boolean);
  async function ok() {
    for (const p of grupo) {
      const r = await executar(() => api.rpc('encerrar_parada_masseira', { p: { parada_id: p.id, operador_id: operador.id, pin: operador.pin } }));
      if (r === null) { await recarregar(true); return; }
    }
    avisar(manut ? `${m.nome} voltou a funcionar.` : `${nomes.join(' e ')} ${nomes.length > 1 ? 'voltaram' : 'voltou'} a produzir.`);
    await recarregar(true); aoFechar();
  }
  return html`<${Modal} semProtecao titulo=${manut ? 'A máquina voltou a funcionar?' : 'Voltar a produzir?'} aoFechar=${aoFechar}>
    <div class="lm-pop">
      <p class="lm-pop-txt">${manut ? html`A <b>${m.nome}</b> está parada desde as ${hora(parada.inicio)}.` : html`Parada desde as ${hora(parada.inicio)}: <b>${nomes.join(', ')}</b>.`}</p>
      <div class="lm-pop-botoes">
        <button class="btn btn-sec btn-gigante" disabled=${ocupado} onClick=${aoFechar}>Não, voltar</button>
        <button class="btn btn-pri btn-gigante" disabled=${ocupado} onClick=${ok}><${Icone} nome="finalizar" tam=${22} /> ${manut ? 'Sim, voltou a funcionar' : 'Sim, voltar a produzir'}</button>
      </div>
    </div></${Modal}>`;
}

// ------------------------- MASSA DE OUTRA LINHA (3 passos) -------------------------
const MOTIVOS_EMP = [['quebrou', 'Outra masseira quebrou'], ['aumentar', 'Aumentar a produção'], ['outro', 'Outro (escrever)']];
function ModalEmprestimo({ m, fluxo, operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const [passo, setPasso] = useState(1);
  const [motivo, setMotivo] = useState(null);
  const [texto, setTexto] = useState('');
  const [massa, setMassa] = useState(null);   // { ficha_id, linha_id, progs }
  const minha = linhaDaMasseira(m);
  // massas de OUTRA linha programadas hoje que já têm base aqui
  const opcoes = [...fluxo.fluxo.filter((l) => l.data === hojeISO() && l.linha_id != null && l.linha_id !== minha && !l.finalizada && l.pronto > 0)
    .reduce((mp, l) => { const k = `${l.ficha_id}|${l.linha_id}`; return mp.set(k, [...(mp.get(k) || []), l]); }, new Map()).values()]
    .map((g) => ({ ficha_id: g[0].ficha_id, linha_id: g[0].linha_id, progs: g, pronto: somar(g, 'pronto') }));
  const nomeF = (id) => dados.mapa.ficha.get(id)?.nome || 'Massa';
  async function ok() {
    const r = await executar(() => api.rpc('emprestar_massa', { p: { maceira_id: m.id, ficha_id: massa.ficha_id, motivo_codigo: motivo,
      motivo_texto: motivo === 'outro' ? texto.trim() : null, operador_id: operador.id, pin: operador.pin } }),
      `${m.nome} vai bater ${nomeF(massa.ficha_id)}. A engenharia foi avisada.`);
    if (r === null) return;
    await recarregar(true);
    const prog = [...massa.progs].sort((a, b) => pri(a) - pri(b)).find((l) => l.pronto > 0);
    aoFechar(prog || null);   // já abre o "Iniciar" com o mesmo padeiro
  }
  const titulo = passo === 1 ? 'Por que fazer massa de outra linha?' : passo === 2 ? 'Qual massa?' : 'Confirme';
  return html`<${Modal} semProtecao titulo=${titulo} icone=${html`<${Icone} nome="trocar" tam=${28} />`} aoFechar=${() => aoFechar(null)}>
    <div class="lm-pop">
      <p class="lm-passos" aria-label=${`Passo ${passo} de 3`}>${[1, 2, 3].map((x) => html`<span class=${x <= passo ? 'feito' : ''}>${x}</span>`)}</p>
      ${passo === 1 && html`<fieldset class="lm-escolha"><legend>Escolha o motivo</legend>
        ${MOTIVOS_EMP.map(([k, t]) => html`<button type="button" key=${k} class=${'btn btn-gigante btn-bloco ' + (motivo === k ? 'btn-azul' : 'btn-sec')} aria-pressed=${motivo === k} onClick=${() => setMotivo(k)}>${t}</button>`)}
        </fieldset>
        ${motivo === 'outro' && html`<${Campo} rotulo="Qual o motivo?"><input class="entrada" maxlength="300" value=${texto} onInput=${(e) => setTexto(e.target.value)} /></${Campo}>`}
        <div class="lm-pop-botoes">
          <button class="btn btn-sec btn-gigante" onClick=${() => aoFechar(null)}>Não, voltar</button>
          <button class="btn btn-azul btn-gigante" disabled=${!motivo || (motivo === 'outro' && texto.trim().length < 3)} onClick=${() => setPasso(2)}>Continuar</button>
        </div>`}
      ${passo === 2 && html`${opcoes.length ? html`<div class="lm-opcoes">${opcoes.map((o) => html`<button type="button" key=${`${o.ficha_id}|${o.linha_id}`}
          class=${'lm-opcao' + (massa && massa.ficha_id === o.ficha_id && massa.linha_id === o.linha_id ? ' ativo' : '')} aria-pressed=${!!(massa && massa.ficha_id === o.ficha_id && massa.linha_id === o.linha_id)} onClick=${() => setMassa(o)}>
          <b>${nomeF(o.ficha_id)}</b><small>Linha ${dados.mapa.linha.get(o.linha_id)?.nome || ''} · ${bases(o.pronto)} aqui</small></button>`)}</div>`
        : html`<${Vazio} texto="Nenhuma massa de outra linha tem base aqui agora." />`}
        <div class="lm-pop-botoes">
          <button class="btn btn-sec btn-gigante" onClick=${() => setPasso(1)}>Voltar</button>
          <button class="btn btn-azul btn-gigante" disabled=${!massa} onClick=${() => setPasso(3)}>Continuar</button>
        </div>`}
      ${passo === 3 && massa && html`<div class="lm-confirma" role="alert">
          <${Icone} nome="aviso" tam=${30} />
          <p>Você vai bater <b>${nomeF(massa.ficha_id).toUpperCase()}</b> na masseira <b>${m.nome.toUpperCase()}</b>.</p>
        </div>
        <p class="nota">A engenharia é avisada. Quando a massa acabar, a masseira volta sozinha para a fila da linha dela.</p>
        <div class="lm-pop-botoes">
          <button class="btn btn-sec btn-gigante" disabled=${ocupado} onClick=${() => setPasso(2)}>Não, voltar</button>
          <button class="btn btn-amarelo btn-gigante" disabled=${ocupado} onClick=${ok}>Sim, vou bater</button>
        </div>`}
    </div></${Modal}>`;
}
function ModalPararEmprestimo({ m, emprestimo, operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const nome = dados.mapa.ficha.get(emprestimo.ficha_id)?.nome;
  async function ok() {
    const r = await executar(() => api.rpc('parar_emprestimo', { p: { emprestimo_id: emprestimo.id, operador_id: operador.id, pin: operador.pin } }),
      `${m.nome} voltou para a fila da linha dela.`);
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} semProtecao titulo="Parar de fazer esta massa?" aoFechar=${aoFechar}>
    <div class="lm-pop">
      <p class="lm-pop-txt">A <b>${m.nome}</b> deixa de bater <b>${nome}</b> e volta para a fila da linha dela.</p>
      <div class="lm-pop-botoes">
        <button class="btn btn-sec btn-gigante" disabled=${ocupado} onClick=${aoFechar}>Não, voltar</button>
        <button class="btn btn-azul btn-gigante" disabled=${ocupado} onClick=${ok}>Sim, parar esta massa</button>
      </div>
    </div></${Modal}>`;
}


// ------------------------- iniciar 1 batelada -------------------------
function IniciarBatelada({ prog, maceira, operador, fluxo, agora, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const f = dados.mapa.ficha.get(prog.ficha_id);
  const pg = dados.programacoes.find((p) => p.id === prog.programacao_id);
  const mp = dados.mapa.produto;
  const dep = localTipo(dados, 'deposito');
  const m = dados.mapa.maceira.get(prog.maceira_destino) || maceira;
  // itens da maceira: da programação alterada pelo PCP ou da ficha
  // v2.30: massa em cascata = o padeiro põe as matérias-primas da ficha da MASSA (farinha, fermento, água, gelo) + 1 base
  const cascata = emCascata(dados, prog.ficha_id);
  const base = cascata ? itensDaMasseira(dados, prog.ficha_id)
    : (pg?.itens_alterados ? pg.itens_alterados.map((i) => ({ produto_id: i.produto_id, quantidade: Number(i.quantidade) }))
      : dados.fichaItens.filter((i) => i.ficha_id === prog.ficha_id).map((i) => ({ produto_id: i.produto_id, quantidade: Number(i.quantidade) })))
      .filter((i) => { const p = mp.get(i.produto_id); return p?.categoria === 'materia_prima' && p.usado_na === 'maceira' && p.baixa_producao; });
  const [itens, setItens] = useState(() => base.map((i) => ({ ...i, padrao: i.quantidade, original: i.produto_id, editar: false, txt: String(i.quantidade).replace('.', ',') })));
  const [trocando, setTrocando] = useState(null);
  const [ocupado, executar] = useAcao();
  const totalKg = itens.reduce((t, i) => t + (['kg'].includes(mp.get(i.produto_id)?.unidade_estoque) ? Number(i.quantidade) : 0), 0)
    + (cascata ? 0 : dados.fichaItens.filter((i) => i.ficha_id === prog.ficha_id && mp.get(i.produto_id)?.usado_na !== 'maceira' && mp.get(i.produto_id)?.categoria === 'materia_prima' && mp.get(i.produto_id)?.unidade_estoque === 'kg').reduce((t, i) => t + Number(i.quantidade), 0));
  const mudar = (k, ch) => setItens((l) => l.map((x, j) => (j === k ? { ...x, ...ch } : x)));
  const passo = (q) => (q >= 10 ? 0.5 : 0.1);
  async function ok() {
    if (m.capacidade_kg && totalKg > Number(m.capacidade_kg) * 1.001
      && !(await confirmar({ titulo: 'Acima da capacidade', ok: 'Iniciar mesmo assim', mensagem: `A massa tem cerca de ${num(totalKg, 0)} kg e a ${m.nome} é de ${num(m.capacidade_kg, 0)} kg.` }))) return;
    const r = await executar(() => api.rpc('iniciar_batelada', { p: { programacao_id: prog.programacao_id, maceira_id: m.id, operador_id: operador.id, pin: operador.pin,
      receber: !!prog.receber, itens: itens.map((i) => ({ produto_id: i.produto_id, quantidade: Number(i.quantidade), padrao: i.padrao, trocou_de: i.produto_id !== i.original ? i.original : null })) } }),
      `Batelada iniciada: ${f?.nome} na ${m.nome}.`);
    if (r) { await recarregar(true); aoFechar(true); }
  }
  return html`<${Modal} titulo=${`Iniciar 1 batelada · ${f?.nome}`} aoFechar=${() => aoFechar(false)} largo
    rodape=${html`<button class="btn btn-sec btn-grande" onClick=${() => aoFechar(false)}>Voltar</button>
      <button class="btn btn-pri btn-gigante" disabled=${ocupado} onClick=${ok}><${Icone} nome="play" tam=${20} /> ${ocupado ? 'Iniciando…' : 'INICIAR'}</button>`}>
    <div class="ini-cab"><span>👤 <b>${operador?.nome}</b></span><span>🛢 <b>${m.nome}</b>${m.capacidade_kg ? ` (${num(m.capacidade_kg, 0)} kg)` : ''}</span>
      ${prog.receber && html`<${Etiqueta} cor="laranja">vai receber a base que está a caminho</${Etiqueta}>`}</div>
    ${pg?.itens_alterados && html`<div class="alerta">O PCP alterou a receita nesta programação.</div>`}
    <p class="nota">Pegue no Depósito Produção e coloque na masseira:</p>
    <div class="ini-itens">${itens.map((i, k) => {
      const p = mp.get(i.produto_id);
      const sal = dep ? saldoLocal(dados, i.produto_id, dep.id).disponivel : null;
      const ferm = ehFermento(p);
      return html`<div class=${'ini-item' + (ferm ? ' fermento' : '')} key=${k}>
        <div class="ini-nome"><b>${p?.descricao}</b><small>${[p?.marca, sal !== null && `estoque ${qu(sal, p?.unidade_estoque)}`].filter(Boolean).join(' · ')}</small>
          ${i.produto_id !== i.original && html`<${Etiqueta} cor="laranja">trocada (era ${mp.get(i.original)?.descricao})</${Etiqueta}>`}</div>
        ${ferm ? html`<div class="ini-stepper">
            <button class="btn btn-sec btn-quadrado grande" onClick=${() => { const v = Math.max(Math.round((Number(i.quantidade) - passo(i.quantidade)) * 100) / 100, 0); mudar(k, { quantidade: v, txt: String(v).replace('.', ',') }); }}>−</button>
            <div class="ini-valor"><input class="entrada" inputmode="decimal" value=${i.txt} onInput=${(e) => mudar(k, { txt: e.target.value, quantidade: n(e.target.value) || 0 })} /><small>${p?.unidade_estoque} · média da ficha ${qtd(i.padrao)}</small></div>
            <button class="btn btn-sec btn-quadrado grande" onClick=${() => { const v = Math.round((Number(i.quantidade) + passo(i.quantidade)) * 100) / 100; mudar(k, { quantidade: v, txt: String(v).replace('.', ',') }); }}>+</button>
            <button class="btn btn-sec btn-peq ini-trocar" onClick=${() => setTrocando(k)} title="Acabou este? Trocar por outro que tenha no estoque"><${Icone} nome="trocar" tam=${14} /> Trocar</button>
          </div>`
        : html`<div class="ini-conf">
            ${i.editar ? html`<div class="ini-valor"><input class="entrada" inputmode="decimal" value=${i.txt} onInput=${(e) => mudar(k, { txt: e.target.value, quantidade: n(e.target.value) || 0 })} /><small>${p?.unidade_estoque}</small></div>`
              : html`<b class="ini-qtd">${qu(i.quantidade, p?.unidade_estoque)}</b>`}
            <span class="ini-ok">✓</span>
            <button class="btn btn-sec btn-peq ini-trocar" onClick=${() => setTrocando(k)} title="Acabou esta? Trocar por outra que tenha no estoque"><${Icone} nome="trocar" tam=${14} /> Trocar</button>
            <button class="btn-icone discreto" title="Alterar a quantidade (só em caso atípico)" onClick=${() => mudar(k, { editar: !i.editar })}><${Icone} nome="lapis" tam=${15} /></button>
          </div>`}
      </div>`;
    })}</div>
    ${!itens.length && html`<p class="nota">Esta receita não tem itens marcados como "usado na masseira" (farinha/fermento).</p>`}
    ${trocando !== null && html`<${TrocarFarinha} atual=${itens[trocando]} aoFechar=${() => setTrocando(null)}
      aoEscolher=${(id) => { mudar(trocando, { produto_id: id }); setTrocando(null); }} />`}
  </${Modal}>`;
}

function TrocarFarinha({ atual, aoFechar, aoEscolher }) {
  const { dados } = useApp();
  const dep = localTipo(dados, 'deposito');
  const p0 = dados.mapa.produto.get(atual.produto_id);
  const opcoes = dados.produtos.filter((p) => p.ativo && p.categoria === 'materia_prima' && p.id !== atual.produto_id
      && (ehFarinha(p0) ? ehFarinha(p) : ehFermento(p0) ? ehFermento(p) : (p.grupo || '') === (p0?.grupo || '')))
    .map((p) => ({ p, s: dep ? saldoLocal(dados, p.id, dep.id).disponivel : 0 }))
    .sort((a, b) => b.s - a.s);
  return html`<${Modal} titulo=${`Trocar ${p0?.descricao}`} aoFechar=${aoFechar}>
    <p class="nota">Só as que têm estoque aparecem primeiro. A quantidade continua a mesma (${qu(atual.quantidade, p0?.unidade_estoque)}).</p>
    <div class="opcoes">${opcoes.map(({ p, s }) => html`<button class="opcao" disabled=${s <= 0} onClick=${() => aoEscolher(p.id)}>
      <span><b>${p.descricao}</b><small>${[p.marca, p.classificacao && `classificação ${p.classificacao}`].filter(Boolean).join(' · ')} · estoque ${qu(s, p.unidade_estoque)}</small></span></button>`)}</div>
    ${!opcoes.length && html`<${Vazio} texto="Não há outra opção cadastrada." />`}
  </${Modal}>`;
}

// ------------------------- finalizar batelada (padeiro: um toque, sem quantidade) -------------------------
// O padeiro vira a massa na divisora e toca em SIM. O sistema registra o rendimento médio da receita
// (definido pelo engenheiro); a quantidade NÃO aparece aqui.
// v2.41: PI com "Controlar temperatura" → depois do SIM, teclado grande para a TEMPERATURA da massa (°C).
// Fora da faixa só registra: nenhum aviso, nenhuma trava (decisão do dono, 07/12/2026).
const TECLAS_TEMP = ['1', '2', '3', '4', '5', '6', '7', '8', '9', ',', '0', 'apagar'];
const tempValida = (t) => /^\d{1,2}(,\d)?$/.test(t) && Number(t.replace(',', '.')) <= 60;
function FinalizarBatelada({ bs, operador, antes, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  const b = bs[0]; const varias = bs.length > 1;
  const m = dados.mapa.maceira.get(b.maceira_id);
  const nome = (x) => dados.mapa.ficha.get(x.ficha_id)?.nome;
  const pedem = bs.filter((x) => dados.mapa.ficha.get(x.ficha_id)?.controla_temperatura);
  const [etapa, setEtapa] = useState(-1);          // -1 = pergunta; 0..n = temperatura da batelada pedem[etapa]
  const [temps, setTemps] = useState({});         // { id da batelada: '22,5' }
  async function finalizarTodas(t) {
    let ok = true;
    for (const x of bs) {   // uma por vez: se uma falhar, para e avisa
      const r = await executar(() => api.rpc('finalizar_batelada_padeiro', { p: { id: x.id, operador_id: operador.id, pin: operador.pin, temperatura: t[x.id] || null } }));
      if (r === null) { ok = false; break; }
    }
    await recarregar(true);
    if (ok) { avisar(`${varias ? `${bs.length} bateladas finalizadas` : 'Batelada finalizada'}. Obrigado, ${operador.nome.split(' ')[0]}!`); aoFechar(true); }
  }
  const sim = () => (pedem.length ? setEtapa(0) : finalizarTodas({}));
  if (etapa >= 0) {
    const x = pedem[etapa]; const valor = temps[x.id] || '';
    const tecla = (d) => setTemps((t) => {
      const v = t[x.id] || '';
      if (d === 'apagar') return { ...t, [x.id]: v.slice(0, -1) };
      if (d === ',' ? (!v || v.includes(',')) : (v.includes(',') ? /,\d$/.test(v) : v.length >= 2)) return t;   // até 2 dígitos e 1 casa depois da vírgula
      return { ...t, [x.id]: v + d };
    });
    const ultima = etapa === pedem.length - 1;
    return html`<${Modal} semProtecao titulo="Temperatura da massa" aoFechar=${() => aoFechar(false)}>
      <div class="fora-ordem temp-massa">
        <p class="fo-pergunta">Qual a temperatura da massa de <b>${nome(x)}</b>?</p>
        ${pedem.length > 1 && html`<p>${dados.mapa.maceira.get(x.maceira_id)?.nome} · começou às ${hora(x.iniciada_em)} · ${etapa + 1} de ${pedem.length}</p>`}
        <div class="temp-visor" role="status" aria-live="polite" aria-label=${`Temperatura digitada: ${valor || 'nenhuma'} graus`}>
          <span class=${valor ? '' : 'vazio'}>${valor || '--'}</span><small>°C</small></div>
        <div class="pin-teclado">${TECLAS_TEMP.map((d) => html`<button key=${d} class=${'pin-tecla' + (d === 'apagar' ? ' sec' : '')} disabled=${ocupado}
          aria-label=${d === 'apagar' ? 'Apagar' : d === ',' ? 'Vírgula' : d} onClick=${() => tecla(d)}>${d === 'apagar' ? '⌫' : d}</button>`)}</div>
        <button class="btn btn-pri btn-gigante btn-bloco" disabled=${ocupado || !tempValida(valor)}
          onClick=${() => (ultima ? finalizarTodas(temps) : setEtapa(etapa + 1))}><${Icone} nome="finalizar" tam=${24} /> ${ultima ? 'SALVAR E FINALIZAR' : 'PRÓXIMA'}</button>
        <button class="btn btn-sec btn-gigante btn-bloco" disabled=${ocupado} onClick=${() => setEtapa(etapa - 1)}>Voltar</button>
      </div></${Modal}>`;
  }
  return html`<${Modal} semProtecao titulo=${antes ? 'Antes de começar a próxima' : 'Finalizar batelada'} aoFechar=${() => aoFechar(false)}>
    <div class="fora-ordem">
      ${varias
        ? html`<p class="fo-pergunta">A ${m?.nome} tem <b>${bs.length} bateladas abertas</b>. Todas já terminaram?</p>
          <ul class="fo-lista">${bs.map((x) => html`<li key=${x.id}><b>${nome(x)}</b> · começou às ${hora(x.iniciada_em)}</li>`)}</ul>`
        : html`<p class="fo-pergunta">${antes ? html`A batelada de <b>${nome(b)}</b> já terminou?` : html`Terminou a batelada de <b>${nome(b)}</b>?`}</p>
          <p>${m?.nome} · começou às ${hora(b.iniciada_em)}. Já virou a massa na divisora?</p>`}
      <button class="btn btn-pri btn-gigante btn-bloco" disabled=${ocupado} onClick=${sim}><${Icone} nome="finalizar" tam=${24} /> ${varias ? 'SIM, TODAS TERMINARAM' : 'SIM, TERMINOU'}</button>
      <button class="btn btn-sec btn-gigante btn-bloco" disabled=${ocupado} onClick=${() => aoFechar(false)}>NÃO, voltar</button>
      <p class="nota">${pedem.length ? 'Depois do SIM, digite a temperatura da massa. ' : ''}Fica registrado quem finalizou, o dia e a hora.</p>
    </div></${Modal}>`;
}

// ------------------------- receber bases da pesagem -------------------------
function ReceberMisturas({ chegando, operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [ocupado, executar] = useAcao();
  async function receber(t) {
    const r = await executar(() => api.rpc('receber_transferencia', { p: { id: t.id, operador_id: operador.id, pin: operador.pin } }), 'Recebido. A fila da masseira já foi atualizada.');
    if (r !== null) await recarregar(true);
  }
  async function receberTudo() {
    for (const t of chegando) { const r = await executar(() => api.rpc('receber_transferencia', { p: { id: t.id, operador_id: operador.id, pin: operador.pin } })); if (r === null) break; }
    await recarregar(true); avisar('Tudo recebido. A fila da masseira já foi atualizada.'); aoFechar();
  }
  return html`<${Modal} titulo="Receber base da pesagem" aoFechar=${aoFechar} largo
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Fechar</button>${chegando.length > 1 && html`<button class="btn btn-pri btn-grande" disabled=${ocupado} onClick=${receberTudo}>Receber tudo</button>`}`}>
    ${!chegando.length ? html`<${Vazio} texto="Nada a caminho agora." />` : html`<div class="lista-receber">${chegando.map((t) => html`<div class="receber-item" key=${t.id}>
      <div><b>Transferência nº ${t.id}</b> <small>· enviada ${t.enviado_em ? `há ${tempoTexto(minutos(t.enviado_em))}` : ''}</small>
        <ul>${dados.transfItens.filter((i) => i.transferencia_id === t.id).map((i) => html`<li><b>${num(i.quantidade, 0)}</b> × ${dados.mapa.produto.get(i.produto_id)?.descricao}</li>`)}</ul></div>
      <button class="btn btn-pri btn-grande" disabled=${ocupado} onClick=${() => receber(t)}>Receber</button></div>`)}</div>`}
  </${Modal}>`;
}

// ------------------------- saída avulsa do padeiro -------------------------
const MOTIVOS = ['Polvilhar máquinas', 'Untar formas', 'Derramou / perda', 'Teste de massa'];
function SaidaAvulsaPadeiro({ operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const dep = localTipo(dados, 'deposito');
  const [local, setLocal] = useState(dep?.id || null);
  const [prod, setProd] = useState(null);
  const [q, setQ] = useState('');
  const [motivo, setMotivo] = useState(MOTIVOS[0]);
  const [obs, setObs] = useState('');
  const [ocupado, executar] = useAcao();
  const locais = dados.locais.filter((l) => l.ativo && ['deposito', 'maceiras'].includes(l.tipo));
  const produtos = dados.produtos.filter((p) => p.ativo && p.controla_estoque && saldoLocal(dados, p.id, local).disponivel > 0);
  const p = dados.mapa.produto.get(prod);
  async function ok() {
    if (!prod || !(n(q) > 0)) return avisar('Escolha o produto e a quantidade.', 'erro');
    const r = await executar(() => api.rpc('registrar_saida', { p: { tipo: 'saida_avulsa', local_id: local, operador_id: operador.id, pin: operador.pin, motivo, observacao: obs || null,
      itens: [{ produto_id: prod, quantidade: n(q), unidade: p.unidade_estoque }] } }), 'Saída avulsa registrada.');
    if (r) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo="Saída avulsa" aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri btn-grande" disabled=${ocupado} onClick=${ok}>Dar baixa</button>`}>
    <p class="nota">Para o que sai fora da receita (farinha para a máquina, óleo para untar…). Não entra no custo do pão: fica num relatório próprio.</p>
    <div class="chips">${locais.map((l) => html`<button class=${'chip' + (local === l.id ? ' ativo' : '')} aria-pressed=${!!(local === l.id)} onClick=${() => { setLocal(l.id); setProd(null); }}>${l.nome}</button>`)}</div>
    <${Campo} rotulo="Produto"><${Escolher} itens=${produtos} valor=${prod} aoMudar=${setProd} rotuloDe=${(x) => `${x.descricao}`}
      detalheDe=${(x) => [x.marca, `estoque ${qu(saldoLocal(dados, x.id, local).disponivel, x.unidade_estoque)}`].filter(Boolean).join(' · ')} /></${Campo}>
    <${Campo} rotulo=${`Quantidade${p ? ` (${p.unidade_estoque})` : ''}`}><${Numero} valor=${q} aoMudar=${setQ} /></${Campo}>
    <div class="chips">${MOTIVOS.map((m) => html`<button class=${'chip' + (motivo === m ? ' ativo' : '')} aria-pressed=${!!(motivo === m)} onClick=${() => setMotivo(m)}>${m}</button>`)}</div>
    <${Campo} rotulo="Observação (opcional)"><input class="entrada" value=${obs} onInput=${(e) => setObs(e.target.value)} /></${Campo}>
  </${Modal}>`;
}
