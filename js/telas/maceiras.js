// =====================================================================
// PRODUÇÃO MACEIRAS — tela do padeiro (pensada para tablet)
// Quadrados grandes por maceira, semáforo, fila por prioridade,
// receber bases da pesagem, iniciar 1 batelada por vez, saída avulsa.
// v2.27.1: cada AÇÃO pede o padeiro (nome + senha de 6 números) e ele SAI sozinho depois da ação.
// Olhar a tela (masseiras, fila, o que está batendo) é livre, sem senha.
// =====================================================================
import { html, useState, useEffect, useRef, useApp, Cabecalho, Modal, Campo, Numero, Escolher, Etiqueta, Carregando, Vazio, useAcao, confirmar, avisar, n } from '../ui.js';
import { qtd, num, qu, hojeISO, mensagemErro } from '../util.js';
import { Icone } from '../icones.js';
import { EntrarOperador } from '../entrar-operador.js';
import { itensDaMasseira, emCascata } from '../estrutura.js';
import { FaixaAviso, useAlertaSonoro, avisosPendentes } from '../aviso-producao.js';
import { prazoBatelada, duracaoBatelada, estadoTempo, SeloTempo, useFluxo, semaforo, saldoLocal, localTipo, tempoTexto, useRelogio, somar, minutos, hora, diaDe } from '../producao-util.js';
import { ModalDevolver, ModalPerderMassa, diaTexto, bases, nq } from '../misturas.js';

const ehFermento = (p) => /ferment/i.test(`${p?.grupo || ''} ${p?.descricao || ''}`);
const ehFarinha = (p) => /farinha/i.test(`${p?.grupo || ''} ${p?.descricao || ''}`);
const SAIR_APOS_MIN = 2;   // rede de segurança: ninguém fica identificado parado no tablet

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
  const [aberta, setAberta] = useState(null);
  const [iniciar, setIniciar] = useState(null);
  const [finalizar, setFinalizar] = useState(null);   // { b, depois? }
  const [receber, setReceber] = useState(false);
  const [avulsa, setAvulsa] = useState(false);
  const [devolver, setDevolver] = useState(null);   // v2.43: { programacaoId, nome, data, sobra }
  const [perder, setPerder] = useState(null);       // v2.43: batelada que está batendo
  const [ciente, setCiente] = useState(false);   // "Entendi" do aviso: escolher nome + senha
  const sobras = useSobras();
  const avisos = avisosPendentes(dados, 'masseira');
  useAlertaSonoro(opera ? avisos.length : 0);
  const mac = localTipo(dados, 'maceiras');
  const maceiras = dados.maceiras.filter((m) => m.ativa);
  if (!mac) return html`<${Vazio} texto="Cadastre o local Produção Masseiras em Configurações." />`;
  if (!fluxo) return html`<${Carregando} texto="Carregando a produção de hoje…" />`;

  // v2.43: envio AGENDADO só aparece a partir das 00:00 do dia da produção (o banco também só deixa receber nesse dia)
  const chegando = dados.transferencias.filter((t) => t.situacao === 'enviada' && t.destino_id === mac.id && (!t.liberar_em || t.liberar_em <= hojeISO()));
  const qChegando = dados.transfItens.filter((i) => chegando.some((t) => t.id === i.transferencia_id)).reduce((s, i) => s + Number(i.quantidade), 0);
  const hoje = fluxo.fluxo.filter((l) => l.data === hojeISO());
  // bateladas batendo agora (as de hoje e as esquecidas de ontem)
  const emProd = fluxo.bateladas.filter((b) => b.situacao === 'em_producao').sort((a, b) => String(a.iniciada_em).localeCompare(String(b.iniciada_em)));
  const resumoChegando = [...dados.transfItens.filter((i) => chegando.some((t) => t.id === i.transferencia_id))
    .reduce((m, i) => { const d = dados.mapa.produto.get(i.produto_id)?.descricao || 'Base'; return m.set(d, (m.get(d) || 0) + Number(i.quantidade)); }, new Map()).entries()];
  const sair = () => setOperador(null);   // depois de cada ação o padeiro sai (a próxima pede a senha de novo)
  const exigir = (f) => () => { if (!opera) return avisar('Só o padeiro (ou o PCP) opera esta tela.', 'aviso'); if (!operador) { pendente.current = f; return setTrocar(true); } f(); };

  return html`<${Cabecalho} titulo="Produção Masseiras" semVoltar=${soPadeiro} semTrilha=${soPadeiro} />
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
    ${chegando.length > 0 && html`<section class="faixa-receber" role="status">
      <div class="fr-texto"><${Icone} nome="caminhao" tam=${40} /><div><b>CHEGOU BASE DA PESAGEM</b>
        <ul>${resumoChegando.map(([d, q]) => { const r = d.replace(/^Base – /, ''); return html`<li key=${d}><span class="fr-qtd">${num(q, 0)} ×</span> <b class="fr-receita">${r.charAt(0).toUpperCase() + r.slice(1)}</b></li>`; })}</ul></div></div>
      <button class="fr-botao" onClick=${exigir(() => setReceber(true))}><${Icone} nome="finalizar" tam=${30} /> RECEBER BASE</button>
    </section>`}
    ${emProd.length > 0 && html`<section class="em-producao" aria-labelledby="tit-em-producao">
      <h2 class="faixa-secao" id="tit-em-producao">Masseiras em produção</h2>
      <div class="ep-lista">${emProd.map((b) => {
        const m = dados.mapa.maceira.get(b.maceira_id); const min = duracaoBatelada(b, agora);
        return html`<div class="ep-item" key=${b.id}>
          <div class="ep-info"><small class="ep-mac"><${Icone} nome="masseira" tam=${18} /> ${m?.nome || 'Masseira'}</small>
            <b class="ep-receita">${dados.mapa.ficha.get(b.ficha_id)?.nome}</b>
            <span class="ep-comecou">começou ${hora(b.iniciada_em)}${b.operador_id ? ` · ${dados.mapa.operador.get(b.operador_id)?.nome || ''}` : ''}</span>
            <${SeloTempo} estado=${estadoTempo(min, prazoBatelada(dados, b.ficha_id, m))} min=${min} grande />
</div>
          <div class="ep-botoes">
            <button class="ep-botao" disabled=${!opera} onClick=${exigir(() => setFinalizar({ bs: [b] }))}><${Icone} nome="finalizar" tam=${28} /> FINALIZAR BATELADA</button>
            ${/* 3ª revisão dos prints: "Perda da massa" ABAIXO do Finalizar, pequeno e afastado */ ''}
            <button type="button" class="ep-perdi" disabled=${!opera} onClick=${exigir(() => setPerder(b))}><${Icone} nome="lixeira" tam=${16} /> Perda da massa</button>
          </div>
        </div>`;
      })}</div>
    </section>`}
    <div class="mac-topo">
      <div class="mac-quem">
        ${opera ? html`<div class="mac-operador vazio mac-info" role="note">
          <span class="mac-avatar"><${Icone} nome="chave" tam=${22} /></span>
          <span><small>Como usar</small><b>Toque no que vai fazer</b><small>Cada ação pede o seu nome e a sua senha. Depois a tela fica livre de novo.</small></span></div>`
        : html`<div class="alerta">Visualização: só o padeiro (ou o PCP) inicia bateladas nesta tela.</div>`}
      </div>
      <div class="mac-contadores">
        <div class="mac-cont"><small>Prontas para iniciar</small><b>${num(somar(hoje, 'pronto'), 0)}</b></div>
        <div class="mac-cont"><small>Em produção</small><b>${num(somar(hoje, 'em_producao'), 0)}</b></div>
        <button class=${'mac-cont botao' + (qChegando > 0 ? ' chegando' : '')} onClick=${exigir(() => setReceber(true))} disabled=${!chegando.length}>
          <small>Chegando da pesagem</small><b>${num(qChegando, 0)}</b>${chegando.length > 0 && html`<span class="mac-acao">Receber</span>`}</button>
        <button class="mac-cont botao" onClick=${exigir(() => setAvulsa(true))}><small>Farinha para máquina, óleo…</small><b class="mac-txt">Saída avulsa</b></button>
      </div>
    </div>


    <h2 class="faixa-secao">Masseiras e programação</h2>
    <div class="mac-grade">
      ${maceiras.map((m) => {
        const s = semaforo(dados, m, fluxo.fluxo, fluxo.bateladas, agora);
        const prox = filaReal(s.progs).find((l) => etapaFila(l) < 3);
        const nomesOp = (m.operadores || []).map((id) => dados.mapa.operador.get(id)?.nome).filter(Boolean);
        return html`<button class=${'mac-tile s-' + s.cor} key=${m.id} onClick=${() => setAberta(m)}>
          ${avisos.some((a) => a.maceira_id === m.id) && html`<div class="mac-mudou"><${Icone} nome="aviso" tam=${18} /> MUDANÇA</div>`}
          <div class="mac-tile-topo"><span class="mac-ico" aria-hidden="true"><${Icone} nome="masseira" tam=${38} /></span><b class="mac-nome">${m.nome}</b></div>
          ${m.capacidade_kg && html`<span class="mac-cap">${num(m.capacidade_kg, 0)} kg</span>`}
          <div class="mac-linhas">${(m.linhas || []).map((id) => dados.mapa.linha.get(id)?.nome).filter(Boolean).join(' · ') || 'sem linha definida'}</div>
          ${nomesOp.length > 0 && html`<div class="mac-ops"><span aria-hidden="true">👤</span> ${nomesOp.join(' · ')}</div>`}
          <div class="mac-status"><b><span class="mac-luz"></span>${s.rotulo}</b>${s.min !== null && s.cor !== 'cinza' && !s.batendo ? html`<small>${tempoTexto(s.min)} sem iniciar</small>` : ''}</div>
          ${s.batendo && html`<div class="mac-batendo">${dados.mapa.ficha.get(s.batendo.ficha_id)?.nome}</div>`}
          <div class="mac-prox">${prox ? html`<span>Próxima: <b>${dados.mapa.ficha.get(prox.ficha_id)?.nome}</b></span>
              <span class="mac-num">${num(prox.pronto, 0)} pronta${prox.pronto === 1 ? '' : 's'} · ${num(somar(s.progs, 'pronto'), 0)} na fila</span>`
            : html`<span class="mac-sem">Sem nada programado para hoje</span>`}</div>
        </button>`;
      })}
    </div>
    <p class="nota">Semáforo: <span class="leg s-azul"></span> pronta para começar · <span class="leg s-verde"></span> no ritmo · <span class="leg s-laranja"></span> tempo médio em atraso · <span class="leg s-vermelho"></span> produção em atraso · <span class="leg s-cinza"></span> aguardando. É só um sinal: nada fica travado.</p>

    ${aberta && html`<${MaceiraAberta} m=${aberta} fluxo=${fluxo} agora=${agora} opera=${opera} aoFechar=${() => setAberta(null)}
      aoIniciar=${exigir2(opera, operador, setTrocar, (p) => {
        const abertas = emProd.filter((b) => b.maceira_id === aberta.id);
        if (abertas.length) setFinalizar({ bs: abertas, depois: () => setIniciar({ prog: p, maceira: aberta }) });
        else setIniciar({ prog: p, maceira: aberta });
      }, pendente)}
      aoFinalizar=${exigir2(opera, operador, setTrocar, (bs) => setFinalizar({ bs }), pendente)} operador=${operador}
      exigirAcao=${(f) => exigir2(opera, operador, setTrocar, f, pendente)} aoTerminarAcao=${sair} />`}
    ${finalizar && html`<${FinalizarBatelada} bs=${finalizar.bs} operador=${operador} antes=${!!finalizar.depois}
      aoFechar=${(ok) => { const d = finalizar.depois; setFinalizar(null); if (ok && d) d(); else sair(); }} />`}
    ${iniciar && html`<${IniciarBatelada} prog=${iniciar.prog} maceira=${iniciar.maceira} operador=${operador} fluxo=${fluxo} agora=${agora}
      aoFechar=${(ok) => { setIniciar(null); sair(); if (ok) setAberta(null); }} />`}
    ${receber && html`<${ReceberMisturas} chegando=${chegando} operador=${operador} aoFechar=${() => { setReceber(false); sair(); }} />`}
    ${avulsa && html`<${SaidaAvulsaPadeiro} operador=${operador} aoFechar=${() => { setAvulsa(false); sair(); }} />`}
    ${devolver && html`<${ModalDevolver} ...${devolver} operador=${operador} aoFechar=${() => { setDevolver(null); sair(); }} />`}
    ${perder && html`<${ModalPerderMassa} batelada=${perder} nome=${dados.mapa.ficha.get(perder.ficha_id)?.nome} masseira=${dados.mapa.maceira.get(perder.maceira_id)?.nome || 'masseira'}
      operador=${operador} aoFechar=${() => { setPerder(null); sair(); }} />`}
    ${/* telas de nome + senha por ÚLTIMO: abrem por cima de qualquer janela */''}
    ${trocar && html`<${EntrarOperador} aoFechar=${() => { pendente.current = null; setTrocar(false); }}
      aoEntrar=${(o) => { setOperador(o); setTrocar(false); ultimo.current = Date.now(); const f = pendente.current; pendente.current = null; if (f) setTimeout(f, 0); }} />`}
    ${ciente && html`<${EntrarOperador} titulo="Quem viu o aviso?" aoFechar=${() => setCiente(false)}
      aoEntrar=${async (o) => { const r = await confirmarAvisos({ api, recarregar }, o, avisos); if (r !== null) setCiente(false); }} />`}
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
// Assim uma produção urgente que ainda não chegou não trava o padeiro: ela passa na frente sozinha
// quando a base for recebida.
const etapaFila = (l) => (l.iniciado >= l.programado ? 3 : l.pronto > 0 ? 0 : l.a_caminho > 0 ? 1 : 2);
const pri = (l) => l.prioridade ?? 999;
// junta lançamentos da mesma massa (e mesma receita) da fila, na posição do 1º
const agruparFila = (fila, dados) => { const m = new Map(); fila.forEach((l) => { const pg = dados.programacoes.find((x) => x.id === l.programacao_id) || l; const k = `${pg.ficha_id}|${JSON.stringify(pg.itens_alterados || null)}`; m.set(k, [...(m.get(k) || []), l]); }); return [...m.values()]; };
const CAMPOS_SOMA = ['programado', 'pronto', 'a_caminho', 'a_pesar', 'na_pesagem', 'finalizado', 'devolvido', 'perdido', 'iniciado'];
const somarFila = (g) => (g.length === 1 ? g[0] : { ...g[0], ...Object.fromEntries(CAMPOS_SOMA.map((c) => [c, g.reduce((t, x) => t + (Number(x[c]) || 0), 0)])) });
const filaReal = (progs) => progs.filter((l) => !l.finalizada).sort((a, b) => etapaFila(a) - etapaFila(b) || pri(a) - pri(b));

const exigir2 = (opera, operador, setTrocar, f, pendente) => (...a) => { if (!opera) return avisar('Só o padeiro (ou o PCP) opera esta tela.', 'aviso'); if (!operador) { if (pendente) pendente.current = () => f(...a); return setTrocar(true); } return f(...a); };

// (a tela de nome + senha de 6 números mudou para ../entrar-operador.js: a balança usa a mesma)

// ------------------------- maceira aberta: fila por prioridade -------------------------
function MaceiraAberta({ m, fluxo, agora, opera, aoFechar, aoIniciar, aoFinalizar, operador, exigirAcao, aoTerminarAcao }) {
  const { dados } = useApp();
  const nomeOp = (id) => dados.mapa.operador.get(id)?.nome || '';
  const [acao, setAcao] = useState(null);
  const [foraOrdem, setForaOrdem] = useState(null);   // produção escolhida que não é a 1ª da fila
  const s = semaforo(dados, m, fluxo.fluxo, fluxo.bateladas, agora);
  const hoje = hojeISO();
  const fila = filaReal(s.progs);
  // "FAZER AGORA" = a 1ª (ordem do PCP) que já tem a base aqui na masseira (a mesma regra do banco)
  const primeira = fila.find((l) => etapaFila(l) === 0);
  // receber e iniciar uma que está chegando e é mais prioritária também está na ordem
  const naOrdem = (l) => !primeira || l.programacao_id === primeira.programacao_id || (etapaFila(l) === 1 && pri(l) < pri(primeira));
  const iniciar = (l, extra) => (naOrdem(l) ? aoIniciar({ ...l, maceira_destino: m.id, ...extra }) : setForaOrdem({ l, extra }));
  const batidas = fluxo.bateladas.filter((b) => b.maceira_id === m.id && b.situacao !== 'cancelada' && diaDe(b.iniciada_em) === hoje).sort((a, b) => String(b.iniciada_em).localeCompare(String(a.iniciada_em)));
  return html`<${Modal} titulo=${m.nome} icone=${html`<${Icone} nome="masseira" tam=${28} />`} aoFechar=${aoFechar} largo>
    <div class=${'mac-faixa s-' + s.cor}><span class="mac-luz"></span><b>${s.rotulo}</b>
      <span>${!s.batendo && s.min !== null && s.cor !== 'cinza' ? `${tempoTexto(s.min)} sem iniciar · ` : ''}tempo médio ${s.T} min</span></div>
    <div class="titulo-com-acao"><h3>Fila desta masseira</h3></div>
    <p class="nota">Primeiro o que já tem a base aqui, na ordem do PCP. Quando uma base chega, ela entra no lugar dela sozinha.</p>
    ${!fila.length ? html`<${Vazio} texto="Nada programado para esta masseira hoje." />`
      : html`<div class="fila">${agruparFila(fila, dados).map((g, i) => {
        // v2.29: lançamentos da MESMA massa (ex.: uma marca + "a definir") aparecem somados para o padeiro;
        // as ações usam o lançamento certo (o 1º da fila que tem a base pronta / a caminho)
        const l = somarFila(g);
        const f = dados.mapa.ficha.get(l.ficha_id);
        const podeIniciar = l.pronto > 0;
        const comPronto = g.find((x) => x.pronto > 0); const comCaminho = g.find((x) => x.a_caminho > 0);
        const agora = primeira && g.some((x) => x.programacao_id === primeira.programacao_id);
        const ids = new Set(g.map((x) => x.programacao_id));
        const bsP = fluxo.bateladas.filter((b) => ids.has(b.programacao_id) && b.situacao !== 'cancelada');
        const ultIni = bsP.reduce((u, b) => (!u || String(b.iniciada_em) > String(u.iniciada_em) ? b : u), null);
        const ultFin = bsP.filter((b) => b.finalizada_em).reduce((u, b) => (!u || String(b.finalizada_em) > String(u.finalizada_em) ? b : u), null);
        const batendoAqui = bsP.filter((b) => b.situacao === 'em_producao' && b.maceira_id === m.id);
        const passaNaFrente = !!primeira && etapaFila(l) > 0 && etapaFila(l) < 3 && pri(l) < pri(primeira);
        return html`<div class=${'fila-item' + (podeIniciar ? ' pronto' : '') + (agora ? ' agora' : '')} key=${l.programacao_id}>
          <div class="fila-pos">${i + 1}º</div>
          <div class="fila-info">${agora && html`<span class="fila-agora"><${Icone} nome="play" tam=${16} /> FAZER AGORA</span>`}<b>${f?.nome}</b>
            ${passaNaFrente && html`<span class="fila-prioridade"><${Icone} nome="aviso" tam=${16} /> PRIORIDADE: quando a base chegar, faça antes</span>`}
            <div class="fila-nums">
              <span>Programado <b>${nq(l.programado)}</b></span>
              <span>Recebido <b>${nq(l.recebido)}</b></span>
              <span>Produzido <b>${nq(l.iniciado)}</b></span>
              <span class="n-pronto">Sobrando <b>${nq(l.pronto)}</b></span>
              ${l.a_caminho > 0 && html`<span>A caminho <b>${nq(l.a_caminho)}</b></span>`}
              ${l.a_pesar + l.na_pesagem > 0 && html`<span>Na pesagem <b>${nq(l.a_pesar + l.na_pesagem)}</b></span>`}
              ${l.devolvido > 0 && html`<span class="n-perda">Devolvidos <b>${nq(l.devolvido)}</b></span>`}
              ${Number(l.perdidas || 0) > 0 && html`<span class="n-perda">Massas perdidas <b>${nq(l.perdidas)}</b></span>`}
            </div>
            ${(ultIni || ultFin) && html`<div class="fila-ult">
              ${ultIni && html`<span>Últ. iniciada <b>${hora(ultIni.iniciada_em)}</b> · ${nomeOp(ultIni.operador_id)}</span>`}
              ${ultFin && html`<span>Últ. finalizada <b>${hora(ultFin.finalizada_em)}</b> · ${nomeOp(ultFin.finalizada_operador_id || ultFin.operador_id)}</span>`}
            </div>`}
            ${l.operador_id && html`<small>Padeiro sugerido: ${dados.mapa.operador.get(l.operador_id)?.nome}</small>`}
          </div>
          <div class="fila-acoes">
            ${podeIniciar ? html`<button class="btn btn-pri btn-gigante" disabled=${!opera} onClick=${() => iniciar(comPronto, {})}><${Icone} nome="play" tam=${18} /> Iniciar 1 batelada</button>`
              : l.a_caminho > 0 ? html`<button class="btn btn-destaque btn-gigante" disabled=${!opera} onClick=${() => iniciar(comCaminho, { receber: true })}>Receber e iniciar</button>`
              : html`<span class="fila-espera">${l.iniciado >= l.programado ? 'Tudo iniciado ✔' : 'Aguardando a pesagem'}</span>`}
            ${(batendoAqui.length > 0 || (opera && l.pronto > 0)) && html`<div class="fila-acoes2">
              ${batendoAqui.length > 0 && html`<button class="btn-afinalizar" disabled=${!opera} onClick=${() => aoFinalizar(batendoAqui)}
                title="Bateladas desta receita que começaram e ainda não foram finalizadas"><${Icone} nome="aviso" tam=${15} /> ${batendoAqui.length} a finalizar</button>`}
              ${opera && l.pronto > 0 && html`<button type="button" class="btn btn-contorno btn-devolver" onClick=${exigirAcao(() => setAcao(comPronto))}><${Icone} nome="devolver" tam=${18} /> Devolver</button>`}
            </div>`}
          </div>
        </div>`;
      })}</div>`}
    <h3>Bateladas de hoje nesta masseira</h3>
    ${batidas.length ? html`<div class="batidas">${batidas.slice(0, 12).map((b, i) => html`<span class=${'batida ' + b.situacao}>
      <b>${batidas.length - i}ª</b> · ${dados.mapa.ficha.get(b.ficha_id)?.nome} · ${hora(b.iniciada_em)}${b.finalizada_em ? ` → ${hora(b.finalizada_em)}` : ' → batendo'} · ${dados.mapa.operador.get(b.operador_id)?.nome || ''}
      <${SeloTempo} estado=${estadoTempo(duracaoBatelada(b, agora), prazoBatelada(dados, b.ficha_id, m))} min=${duracaoBatelada(b, agora)} /></span>`)}</div>` : html`<p class="nota">Nenhuma batelada iniciada hoje.</p>`}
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
      <div><b>Transferência nº ${t.id}</b><small>enviado ${t.enviado_em ? `há ${tempoTexto(minutos(t.enviado_em))}` : ''}</small>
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
