// =====================================================================
// PESAGEM (tablet da balança) · v2.43 (decisão 001 do chat, 13/12/2026)
// O tablet fica com um usuário só (papel "pesagem") e mostra SÓ esta tela, sem menu.
// Olhar é livre. Cada AÇÃO pede o nome e a senha de 6 números da operadora; depois da ação ela sai sozinha.
// v2.43: abas · A pesar (por data de produção) · Na pesagem (bases aqui, por data, e "Sem programação")
//        · Transferências · Feito hoje · Atrasados. Pesou = fica na pesagem; o envio é um botão
//        (data de hoje = vai na hora; data futura = agendado, os padeiros só veem a partir das 00:00 do dia).
// O mesmo painel aparece na tela "Programação e pesagem" (aba Pesagem), sem pedir a senha (quem entrou é quem fez).
// =====================================================================
import { html, useState, useEffect, useApp, Cabecalho, EtiquetaPendencia, Modal, Campo, Numero, Escolher, Carregando, Abas, useAcao, avisar, n } from '../ui.js';
// v2.49 (decisão 005): "Apontar perda" direto no card (antes no "Mais ações"); "Mudar o dia" só a engenharia;
// avisos da pesagem com o que fazer e um botão; a diferença no recebimento a própria pesagem resolve.
import { num, qu, hojeISO, somarDias, diaLocal } from '../util.js';
import { Icone } from '../icones.js';
import { EntrarOperador } from '../entrar-operador.js';
import { useFluxo, localTipo } from '../producao-util.js';
import { AvisoPesagem } from './ordem-pesagem.js';
import { ModalBaixa, ModalBaixaGrupo, useProducoes } from './producao.js';
import { FaixaGrupo, CardMistura, Numeros, Marca, ModalUsar, ModalEnviar, ModalRemarcar, ModalCancelarEnvio, ModalReceberDevolucao,
  ModalDescartar, ModalResolverDiferenca, useAlertasProducao, faixaDaData, diaTexto, diaSem, diaCurto, paraQuando, haQuanto, diasDesde, ddmm, diaBr, pesadasQuando, bases, concorda, umSo, nq, hora } from '../misturas.js';

export function TelaPesagemTablet() {
  const [pedindo, setPedindo] = useState(null);     // função que roda depois do nome + senha
  const comOperador = (f) => setPedindo(() => f);
  // v2.49: o título fica dentro do painel, com as ETIQUETAS DE PENDÊNCIA ao lado (premissa de 17/12: nada de faixa)
  return html`<div class="pesagem-tablet">
    <${PainelPesagem} comOperador=${comOperador} titulo="Pesagem"
      faixa=${html`<${AvisoPesagem} comOperador=${(f) => comOperador((op) => f(op))} />`} />
    ${pedindo && html`<${EntrarOperador} area="pesagem" titulo="Quem vai fazer?" aoFechar=${() => setPedindo(null)}
      aoEntrar=${(o) => { const f = pedindo; setPedindo(null); setTimeout(() => f(o), 0); }} />`}
  </div>`;
}

const somar = (l, c = 'quantidade') => l.reduce((s, x) => s + Number(x[c] || 0), 0);
const aberta = (pg) => pg.situacao === 'ativa' && !pg.finalizada_em;
const ordemP = (a, b) => (a.prioridade_pesagem ?? 9999) - (b.prioridade_pesagem ?? 9999) || a.id - b.id;
// junta lançamentos da MESMA massa (mesma receita) no mesmo dia: a balança vê uma linha só (v2.29)
function agrupar(lista) {
  const m = new Map();
  lista.forEach((p) => { const k = `${p.data}|${p.ficha_id}|${JSON.stringify(p.itens_alterados || null)}`; m.set(k, [...(m.get(k) || []), p]); });
  return [...m.values()];
}
const porTransfDe = (ls) => [...ls.reduce((m, l) => m.set(l.transferencia_id, [...(m.get(l.transferencia_id) || []), l]), new Map()).values()];
// v2.49: "Apontar perda" direto no card: contorno vermelho, ícone de lixeira (nada de "Mais ações")
const BotaoPerda = ({ aoTocar }) => html`<button type="button" class="btn btn-perigo-contorno btn-acao" onClick=${aoTocar}><${Icone} nome="lixeira" tam=${20} /> Apontar perda</button>`;

// AVISOS DA PESAGEM (v2.49, decisão 005 › B + premissa de 17/12): ETIQUETAS DE PENDÊNCIA compactas ao lado do
// título (nada de faixa). Cada uma diz o que aconteceu e a ação ("Resolver", "Receber", "Ver").
// VERMELHO só o que a pesagem resolve (diferença no recebimento, devolução para receber); CINZA = só para saber.
// soMinhas: na aba da engenharia os avisos dela (AlertasProducao) já mostram diferença, dia que passou e não recebidos
function AvisosPesagem({ difEnvio, devolucoes, naoRecebidos, passouNa, eng, irPara, soMinhas }) {
  const [ver, setVer] = useState(null);
  const qDif = difEnvio.reduce((t, ls) => t + somar(ls), 0);
  const qPas = somar(passouNa);
  const nR = naoRecebidos.length; const nD = devolucoes.length;
  const chips = [
    difEnvio.length > 0 && { id: 'dif', cor: 'vermelho', num: nq(qDif), txt: `${concorda(qDif, 'base', 'bases')} com diferença no recebimento`, bt: 'Resolver', ir: 'transf' },
    nD > 0 && { id: 'dev', cor: 'vermelho', icone: 'devolver', num: nD, txt: `${nD === 1 ? 'devolução' : 'devoluções'} da masseira`, bt: 'Receber', ir: 'transf' },
    passouNa.length > 0 && { id: 'pas', cor: eng ? 'vermelho' : 'cinza', icone: 'relogio', num: nq(qPas), txt: `${concorda(qPas, 'base', 'bases')} de dia que passou${eng ? '' : ': a engenharia remarca'}`, bt: eng ? 'Remarcar' : 'Ver', ir: 'na' },
    nR > 0 && { id: 'nr', cor: 'cinza', num: nR, txt: `${nR === 1 ? 'envio não recebido' : 'envios não recebidos'} pela masseira`, bt: 'Ver' },
  ].filter(Boolean).filter((c) => !soMinhas || c.id === 'dev');
  if (!chips.length) return null;
  return html`${chips.map((c) => html`<${EtiquetaPendencia} key=${c.id} cor=${c.cor} icone=${c.icone} numero=${c.num} texto=${c.txt} acao=${c.bt}
      aoTocar=${() => (c.ir ? irPara(c.ir) : setVer(c.id))} />`)}
    ${ver === 'nr' && html`<${Modal} semProtecao titulo="Envios liberados e não recebidos" aoFechar=${() => setVer(null)}>
      <p class="nota">Só para saber: quem recebe é a masseira (envios) ou a pesagem (devoluções). A engenharia também vê.</p>
      <ul class="lista-alertas">${naoRecebidos.map((t) => html`<li key=${t.transferencia_id}>${t.devolucao ? 'Devolução da masseira' : 'Envio da pesagem'} nº ${t.transferencia_id} · ${bases(t.quantidade)} · liberado ${diaTexto(t.liberado)}</li>`)}</ul>
    </${Modal}>`}`;
}
const porData = (lista, campo = 'data') => { const m = new Map(); lista.forEach((x) => m.set(x[campo], [...(m.get(x[campo]) || []), x])); return [...m.entries()].sort((a, b) => String(a[0]).localeCompare(String(b[0]))); };

// comOperador(f): no tablet pede nome + senha e chama f(operadora); fora do tablet chama f(null)
// 2ª revisão dos prints (13/12): abas A pesar · Na pesagem (só o que está aqui e disponível) · Transferências
// (enviado, agendado, voltando, diferença) · Feito hoje · Atrasados (só aparece quando há). Cada card mostra à direita
// o que já aconteceu com as bases daquela receita/dia (Transferido, Agendado, Recebido, Voltando).
// titulo (tablet): o painel desenha o cabeçalho da tela, com as etiquetas de pendência ao lado do título e o
// "Pesagem avulsa" à direita; faixa = aviso de mudança da programação ("Entendi" + senha), logo abaixo do título.
export function PainelPesagem({ comOperador = (f) => f(null), engenharia, titulo, faixa, alertasEng }) {
  const { dados, podeFazer } = useApp();
  const h = hojeISO();
  const pesa = podeFazer('saida_receita');
  const eng = podeFazer('programacao');     // v2.49: mudar o dia (remarcar/antecipar) é só da engenharia
  const [aba, setAba] = useState('apesar');
  const [pop, setPop] = useState(null);             // { tipo, ...dados do pop-up, op }
  const abrir = (tipo, x) => comOperador((op) => setPop({ tipo, ...x, op }));
  const ativas = dados.programacoes.filter(aberta);
  const datas = ativas.map((p) => p.data);
  const de = [somarDias(h, -15), ...datas].filter((d) => d >= somarDias(h, -15)).sort()[0];
  const ate = [somarDias(h, 1), ...datas].sort().slice(-1)[0];
  const fluxo = useFluxo(de, ate);
  const prods = useProducoes(h, h, null);
  const alertas = useAlertasProducao(true);
  if (!fluxo || !prods) return html`${titulo && html`<${Cabecalho} titulo=${titulo} semVoltar semTrilha />`}<${Carregando} />`;
  const fx = new Map((fluxo.fluxo || []).map((x) => [x.programacao_id, x]));
  const pesado = (pg) => Number(fx.get(pg.id)?.pesado || 0);
  const falta = (pg) => Math.max(Number(pg.quantidade) - pesado(pg), 0);
  const ficha = (id) => dados.mapa.ficha.get(id);
  const nomeBase = (id) => ficha(id)?.nome_base || ficha(id)?.nome || 'Massa';
  const lotes = dados.lotes || [];
  const pgDe = (l) => (l.programacao_id ? ativas.find((p) => p.id === l.programacao_id) : null);
  const semProg = lotes.filter((l) => l.situacao === 'pesagem' && !l.programacao_id && !l.data_producao);
  const semProgBons = (fichaId) => semProg.filter((l) => l.ficha_id === fichaId && !l.com_problema);
  // situação das bases das programações "ids" (5º acerto da 3ª revisão: em NÚMEROS, sem etiquetas):
  // Na pesagem + Transferidos pendentes + Recebidos pela operação (+ Agendados) fecham com o Pesado
  // Contas pela situação ATUAL de cada base (não pelo histórico das transferências, que conta também bases que voltaram):
  // Recebidos = Pesado − (na pesagem + a caminho + agendadas + com diferença), assim a soma sempre fecha com o Pesado.
  const situacaoDe = (ids) => {
    const de = (f) => somar(lotes.filter((l) => ids.includes(l.programacao_id) && f(l)));
    const aqui = de((l) => l.situacao === 'pesagem');
    const tr = de((l) => l.situacao === 'enviado' || l.situacao === 'divergencia' || (l.situacao === 'agendado' && l.data_producao <= h));
    const ag = de((l) => l.situacao === 'agendado' && l.data_producao > h);
    const pes = ids.reduce((t, id) => t + Number(fx.get(id)?.pesado || 0), 0);
    return { aqui, tr, ag, rc: Math.max(pes - aqui - tr - ag, 0),
      volt: somar(lotes.filter((l) => l.situacao === 'devolvendo' && ids.includes(l.devolvido_de_prog))) };
  };
  // linha 2 dos números; semAqui = no card da aba "Na pesagem" (o "Na pesagem" já é o número grande da linha 1)
  const linha2 = (sit, data, semAqui) => [
    !semAqui && ['Na pesagem', nq(sit.aqui)], ['Transferidos pendentes', nq(sit.tr)], ['Recebidos pela operação', nq(sit.rc)],
    sit.ag > 0.0001 && [`Agendados (${diaCurto(data)})`, nq(sit.ag)], sit.volt > 0.0001 && ['Voltando', nq(sit.volt)],
  ];

  // ----- A PESAR -----
  const aPesar = ativas.filter((p) => falta(p) > 0.0001).sort(ordemP);
  const atrasados = aPesar.filter((p) => p.data < h);
  const futuros = aPesar.filter((p) => p.data >= h);
  const gruposPesar = porData(agrupar(futuros).map((g) => ({ data: g[0].data, g })));
  // ----- NA PESAGEM (só o que está aqui e disponível) -----
  const naPesagem = lotes.filter((l) => l.situacao === 'pesagem' && l.data_producao);
  const gruposNa = porData(naPesagem, 'data_producao');
  const semProgGrupos = [...semProg.reduce((m, l) => { const k = `${l.ficha_id}|${l.com_problema}`; return m.set(k, [...(m.get(k) || []), l]); }, new Map()).values()];
  // ----- TRANSFERÊNCIAS -----
  const pes = localTipo(dados, 'pesagem'); const mac = localTipo(dados, 'maceiras');
  const devolucoes = dados.transferencias.filter((t) => t.situacao === 'enviada' && mac && pes && t.origem_id === mac.id && t.destino_id === pes.id);
  const divergencias = lotes.filter((l) => l.situacao === 'divergencia');
  const transfDe = (id) => dados.transferencias.find((t) => t.id === id);
  const daPesagem = (l) => { const t = transfDe(l.transferencia_id); return t ? t.origem_id === pes?.id : !l.devolvido_de_prog; };
  const difEnvio = porTransfDe(divergencias.filter(daPesagem));
  const difDevol = divergencias.filter((l) => !daPesagem(l));
  const naoRecebidos = (alertas?.nao_recebidas || []);
  const passouNa = lotes.filter((l) => l.situacao === 'pesagem' && l.data_producao && l.data_producao < h);
  const indo = lotes.filter((l) => l.situacao === 'enviado' || (l.situacao === 'agendado' && l.data_producao <= h));
  const agendados = lotes.filter((l) => l.situacao === 'agendado' && l.data_producao > h);
  const porTransf = porTransfDe;
  const gIndo = porTransf(indo); const gAgd = porTransf(agendados).sort((a, b) => String(a[0].data_producao).localeCompare(String(b[0].data_producao)));
  // ----- FEITO HOJE -----
  const feitoHoje = prods.filter((p) => diaLocal(p.data_hora) === h);
  const gAtras = agrupar(atrasados);

  const nCards = (grupos) => grupos.reduce((s, [, l]) => s + l.length, 0);
  const porProgDe = (ls) => [...ls.reduce((m, l) => { const k = l.programacao_id || 'a' + l.ficha_id; return m.set(k, [...(m.get(k) || []), l]); }, new Map()).values()];
  const qNa = gruposNa.reduce((s, [, ls]) => s + porProgDe(ls).length, 0) + semProgGrupos.length;
  const qTr = gIndo.length + gAgd.length + devolucoes.length + difEnvio.length + difDevol.length;
  const abas = [
    { id: 'apesar', icone: 'balanca', titulo: 'A pesar', conta: nCards(gruposPesar), cor: 'amarelo' },
    { id: 'na', icone: 'caixa', titulo: 'Na pesagem', conta: qNa, cor: 'azul' },
    { id: 'transf', icone: 'transferencias', titulo: 'Transfe\u00ADrências', conta: qTr, cor: devolucoes.length || difEnvio.length ? 'vermelho' : 'azul' },
    { id: 'feito', icone: 'check', titulo: 'Feito hoje', conta: feitoHoje.length },
    gAtras.length > 0 && { id: 'atrasados', icone: 'relogio', titulo: 'Atrasados', conta: gAtras.length },
  ].filter(Boolean);
  const abaAtiva = abas.some((a) => a.id === aba) ? aba : 'apesar';
  // destinos para remarcar/antecipar: programações da mesma massa, de hoje em diante, que ainda faltam pesar
  const destinosDe = (fichaId, progOrigem) => ativas.filter((p) => p.ficha_id === fichaId && p.data >= h && p.id !== progOrigem && falta(p) > 0.0001)
    .sort((a, b) => a.data.localeCompare(b.data) || ordemP(a, b)).map((p) => ({ id: p.id, data: p.data, falta: falta(p) }));
  const nomeT = (ls, t) => { const fId = ls[0]?.ficha_id || dados.mapa.produto.get(dados.transfItens.find((i) => i.transferencia_id === t?.id)?.produto_id)?.ficha_id; return fId ? nomeBase(fId) : 'Base'; };

  const etiquetas = html`${alertasEng}<${AvisosPesagem} difEnvio=${difEnvio} devolucoes=${devolucoes} naoRecebidos=${naoRecebidos} passouNa=${passouNa} eng=${eng}
      irPara=${setAba} soMinhas=${!!alertasEng} />`;
  const temPend = !!alertasEng || difEnvio.length > 0 || devolucoes.length > 0 || passouNa.length > 0 || naoRecebidos.length > 0;
  const botaoAvulsa = pesa && html`<button type="button" class="btn btn-contorno btn-pop" onClick=${() => abrir('avulsa', {})}><${Icone} nome="mais" tam=${20} /> Pesagem avulsa</button>`;
  return html`${titulo && html`<${Cabecalho} titulo=${titulo} semVoltar semTrilha pendencias=${temPend && etiquetas}>${botaoAvulsa}</${Cabecalho}>`}
  ${faixa}
  <div class="painel-pesagem">
    ${!titulo && (pesa || temPend) && html`<div class="pp-topo"><div class="etiq-pend-lista" role="status">${temPend && etiquetas}</div>${botaoAvulsa}</div>`}
    <${Abas} abas=${abas} ativa=${abaAtiva} aoMudar=${setAba} />

    ${abaAtiva === 'apesar' && html`
      ${!gruposPesar.length && html`<p class="vazio-grande"><${Icone} nome="finalizar" tam=${28} /> Nada para pesar. Tudo que foi programado já foi pesado.</p>`}
      ${gruposPesar.map(([data, gs]) => { const fx2 = faixaDaData(data); return html`<section key=${data}>
        <${FaixaGrupo} cor=${fx2.cor} titulo=${fx2.titulo} />
        <div class="cm-lista">${gs.map(({ g }, i) => {
          const p = g[0]; const f = ficha(p.ficha_id);
          const tot = g.reduce((s, x) => s + falta(x), 0); const pes2 = g.reduce((s, x) => s + pesado(x), 0);
          const bons = semProgBons(p.ficha_id); const disp = somar(bons);
          const alvo = g.find((x) => falta(x) > 0.0001);
          const usarQ = Math.min(disp, falta(alvo));
          const macs = [...new Set(g.map((x) => dados.mapa.linha?.get(x.linha_id)?.nome).filter(Boolean))].map((x) => `Linha ${x}`);
          const pesar = () => abrir('pesar', { g });
          return html`<${CardMistura} key=${p.id} cor=${fx2.cor} titulo=${html`${data === h ? html`<span class="cm-pos">${i + 1}º</span>` : ''}${nomeBase(p.ficha_id)}`}
            faz=${disp > 0.0001 ? { cor: 'amarelo', icone: 'aviso', texto: `Use antes ${concorda(disp, 'a base parada', `as ${bases(disp)} paradas`)} aqui` } : null}
            etiquetas=${p.itens_alterados && html`<${Marca} cor="amarelo" icone="trocar">receita alterada</${Marca}>`}
            acoes=${pesa && html`${disp > 0.0001 && html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('usar', { g, pg: alvo, lotesSem: bons, info: { programado: Number(alvo.quantidade), pesado: pesado(alvo), doEstoque: Number(fx.get(alvo.id)?.do_estoque || 0) } })}>
                <${Icone} nome="balde" tam=${20} /> Usar ${nq(usarQ)}</button>`}
              <button type="button" class=${'btn btn-acao ' + (disp > 0.0001 ? 'btn-contorno' : 'btn-azul')} onClick=${pesar}><${Icone} nome="saidas" tam=${20} /> Pesar</button>`}>
            <${Numeros} itens=${[['Falta pesar', nq(tot), true], ['Programado', nq(somar(g))], ['Pesado', nq(pes2)]]} />
            <${Numeros} itens=${linha2(situacaoDe(g.map((x) => x.id)), data)} />
            ${macs.length > 0 && html`<small class="cm-sub">${macs.join(' · ')}${f?.nome_base && f.nome !== f.nome_base ? ` · massa ${f.nome}` : ''}</small>`}
          </${CardMistura}>`;
        })}</div></section>`; })}`}

    ${abaAtiva === 'na' && html`
      ${gruposNa.map(([data, ls]) => {
        const fx2 = faixaDaData(data); const passou = data < h;
        return html`<section key=${data}><${FaixaGrupo} cor=${fx2.cor} titulo=${passou ? `${fx2.titulo} · ${eng ? 'remarque para hoje' : 'a engenharia remarca'}` : fx2.titulo} />
          <div class="cm-lista">${porProgDe(ls).map((g) => {
            const l0 = g[0]; const nome = nomeBase(l0.ficha_id);
            const qPes = somar(g);
            const maisVelho = g.map((l) => l.pesado_em).sort()[0];
            const destinos = destinosDe(l0.ficha_id, l0.programacao_id);
            const acaoPri = passou
              ? (eng ? html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('remarcar', { lotes: g, nome, dataAtual: data, destinos })}><${Icone} nome="calendario" tam=${20} /> Remarcar</button>` : null)
              : pesa ? html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('enviar', { lotes: g, nome, data })}><${Icone} nome="caminhao" tam=${20} /> ${data === h ? 'Enviar agora' : `Enviar p/ ${paraQuando(data)}`}</button>` : null;
            return html`<${CardMistura} key=${l0.id} cor=${fx2.cor} titulo=${nome}
              faz=${passou && !eng ? { cor: 'vermelho', icone: 'relogio', texto: 'Esperando a engenharia remarcar' } : null}
              etiquetas=${html`${!l0.programacao_id ? html`<${Marca} cor="cinza">avulsa</${Marca}>` : ''}${g.some((l) => l.do_estoque) ? html`<${Marca} cor="azul" icone="balde">do estoque</${Marca}>` : ''}
                ${g.some((l) => l.origem === 'devolvida') ? html`<${Marca} cor="azul" icone="devolver">devolvida</${Marca}>` : ''}${g.some((l) => l.troca_ingrediente) ? html`<${Marca} cor="amarelo" icone="trocar">troca de ingrediente</${Marca}>` : ''}`}
              acoes=${(pesa || eng || engenharia) && html`${acaoPri}
                ${pesa && html`<${BotaoPerda} aoTocar=${() => abrir('descartar', { lotes: g, nome })} />`}
                ${eng && !passou && html`<button type="button" class="btn btn-discreto" onClick=${() => abrir('remarcar', { lotes: g, nome, dataAtual: data, destinos })}><${Icone} nome="calendario" tam=${18} /> Mudar o dia</button>`}`}>
              <${Numeros} itens=${[['Na pesagem', bases(qPes), true], ...(pgDe(l0) ? [['Programado', nq(pgDe(l0).quantidade)], ['Pesado', nq(pesado(pgDe(l0)))]] : [])]} />
              ${pgDe(l0) && html`<${Numeros} itens=${linha2(situacaoDe([l0.programacao_id]), data, true)} />`}
              ${maisVelho && html`<small class="cm-sub">${umSo(somar(g)) ? 'Pesada' : 'Pesadas'} ${pesadasQuando(g)} (${haQuanto(maisVelho)})</small>`}
            </${CardMistura}>`;
          })}</div></section>`;
      })}

      ${semProgGrupos.length > 0 && html`<${FaixaGrupo} cor="cinza" icone="balde" titulo="Sem programação" />
        <p class="nota">Bases que ficaram sem programação (cancelada, remarcada ou devolvidas). Para usar, toque em <b>Usar</b> no card da massa, na aba "A pesar".</p>
        <div class="cm-lista">${semProgGrupos.map((g) => {
          const l0 = g[0]; const nome = nomeBase(l0.ficha_id); const prob = l0.com_problema;
          const dev = g.filter((l) => l.origem === 'devolvida');
          const desde = g.map((l) => (l.origem === 'devolvida' && l.devolvido_em) || l.pesado_em).filter(Boolean).sort()[0];
          const dias = diasDesde(desde);
          const parada = dias >= 1 ? { cor: dias >= 2 ? 'vermelho' : 'amarelo', icone: 'relogio', texto: `Parada há ${dias} ${dias === 1 ? 'dia' : 'dias'}` } : null;
          return html`<${CardMistura} key=${l0.id} cor=${prob ? 'vermelho' : 'cinza'} titulo=${nome}
            faz=${prob ? { cor: 'vermelho', icone: 'aviso', texto: 'Voltou com problema: aponte a perda' } : parada}
            etiquetas=${html`${prob && parada ? html`<${Marca} cor=${parada.cor} icone="relogio">${parada.texto}</${Marca}>` : ''}${g.some((l) => l.troca_ingrediente) ? html`<${Marca} cor="amarelo" icone="trocar">troca de ingrediente</${Marca}>` : ''}`}
            acoes=${pesa && (prob ? html`<button type="button" class="btn btn-vermelho btn-acao" onClick=${() => abrir('descartar', { lotes: g, nome, padrao: somar(g) })}><${Icone} nome="lixeira" tam=${20} /> Apontar perda</button>`
              : html`<${BotaoPerda} aoTocar=${() => abrir('descartar', { lotes: g, nome })} />`)}>
            <${Numeros} itens=${[['Aqui na pesagem', bases(somar(g)), true]]} />
            <small class="cm-sub">${umSo(somar(g)) ? 'Pesada' : 'Pesadas'} ${pesadasQuando(g)}${dev.length ? ` · ${concorda(somar(dev), 'devolvida', 'devolvidas')} da masseira em ${ddmm(diaBr(dev[0].devolvido_em || dev[0].pesado_em))}${dev[0].motivo_texto ? `: ${dev[0].motivo_texto}` : ''}` : ''}</small>
          </${CardMistura}>`;
        })}</div>`}
      ${!qNa && html`<p class="vazio-grande"><${Icone} nome="finalizar" tam=${28} /> Nenhuma base parada na pesagem.</p>`}`}

    ${abaAtiva === 'transf' && html`
      ${!qTr && html`<p class="vazio-grande"><${Icone} nome="finalizar" tam=${28} /> Nenhuma transferência em andamento.</p>`}
      ${devolucoes.length > 0 && html`<${FaixaGrupo} cor="amarelo" icone="devolver" titulo="Voltando para você: receber" />
        <div class="cm-lista">${devolucoes.map((t) => {
          const its = dados.transfItens.filter((i) => i.transferencia_id === t.id);
          const ls = lotes.filter((l) => l.transferencia_id === t.id && l.situacao === 'devolvendo');
          const nome = nomeT(ls, t);
          const motivo = ls[0]?.motivo_texto || String(t.observacao || '').replace(/^Devolução da masseira: /, '');
          const quem = dados.mapa.operador.get(t.operador_id)?.nome;
          const prob = ls.some((l) => l.com_problema);
          return html`<${CardMistura} key=${t.id} cor="amarelo" titulo=${nome}
            faz=${{ cor: 'amarelo', icone: 'devolver', texto: `Receber ${bases(somar(its))}` }}
            etiquetas=${prob && html`<${Marca} cor="vermelho" icone="aviso">massa com problema</${Marca}>`}
            acoes=${pesa && html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('receber', { t, itens: its, nome, motivo, problema: prob })}><${Icone} nome="finalizar" tam=${20} /> Receber</button>`}>
            <small class="cm-sub">Devolvida ${t.enviado_em ? `${haQuanto(t.enviado_em)} às ${hora(t.enviado_em)}` : ''}${quem ? ` por ${quem}` : ''}${motivo ? ` · ${motivo}` : ''}</small>
          </${CardMistura}>`;
        })}</div>`}
      ${difEnvio.length > 0 && html`<${FaixaGrupo} cor="vermelho" icone="aviso" titulo="Diferença no recebimento: resolva" />
        <div class="cm-lista">${difEnvio.map((ls) => { const q = somar(ls); const nome = nomeBase(ls[0].ficha_id); return html`<${CardMistura} key=${'d' + ls[0].transferencia_id} cor="vermelho" titulo=${nome}
          faz=${{ cor: 'vermelho', icone: 'aviso', texto: `A masseira recebeu ${bases(q)} a menos` }}
          acoes=${pesa && html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('diferenca', { transferenciaId: ls[0].transferencia_id, lotes: ls, nome })}><${Icone} nome="caminhao" tam=${20} /> Enviar de novo</button>
            <${BotaoPerda} aoTocar=${() => abrir('diferenca', { transferenciaId: ls[0].transferencia_id, lotes: ls, nome })} />`}>
          <small class="cm-sub">Achou ${concorda(q, 'a base', 'as bases')}? Envie de novo. Perdeu? Aponte a perda. ${ls[0].data_producao ? `Produção de ${diaTexto(ls[0].data_producao)}.` : ''}</small>
        </${CardMistura}>`; })}</div>`}
      ${difDevol.length > 0 && html`<${FaixaGrupo} cor="cinza" icone="aviso" titulo="Diferença na devolução: a engenharia confere" />
        <div class="cm-lista cm-secundario">${difDevol.map((l) => html`<${CardMistura} key=${'v' + l.id} cor="cinza" titulo=${nomeBase(l.ficha_id)}
          faz=${{ cor: 'cinza', icone: 'aviso', texto: `Não ${concorda(l.quantidade, 'chegou', 'chegaram')} ${bases(l.quantidade)} da devolução` }}>
          <small class="cm-sub">Só para saber: a engenharia foi avisada e vai conferir com a masseira.</small>
        </${CardMistura}>`)}</div>`}
      ${gIndo.length > 0 && html`<${FaixaGrupo} cor="azul" icone="setaDir" titulo="Enviado: esperando a masseira receber" />
        <div class="cm-lista">${gIndo.map((ls) => {
          const t = dados.transferencias.find((x) => x.id === ls[0].transferencia_id);
          return html`<${CardMistura} key=${'e' + ls[0].transferencia_id} cor="azul" titulo=${nomeT(ls, t)}
            faz=${{ cor: 'azul', icone: 'setaDir', texto: `Enviado ${bases(somar(ls))}` }}>
            <small class="cm-sub">${t?.enviado_em ? `Saiu ${haQuanto(t.enviado_em)} às ${hora(t.enviado_em)}` : 'Enviado'}${ls[0].data_producao ? ` · produção de ${diaTexto(ls[0].data_producao)}` : ''}</small>
          </${CardMistura}>`;
        })}</div>`}
      ${gAgd.length > 0 && html`<${FaixaGrupo} cor="azul" icone="relogio" titulo="Agendado: separado aqui, a masseira busca na data" />
        <div class="cm-lista">${gAgd.map((ls) => {
          const data = ls[0].data_producao; const nome = nomeBase(ls[0].ficha_id);
          const qtd = somar(ls); const destinos = destinosDe(ls[0].ficha_id, ls[0].programacao_id);
          return html`<${CardMistura} key=${'a' + ls[0].transferencia_id} cor="azul" titulo=${nome}
            faz=${{ cor: 'azul', icone: 'relogio', texto: `Agendado ${bases(qtd)} · ${diaSem(data)} ${ddmm(data)}` }}
            acoes=${(pesa || eng) && html`<button type="button" class="btn btn-contorno btn-acao" onClick=${() => abrir('cancelarEnvio', { transferenciaId: ls[0].transferencia_id, qtd, nome, data })}><${Icone} nome="voltar" tam=${20} /> Cancelar agendamento</button>
              ${eng && html`<button type="button" class="btn btn-discreto" onClick=${() => abrir('remarcar', { lotes: ls, nome, dataAtual: data, destinos })}><${Icone} nome="calendario" tam=${18} /> Mudar o dia</button>`}`}>
            <small class="cm-sub">A masseira vê a partir das 00:00 de ${diaTexto(data)}.</small>
          </${CardMistura}>`;
        })}</div>`}`}

    ${abaAtiva === 'feito' && html`<${FeitoHoje} prods=${feitoHoje} nomeBase=${nomeBase} />`}

    ${abaAtiva === 'atrasados' && html`<${FaixaGrupo} cor="cinza" icone="relogio" titulo="Atrasados: dia que já passou" />
      <p class="nota">Só para saber. Para recuperar, a engenharia aumenta a programação de hoje.</p>
      <div class="cm-lista cm-secundario">${gAtras.map((g) => html`<${CardMistura} key=${g[0].id} cor="cinza" titulo=${nomeBase(g[0].ficha_id)}>
        <small class="cm-sub">Era para ${diaTexto(g[0].data)}</small>
        <${Numeros} itens=${[['Não pesado', nq(g.reduce((s, x) => s + falta(x), 0))], ['Programado', nq(somar(g))], ['Pesado', nq(g.reduce((s, x) => s + pesado(x), 0))]]} />
      </${CardMistura}>`)}</div>`}

    ${pop?.tipo === 'pesar' && (pop.g.length > 1
      ? html`<${ModalBaixaGrupo} linhas=${pop.g} feito=${pesado} operador=${pop.op} aoFechar=${() => setPop(null)}
          aoTrocar=${() => setPop({ ...pop, g: [pop.g[0]] })} />`
      : html`<${ModalBaixa} pg=${pop.g[0]} feito=${pesado(pop.g[0])} operador=${pop.op} aoFechar=${() => setPop(null)} />`)}
    ${pop?.tipo === 'avulsa' && html`<${BaseAvulsa} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'usar' && html`<${ModalUsar} pg=${pop.pg} nome=${nomeBase(pop.pg.ficha_id)} lotesSem=${pop.lotesSem} info=${pop.info} operador=${pop.op}
      aoFechar=${() => setPop(null)} aoPesar=${() => setPop({ tipo: 'pesar', g: pop.g, op: pop.op })} />`}
    ${pop?.tipo === 'enviar' && html`<${ModalEnviar} lotes=${pop.lotes} nome=${pop.nome} data=${pop.data} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'remarcar' && html`<${ModalRemarcar} lotes=${pop.lotes} nome=${pop.nome} dataAtual=${pop.dataAtual} destinos=${pop.destinos} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'cancelarEnvio' && html`<${ModalCancelarEnvio} ...${pop} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'receber' && html`<${ModalReceberDevolucao} t=${pop.t} itens=${pop.itens} nome=${pop.nome} motivo=${pop.motivo} problema=${pop.problema} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'diferenca' && html`<${ModalResolverDiferenca} transferenciaId=${pop.transferenciaId} lotes=${pop.lotes} nome=${pop.nome} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'descartar' && html`<${ModalDescartar} lotes=${pop.lotes} nome=${pop.nome} padrao=${pop.padrao} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
  </div>`;
}

// FEITO HOJE: cada pesagem do dia (da programação e avulsas) e onde as bases estão agora
const SITUACAO = { pesagem: 'Na pesagem', agendado: 'Agendado', enviado: 'Enviado', recebido: 'Recebido', devolvendo: 'Devolvido', divergencia: 'Diferença', descartado: 'Descartado' };
const COR_SIT = { pesagem: 'cinza', agendado: 'azul', enviado: 'azul', recebido: 'verde', devolvendo: 'amarelo', divergencia: 'vermelho', descartado: 'vermelho' };
function FeitoHoje({ prods, nomeBase }) {
  const { dados, api } = useApp();
  const [lotes, setLotes] = useState(null);
  const ids = prods.map((p) => p.id).join(',');
  useEffect(() => {
    let vivo = true;
    if (!prods.length) { setLotes([]); return undefined; }
    api.listar('misturas_lotes', { em: { producao_id: prods.map((p) => p.id) } }).then((l) => { if (vivo) setLotes(l); }).catch(() => { if (vivo) setLotes([]); });
    return () => { vivo = false; };
  }, [ids, dados.carregadoEm]);
  const h = hojeISO();
  if (!lotes) return html`<${Carregando} />`;
  const lista = [...prods].sort((a, b) => String(b.data_hora).localeCompare(String(a.data_hora)));
  const quem = (p) => dados.mapa.operador.get(p.operador_id)?.nome || dados.mapa.perfil.get(p.usuario_id)?.nome || '';
  const transf = (id) => dados.transferencias.find((t) => t.id === id);
  return html`<${FaixaGrupo} cor="cinza" icone="relogio" titulo=${`Feito hoje · ${diaTexto(h)}`} />
    ${!lista.length ? html`<p class="vazio-grande">Nada pesado hoje ainda.</p>` : html`<div class="cm-lista">${lista.map((p) => {
      const ls = lotes.filter((l) => l.producao_id === p.id);
      const sit = [...ls.reduce((m, l) => {
        const k = l.situacao === 'pesagem' && !l.data_producao ? 'semprog' : l.situacao;
        return m.set(k, (m.get(k) || 0) + Number(l.quantidade));
      }, new Map()).entries()];
      const rot = (k) => {
        if (k === 'semprog') return 'Sem programação';
        if (k === 'agendado') { const d = ls.find((l) => l.situacao === 'agendado')?.data_producao; return `Agendado · ${diaCurto(d)}`; }
        if (k === 'enviado') { const t = transf(ls.find((l) => l.situacao === 'enviado')?.transferencia_id); return t?.enviado_em ? `Enviado ${hora(t.enviado_em)}` : 'Enviado'; }
        return SITUACAO[k] || k;
      };
      const pg = dados.programacoes.find((x) => x.id === p.programacao_id);
      return html`<${CardMistura} key=${p.id} cor="cinza" titulo=${html`<span class="cm-hora">${hora(p.data_hora)}</span>${nomeBase(p.ficha_id)}`}
        etiquetas=${html`${!p.programacao_id ? html`<${Marca} cor="cinza">avulsa</${Marca}>` : ''}${p.alterada ? html`<${Marca} cor="amarelo" icone="trocar">troca de ingrediente</${Marca}>` : ''}`}>
        <${Numeros} itens=${[['Pesado', bases(Number(p.multiplicador)), true], ['Quem pesou', quem(p) || '–'], pg && ['Produção de', diaTexto(pg.data)]]} />
        <span class="cm-situacoes">${sit.length ? sit.map(([k, q]) => html`<${Marca} key=${k} cor=${k === 'semprog' ? 'cinza' : COR_SIT[k]}>${rot(k)} · ${nq(q)}</${Marca}>`) : html`<${Marca} cor="cinza">–</${Marca}>`}</span>
      </${CardMistura}>`;
    })}</div>`}`;
}

// PESAGEM AVULSA (fora da programação): não é o normal; o motivo é obrigatório (quem pediu e por quê).
// v2.43: escolhe a DATA DE PRODUÇÃO (padrão hoje). A base fica na pesagem e é enviada pelo botão Enviar.
function BaseAvulsa({ operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const h = hojeISO();
  const [ficha, setFicha] = useState(null);
  const [q, setQ] = useState('1');
  const [motivo, setMotivo] = useState('');
  const [dia, setDia] = useState(h);
  const [outraData, setOutraData] = useState(false);
  const [ocupado, executar] = useAcao();
  // as BASES (e receitas do modelo antigo): o que a balança faz. As massas em cascata ficam de fora (são da masseira).
  const fichas = dados.fichas.filter((f) => f.ativo && dados.mapa.celula?.get(f.celula_id)?.area !== 'masseira');
  const f = dados.mapa.ficha.get(ficha);
  async function ok() {
    if (!ficha) return avisar('Escolha a base.', 'erro');
    if (!(n(q) > 0)) return avisar('Informe quantas bases.', 'erro');
    if (motivo.trim().length < 5) return avisar('Escreva o motivo: quem pediu e por quê.', 'erro');
    if (!dia || dia < h) return avisar('Escolha a data de produção (de hoje em diante).', 'erro');
    const r = await executar(() => api.rpc('registrar_producao', { p: { ficha_id: ficha, multiplicador: n(q), data_producao: dia,
      observacao: `Base fora da programação: ${motivo.trim()}`, ...(operador ? { operador_id: operador.id, pin: operador.pin } : {}) } }),
      `Pesado: ${qu(n(q), 'receita')} de ${f?.nome} (fora da programação), para ${diaTexto(dia)}. Está na aba "Na pesagem".`);
    if (r) { await recarregar(true); aoFechar(); }
  }
  const chip = (d, t) => html`<button type="button" class=${'chip' + (dia === d && !outraData ? ' ativo' : '')} aria-pressed=${dia === d && !outraData} onClick=${() => { setDia(d); setOutraData(false); }}>${t}</button>`;
  return html`<${Modal} titulo=${`Pesagem avulsa${operador ? ` · ${operador.nome}` : ''}`} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-pop btn-cinza" onClick=${aoFechar}>Voltar</button>
      <button class="btn btn-pop btn-azul" disabled=${ocupado} onClick=${ok}>${ocupado ? 'Registrando…' : 'Pesar base avulsa'}</button>`}>
    <p class="nota">Use só quando alguém pedir uma base que não está na programação. Fica registrado quem pesou e o motivo.</p>
    <${Campo} rotulo="Qual base" obrigatorio><${Escolher} itens=${fichas} valor=${ficha} aoMudar=${setFicha} rotuloDe=${(x) => `${x.codigo} · ${x.nome}`} /></${Campo}>
    <${Campo} rotulo="Quantas bases" obrigatorio><${Numero} valor=${q} aoMudar=${setQ} /></${Campo}>
    <div class="campo"><span class="campo-rotulo">Para qual dia de produção?</span>
      <div class="chips grandes">${chip(h, 'Hoje')}${chip(somarDias(h, 1), 'Amanhã')}
        <button type="button" class=${'chip' + (outraData ? ' ativo' : '')} aria-pressed=${outraData} onClick=${() => setOutraData(true)}>Escolher data</button></div>
      ${outraData && html`<input class="entrada" type="date" min=${h} aria-label="Data de produção" value=${dia} onChange=${(e) => e.target.value && setDia(e.target.value)} />`}
      <small class="ajuda">Produção de <b>${diaTexto(dia)}</b>.</small></div>
    <${Campo} rotulo="Motivo (quem pediu e por quê)" obrigatorio><textarea class="entrada" rows="3" maxlength="500" value=${motivo} onInput=${(e) => setMotivo(e.target.value)}
      placeholder="Ex.: o gestor pediu 2 bases a mais para adiantar amanhã cedo" /></${Campo}>
    ${f && html`<p class="nota">${num(n(q) || 0, 3)} × ${f.nome}</p>`}
  </${Modal}>`;
}
