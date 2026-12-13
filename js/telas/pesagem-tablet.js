// =====================================================================
// PESAGEM (tablet da balança) · v2.43 (decisão 001 do chat, 13/12/2026)
// O tablet fica com um usuário só (papel "pesagem") e mostra SÓ esta tela, sem menu.
// Olhar é livre. Cada AÇÃO pede o nome e a senha de 6 números da operadora; depois da ação ela sai sozinha.
// v2.43: três abas · A pesar (por data de produção) · Na pesagem (devoluções, baldes por data, "Sem programação")
//        · Feito hoje (tudo o que foi pesado hoje e onde está agora). Pesou = fica na pesagem; o envio é um botão
//        (data de hoje = vai na hora; data futura = agendado, os padeiros só veem a partir das 00:00 do dia).
// O mesmo painel aparece na tela "Programação e pesagem" (aba Pesagem), sem pedir a senha (quem entrou é quem fez).
// =====================================================================
import { html, useState, useEffect, useApp, Cabecalho, Modal, Campo, Numero, Escolher, Carregando, Abas, useAcao, avisar, n } from '../ui.js';
import { num, qu, hojeISO, somarDias, diaLocal } from '../util.js';
import { Icone } from '../icones.js';
import { EntrarOperador } from '../entrar-operador.js';
import { useFluxo, localTipo } from '../producao-util.js';
import { AvisoPesagem } from './ordem-pesagem.js';
import { ModalBaixa, ModalBaixaGrupo, useProducoes } from './producao.js';
import { FaixaGrupo, CardMistura, Numeros, Selo, Marca, MaisAcoes, ModalUsar, ModalEnviar, ModalRemarcar, ModalCancelarEnvio, ModalReceberDevolucao,
  ModalDescartar, faixaDaData, diaTexto, paraQuando, haQuanto, ddmm, baldes, nq, hora } from '../misturas.js';

export function TelaPesagemTablet() {
  const [pedindo, setPedindo] = useState(null);     // função que roda depois do nome + senha
  const comOperador = (f) => setPedindo(() => f);
  return html`<${Cabecalho} titulo="Pesagem" semVoltar semTrilha />
  <div class="pesagem-tablet">
    <${AvisoPesagem} comOperador=${(f) => comOperador((op) => f(op))} />
    <${PainelPesagem} comOperador=${comOperador} />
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
const porData = (lista, campo = 'data') => { const m = new Map(); lista.forEach((x) => m.set(x[campo], [...(m.get(x[campo]) || []), x])); return [...m.entries()].sort((a, b) => String(a[0]).localeCompare(String(b[0]))); };

// comOperador(f): no tablet pede nome + senha e chama f(operadora); fora do tablet chama f(null)
export function PainelPesagem({ comOperador = (f) => f(null), engenharia }) {
  const { dados, podeFazer } = useApp();
  const h = hojeISO();
  const pesa = podeFazer('saida_receita');
  const [aba, setAba] = useState('apesar');
  const [pop, setPop] = useState(null);             // { tipo, ...dados do pop-up, op }
  const abrir = (tipo, x) => comOperador((op) => setPop({ tipo, ...x, op }));
  const ativas = dados.programacoes.filter(aberta);
  const datas = ativas.map((p) => p.data);
  const de = [somarDias(h, -15), ...datas].filter((d) => d >= somarDias(h, -15)).sort()[0];
  const ate = [somarDias(h, 1), ...datas].sort().slice(-1)[0];
  const fluxo = useFluxo(de, ate);
  const prods = useProducoes(h, h, null);
  if (!fluxo || !prods) return html`<${Carregando} />`;
  const fx = new Map((fluxo.fluxo || []).map((x) => [x.programacao_id, x]));
  const pesado = (pg) => Number(fx.get(pg.id)?.pesado || 0);
  const falta = (pg) => Math.max(Number(pg.quantidade) - pesado(pg), 0);
  const ficha = (id) => dados.mapa.ficha.get(id);
  const nomeBase = (id) => ficha(id)?.nome_base || ficha(id)?.nome || 'Massa';
  const lotes = dados.lotes || [];
  const semProg = lotes.filter((l) => l.situacao === 'pesagem' && !l.programacao_id && !l.data_producao);
  const semProgBons = (fichaId) => semProg.filter((l) => l.ficha_id === fichaId && !l.com_problema);

  // ----- A PESAR -----
  const aPesar = ativas.filter((p) => falta(p) > 0.0001).sort(ordemP);
  const atrasados = aPesar.filter((p) => p.data < h);
  const futuros = aPesar.filter((p) => p.data >= h);
  const gruposPesar = porData(agrupar(futuros).map((g) => ({ data: g[0].data, g })));
  // ----- NA PESAGEM -----
  const pes = localTipo(dados, 'pesagem'); const mac = localTipo(dados, 'maceiras');
  const devolucoes = dados.transferencias.filter((t) => t.situacao === 'enviada' && mac && pes && t.origem_id === mac.id && t.destino_id === pes.id);
  const divergencias = lotes.filter((l) => l.situacao === 'divergencia');
  const comData = lotes.filter((l) => ['pesagem', 'agendado'].includes(l.situacao) && l.data_producao);
  const gruposNa = porData(comData, 'data_producao');
  const semProgGrupos = [...semProg.reduce((m, l) => { const k = `${l.ficha_id}|${l.com_problema}`; return m.set(k, [...(m.get(k) || []), l]); }, new Map()).values()];
  // ----- FEITO HOJE -----
  const feitoHoje = prods.filter((p) => diaLocal(p.data_hora) === h);

  const nCards = (grupos) => grupos.reduce((s, [, l]) => s + l.length, 0);
  const qNa = devolucoes.length + divergencias.length + new Set(comData.map((l) => `${l.data_producao}|${l.programacao_id || 'a' + l.ficha_id}`)).size + semProgGrupos.length;
  const abas = [
    { id: 'apesar', titulo: html`A pesar <${Selo} cor="amarelo">${nCards(gruposPesar)}</${Selo}>` },
    { id: 'na', titulo: html`Na pesagem <${Selo} cor="azul">${qNa}</${Selo}>` },
    { id: 'feito', titulo: html`Feito hoje <${Selo} cor="cinza">${feitoHoje.length}</${Selo}>` },
  ];
  // destinos para remarcar/antecipar: programações da mesma massa, de hoje em diante, que ainda faltam pesar
  const destinosDe = (fichaId, progOrigem) => ativas.filter((p) => p.ficha_id === fichaId && p.data >= h && p.id !== progOrigem && falta(p) > 0.0001)
    .sort((a, b) => a.data.localeCompare(b.data) || ordemP(a, b)).map((p) => ({ id: p.id, data: p.data, falta: falta(p) }));

  return html`<div class="painel-pesagem">
    ${pesa && html`<div class="pp-topo">
      <button type="button" class="btn btn-contorno btn-pop" onClick=${() => abrir('avulsa', {})}><${Icone} nome="mais" tam=${20} /> Pesagem avulsa (fora da programação)</button>
    </div>`}
    <${Abas} abas=${abas} ativa=${aba} aoMudar=${setAba} />

    ${aba === 'apesar' && html`
      ${!gruposPesar.length && !atrasados.length && html`<p class="vazio-grande"><${Icone} nome="finalizar" tam=${28} /> Nada para pesar. Tudo que foi programado já foi pesado.</p>`}
      ${gruposPesar.map(([data, gs]) => { const fx2 = faixaDaData(data); return html`<section key=${data}>
        <${FaixaGrupo} cor=${fx2.cor} titulo=${fx2.titulo} />
        <div class="cm-lista">${gs.map(({ g }, i) => {
          const p = g[0]; const f = ficha(p.ficha_id);
          const tot = g.reduce((s, x) => s + falta(x), 0); const pes2 = g.reduce((s, x) => s + pesado(x), 0);
          const est = g.reduce((s, x) => s + Number(fx.get(x.id)?.do_estoque || 0), 0);
          const bons = semProgBons(p.ficha_id); const disp = somar(bons);
          const alvo = g.find((x) => falta(x) > 0.0001);
          const usarQ = Math.min(disp, falta(alvo));
          const macs = [...new Set(g.map((x) => dados.mapa.maceira.get(x.maceira_id)?.nome).filter(Boolean))];
          const pesar = () => abrir('pesar', { g });
          return html`<${CardMistura} key=${p.id} cor=${fx2.cor} titulo=${html`${data === h ? html`<span class="cm-pos">${i + 1}º</span>` : ''}${nomeBase(p.ficha_id)}`}
            etiquetas=${p.itens_alterados && html`<${Marca} cor="amarelo" icone="trocar">receita alterada</${Marca}>`}
            acoes=${pesa && html`${disp > 0.0001 && html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('usar', { pg: alvo, lotesSem: bons, info: { programado: Number(alvo.quantidade), pesado: pesado(alvo), doEstoque: Number(fx.get(alvo.id)?.do_estoque || 0) } })}>
                <${Icone} nome="balde" tam=${20} /> Usar ${nq(usarQ)}</button>`}
              <button type="button" class=${'btn btn-acao ' + (disp > 0.0001 ? 'btn-contorno' : 'btn-azul')} onClick=${pesar}><${Icone} nome="saidas" tam=${20} /> Pesar</button>`}>
            ${macs.length > 0 && html`<small class="cm-sub">${macs.join(' · ')}${f?.nome_base && f.nome !== f.nome_base ? ` · massa ${f.nome}` : ''}</small>`}
            <${Numeros} itens=${[['Programado', nq(somar(g))], [est > 0.0001 ? 'Pesado (do estoque)' : 'Pesado', est > 0.0001 ? `${nq(pes2)} (${nq(est)})` : nq(pes2)], ['Falta pesar', nq(tot), true]]} />
            ${disp > 0.0001 && html`<p class="cm-aviso-amarelo"><${Icone} nome="aviso" tam=${18} /> Você já tem <b>${baldes(disp)}</b> desta massa ${Number(disp) === 1 ? 'parado' : 'parados'} aqui. Use antes de pesar.</p>`}
          </${CardMistura}>`;
        })}</div></section>`; })}
      ${atrasados.length > 0 && html`<${FaixaGrupo} cor="cinza" icone="relogio" titulo="Atrasados: dia que já passou" />
        <p class="nota">Só para saber. Para recuperar, a engenharia aumenta a programação de hoje.</p>
        <div class="cm-lista cm-secundario">${agrupar(atrasados).map((g) => html`<${CardMistura} key=${g[0].id} cor="cinza" titulo=${nomeBase(g[0].ficha_id)}>
          <small class="cm-sub">Era para ${diaTexto(g[0].data)}</small>
          <${Numeros} itens=${[['Programado', nq(somar(g))], ['Pesado', nq(g.reduce((s, x) => s + pesado(x), 0))], ['Não pesado', nq(g.reduce((s, x) => s + falta(x), 0))]]} />
        </${CardMistura}>`)}</div>`}
`}

    ${aba === 'na' && html`
      ${(devolucoes.length > 0 || divergencias.length > 0) && html`<${FaixaGrupo} cor="azul" icone="devolver" titulo="Devoluções das masseiras para receber" />
        <div class="cm-lista">${devolucoes.map((t) => {
          const its = dados.transfItens.filter((i) => i.transferencia_id === t.id);
          const ls = lotes.filter((l) => l.transferencia_id === t.id && l.situacao === 'devolvendo');
          const fId = ls[0]?.ficha_id || dados.mapa.produto.get(its[0]?.produto_id)?.ficha_id;
          const nome = fId ? nomeBase(fId) : (dados.mapa.produto.get(its[0]?.produto_id)?.descricao || 'Base');
          const motivo = ls[0]?.motivo_texto || String(t.observacao || '').replace(/^Devolução da masseira: /, '');
          const quem = dados.mapa.operador.get(t.operador_id)?.nome;
          return html`<${CardMistura} key=${t.id} cor="azul" titulo=${nome}
            etiquetas=${ls.some((l) => l.com_problema) && html`<${Marca} cor="vermelho" icone="aviso">massa com problema</${Marca}>`}
            acoes=${pesa && html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('receber', { t, itens: its, nome, motivo, problema: ls.some((l) => l.com_problema) })}><${Icone} nome="finalizar" tam=${20} /> Receber</button>`}>
            <${Numeros} itens=${[['Devolvido', baldes(somar(its)), true]]} />
            <small class="cm-sub">Devolvido ${t.enviado_em ? `${haQuanto(t.enviado_em)} às ${hora(t.enviado_em)}` : ''}${quem ? ` por ${quem}` : ''}${motivo ? ` · motivo: ${motivo}` : ''}</small>
          </${CardMistura}>`;
        })}
        ${divergencias.map((l) => html`<${CardMistura} key=${'d' + l.id} cor="vermelho" titulo=${nomeBase(l.ficha_id)}
          etiquetas=${html`<${Marca} cor="vermelho" icone="aviso">diferença no recebimento</${Marca}>`}>
          <${Numeros} itens=${[['Não chegou', baldes(l.quantidade), true]]} />
          <small class="cm-sub">Envio nº ${l.transferencia_id}. A engenharia foi avisada e vai conferir.</small>
        </${CardMistura}>`)}</div>`}

      ${gruposNa.map(([data, ls]) => {
        const fx2 = faixaDaData(data); const passou = data < h;
        const porProg = [...ls.reduce((m, l) => { const k = l.programacao_id || 'a' + l.ficha_id; return m.set(k, [...(m.get(k) || []), l]); }, new Map()).values()];
        return html`<section key=${data}><${FaixaGrupo} cor=${fx2.cor} titulo=${passou ? `${fx2.titulo} · remarque para hoje` : fx2.titulo} />
          <div class="cm-lista">${porProg.map((g) => {
            const l0 = g[0]; const nome = nomeBase(l0.ficha_id);
            const naPes = g.filter((l) => l.situacao === 'pesagem'); const agd = g.filter((l) => l.situacao === 'agendado');
            const qPes = somar(naPes);
            const maisVelho = naPes.map((l) => l.pesado_em).sort()[0];
            const envios = [...agd.reduce((m, l) => m.set(l.transferencia_id, [...(m.get(l.transferencia_id) || []), l]), new Map()).entries()];
            const destinos = destinosDe(l0.ficha_id, l0.programacao_id);
            const remarcaveis = [...naPes, ...agd];
            const acaoPri = !pesa || !naPes.length ? null : passou
              ? html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('remarcar', { lotes: remarcaveis, nome, dataAtual: data, destinos })}><${Icone} nome="calendario" tam=${20} /> Remarcar</button>`
              : html`<button type="button" class="btn btn-azul btn-acao" onClick=${() => abrir('enviar', { lotes: naPes, nome, data })}><${Icone} nome="caminhao" tam=${20} /> ${data === h ? 'Enviar agora' : `Enviar p/ ${paraQuando(data)}`}</button>`;
            return html`<${CardMistura} key=${l0.id} cor=${fx2.cor} titulo=${nome}
              etiquetas=${html`${!l0.programacao_id ? html`<${Marca} cor="cinza">avulsa</${Marca}>` : ''}${g.some((l) => l.do_estoque) ? html`<${Marca} cor="azul" icone="balde">do estoque</${Marca}>` : ''}
                ${g.some((l) => l.origem === 'devolvida') ? html`<${Marca} cor="azul" icone="devolver">devolvida</${Marca}>` : ''}${g.some((l) => l.troca_ingrediente) ? html`<${Marca} cor="amarelo" icone="trocar">troca de ingrediente</${Marca}>` : ''}`}
              acoes=${(pesa || engenharia) && html`${acaoPri}
                <${MaisAcoes} titulo=${`${nome} · ${diaTexto(data)}`} acoes=${[
                  !passou && remarcaveis.length && { rotulo: 'Mudar o dia (remarcar ou antecipar)', icone: 'calendario', aoTocar: () => abrir('remarcar', { lotes: remarcaveis, nome, dataAtual: data, destinos }) },
                  ...envios.map(([t, la]) => ({ rotulo: `Cancelar envio agendado (${baldes(somar(la))})`, icone: 'voltar', aoTocar: () => abrir('cancelarEnvio', { transferenciaId: t, qtd: somar(la), nome, data }) })),
                  pesa && naPes.length && { rotulo: 'Descartar baldes', icone: 'lixeira', perigo: true, aoTocar: () => abrir('descartar', { lotes: naPes, nome }) },
                ]} />`}>
              <${Numeros} itens=${[qPes > 0 && ['Na pesagem', baldes(qPes), true], agd.length && ['Agendado', `${baldes(somar(agd))} p/ ${paraQuando(data)}`]]} />
              ${maisVelho && html`<small class="cm-sub">Pesado em ${ddmm(diaLocal(maisVelho))} (${haQuanto(maisVelho)})</small>`}
              ${agd.length > 0 && html`<small class="cm-sub"><${Icone} nome="calendario" tam=${15} /> Os padeiros só veem a partir das 00:00 de ${diaTexto(data)}.</small>`}
            </${CardMistura}>`;
          })}</div></section>`;
      })}

      ${semProgGrupos.length > 0 && html`<${FaixaGrupo} cor="cinza" icone="balde" titulo="Sem programação" />
        <p class="nota">Baldes que ficaram sem programação (cancelada, remarcada ou devolvidos). Para usar, toque em <b>Usar</b> no card da massa, na aba "A pesar".</p>
        <div class="cm-lista">${semProgGrupos.map((g) => {
          const l0 = g[0]; const nome = nomeBase(l0.ficha_id); const prob = l0.com_problema;
          const dev = g.filter((l) => l.origem === 'devolvida');
          return html`<${CardMistura} key=${l0.id} cor=${prob ? 'vermelho' : 'cinza'} titulo=${nome}
            etiquetas=${html`${prob ? html`<${Marca} cor="vermelho" icone="aviso">Devolvida com problema</${Marca}>` : ''}${g.some((l) => l.troca_ingrediente) ? html`<${Marca} cor="amarelo" icone="trocar">troca de ingrediente</${Marca}>` : ''}`}
            acoes=${pesa && (prob ? html`<button type="button" class="btn btn-vermelho btn-acao" onClick=${() => abrir('descartar', { lotes: g, nome })}><${Icone} nome="lixeira" tam=${20} /> Descartar</button>`
              : html`<${MaisAcoes} titulo=${`${nome} · sem programação`} acoes=${[{ rotulo: 'Descartar baldes', icone: 'lixeira', perigo: true, aoTocar: () => abrir('descartar', { lotes: g, nome }) }]} />`)}>
            <${Numeros} itens=${[['Na pesagem', baldes(somar(g)), true]]} />
            <small class="cm-sub">Pesado em ${ddmm(diaLocal(g.map((l) => l.pesado_em).sort()[0]))} (${haQuanto(g.map((l) => l.pesado_em).sort()[0])})${dev.length ? ` · devolvido da masseira em ${ddmm(diaLocal(dev[0].devolvido_em || dev[0].pesado_em))}${dev[0].motivo_texto ? `: ${dev[0].motivo_texto}` : ''}` : ''}</small>
          </${CardMistura}>`;
        })}</div>`}
      ${!qNa && html`<p class="vazio-grande"><${Icone} nome="finalizar" tam=${28} /> Nenhum balde parado na pesagem.</p>`}`}

    ${aba === 'feito' && html`<${FeitoHoje} prods=${feitoHoje} nomeBase=${nomeBase} />`}

    ${pop?.tipo === 'pesar' && (pop.g.length > 1
      ? html`<${ModalBaixaGrupo} linhas=${pop.g} feito=${pesado} operador=${pop.op} aoFechar=${() => setPop(null)}
          aoTrocar=${() => setPop({ ...pop, g: [pop.g[0]] })} />`
      : html`<${ModalBaixa} pg=${pop.g[0]} feito=${pesado(pop.g[0])} operador=${pop.op} aoFechar=${() => setPop(null)} />`)}
    ${pop?.tipo === 'avulsa' && html`<${BaseAvulsa} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'usar' && html`<${ModalUsar} pg=${pop.pg} nome=${nomeBase(pop.pg.ficha_id)} lotesSem=${pop.lotesSem} info=${pop.info} operador=${pop.op}
      aoFechar=${() => setPop(null)} aoDescartar=${(q) => setTimeout(() => setPop({ tipo: 'descartar', lotes: semProgBons(pop.pg.ficha_id), nome: nomeBase(pop.pg.ficha_id), padrao: q, op: pop.op }), 0)} />`}
    ${pop?.tipo === 'enviar' && html`<${ModalEnviar} lotes=${pop.lotes} nome=${pop.nome} data=${pop.data} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'remarcar' && html`<${ModalRemarcar} lotes=${pop.lotes} nome=${pop.nome} dataAtual=${pop.dataAtual} destinos=${pop.destinos} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'cancelarEnvio' && html`<${ModalCancelarEnvio} ...${pop} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'receber' && html`<${ModalReceberDevolucao} t=${pop.t} itens=${pop.itens} nome=${pop.nome} motivo=${pop.motivo} problema=${pop.problema} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
    ${pop?.tipo === 'descartar' && html`<${ModalDescartar} lotes=${pop.lotes} nome=${pop.nome} padrao=${pop.padrao} operador=${pop.op} aoFechar=${() => setPop(null)} />`}
  </div>`;
}

// FEITO HOJE: cada pesagem do dia (da programação e avulsas) e onde os baldes estão agora
const SITUACAO = { pesagem: 'Na pesagem', agendado: 'Agendado', enviado: 'Enviado', recebido: 'Recebido', devolvendo: 'Devolvido', divergencia: 'Diferença', descartado: 'Descartado' };
const COR_SIT = { pesagem: 'azul', agendado: 'amarelo', enviado: 'verde', recebido: 'verde', devolvendo: 'amarelo', divergencia: 'vermelho', descartado: 'vermelho' };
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
        if (k === 'agendado') { const d = ls.find((l) => l.situacao === 'agendado')?.data_producao; return `Agendado p/ ${ddmm(d)}`; }
        if (k === 'enviado') { const t = transf(ls.find((l) => l.situacao === 'enviado')?.transferencia_id); return t?.enviado_em ? `Enviado ${hora(t.enviado_em)}` : 'Enviado'; }
        return SITUACAO[k] || k;
      };
      const pg = dados.programacoes.find((x) => x.id === p.programacao_id);
      return html`<${CardMistura} key=${p.id} cor="cinza" titulo=${html`<span class="cm-hora">${hora(p.data_hora)}</span>${nomeBase(p.ficha_id)}`}
        etiquetas=${html`${!p.programacao_id ? html`<${Marca} cor="cinza">avulsa</${Marca}>` : ''}${p.alterada ? html`<${Marca} cor="amarelo" icone="trocar">troca de ingrediente</${Marca}>` : ''}`}>
        <${Numeros} itens=${[['Pesado', baldes(Number(p.multiplicador)), true], ['Quem pesou', quem(p) || '–'], pg && ['Produção de', diaTexto(pg.data)]]} />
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
