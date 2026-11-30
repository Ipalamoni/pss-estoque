// =====================================================================
// PESAGEM (tablet da balança) · v2.27.1
// O tablet fica com um usuário só (papel "pesagem") e mostra SÓ esta tela, sem menu.
// Olhar é livre. Cada AÇÃO (pesar, enviar as bases, base fora da programação, confirmar aviso) pede o nome e a
// senha de 6 números da operadora; depois da ação ela sai sozinha. Fica registrado quem pesou.
// =====================================================================
import { html, useState, useApp, Cabecalho, Modal, Campo, Numero, Escolher, Carregando, useAcao, avisar, n } from '../ui.js';
import { num, qu, hojeISO, somarDias } from '../util.js';
import { Icone } from '../icones.js';
import { EntrarOperador } from '../entrar-operador.js';
import { useFluxo } from '../producao-util.js';
import { OrdemPesagem, AvisoPesagem } from './ordem-pesagem.js';
import { ModalBaixa, ModalBaixaGrupo, EnviarMisturas, useProducoes, somaFeito } from './producao.js';

export function TelaPesagemTablet() {
  const { dados } = useApp();
  const h = hojeISO();
  const [dia, setDia] = useState(h);
  // a operadora vale só para a ação que ela abriu: fica junto da ação e some quando a janela fecha
  const [pedindo, setPedindo] = useState(null);     // função que roda depois do nome + senha
  const [baixa, setBaixa] = useState(null);         // { pg, op }
  const [grupo, setGrupo] = useState(null);         // { linhas, op }: vários lançamentos da mesma massa (balança somada)
  const [avulsa, setAvulsa] = useState(null);       // op
  const progs = dados.programacoes.filter((p) => p.data === dia);
  const prods = useProducoes(dia, dia, progs.map((p) => p.id));
  const fluxo = useFluxo(dia);
  const pedir = (f) => setPedindo(() => f);
  if (!prods) return html`<${Cabecalho} titulo="Pesagem" semVoltar semTrilha /><${Carregando} />`;
  const feitoMap = somaFeito(prods);
  const feito = (pg) => feitoMap.get(pg.id) || 0;
  // v2.38: dia que passou, passou: a pesagem trabalha sempre de hoje em diante (o banco também recusa)
  const dias = [[h, 'Hoje'], [somarDias(h, 1), 'Amanhã']];

  return html`<${Cabecalho} titulo="Pesagem" semVoltar semTrilha />
  <div class="pesagem-tablet">
    <${AvisoPesagem} comOperador=${(f) => pedir((op) => f(op))} />
    <div class="mac-topo">
      <div class="mac-quem"><div class="mac-operador vazio mac-info" role="note">
        <span class="mac-avatar"><${Icone} nome="chave" tam=${22} /></span>
        <span><small>Como usar</small><b>Toque no que vai fazer</b><small>Cada ação pede o seu nome e a sua senha. Depois a tela fica livre de novo.</small></span></div></div>
      <div class="mac-contadores">
        <button class="mac-cont botao" onClick=${() => pedir((op) => setAvulsa(op))}><small>Pedido fora da programação</small><b class="mac-txt">Base avulsa</b></button>
      </div>
    </div>
    <div class="chips grandes pes-dias" role="group" aria-label="Dia da programação">${dias.map(([d, t]) => html`<button type="button" class=${'chip' + (dia === d ? ' ativo' : '')} aria-pressed=${dia === d} onClick=${() => setDia(d)}>${t}</button>`)}</div>
    <${EnviarMisturas} fluxo=${fluxo?.fluxo || []} comOperador=${(f) => pedir((op) => f(op))} />
    <${OrdemPesagem} dia=${dia} feito=${feito} engenharia=${false} pesagem=${true} somar aoPesar=${(g) => pedir((op) => (g.length > 1 ? setGrupo({ linhas: g, op }) : setBaixa({ pg: g[0], op })))} />
    ${!progs.some((p) => p.situacao === 'ativa') && html`<p class="nota">Nada programado para ${dias.find(([d]) => d === dia)?.[1].toLowerCase() || 'este dia'}.</p>`}
    ${baixa && html`<${ModalBaixa} pg=${baixa.pg} feito=${feito(baixa.pg)} operador=${baixa.op} aoFechar=${() => setBaixa(null)} />`}
    ${grupo && html`<${ModalBaixaGrupo} linhas=${grupo.linhas} feito=${feito} operador=${grupo.op} aoFechar=${() => setGrupo(null)}
      aoTrocar=${() => { const g = grupo; setGrupo(null); setBaixa({ pg: g.linhas[0], op: g.op }); }} />`}
    ${avulsa && html`<${BaseAvulsa} operador=${avulsa} aoFechar=${() => setAvulsa(null)} />`}
    ${pedindo && html`<${EntrarOperador} area="pesagem" titulo="Quem vai pesar?" aoFechar=${() => setPedindo(null)}
      aoEntrar=${(o) => { const f = pedindo; setPedindo(null); setTimeout(() => f(o), 0); }} />`}
  </div>`;
}

// BASE FORA DA PROGRAMAÇÃO: não é o normal; o motivo é obrigatório (quem pediu e por quê)
function BaseAvulsa({ operador, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [ficha, setFicha] = useState(null);
  const [q, setQ] = useState('1');
  const [motivo, setMotivo] = useState('');
  const [enviar, setEnviar] = useState(true);
  const [ocupado, executar] = useAcao();
  // as BASES (e receitas do modelo antigo): o que a balança faz. As massas em cascata ficam de fora (são da masseira).
  const fichas = dados.fichas.filter((f) => f.ativo && dados.mapa.celula?.get(f.celula_id)?.area !== 'masseira');
  const f = dados.mapa.ficha.get(ficha);
  async function ok() {
    if (!ficha) return avisar('Escolha a base.', 'erro');
    if (!(n(q) > 0)) return avisar('Informe quantas bases.', 'erro');
    if (motivo.trim().length < 5) return avisar('Escreva o motivo: quem pediu e por quê.', 'erro');
    const r = await executar(() => api.rpc('registrar_producao', { p: { ficha_id: ficha, multiplicador: n(q), enviar,
      observacao: `Base fora da programação: ${motivo.trim()}`, operador_id: operador.id, pin: operador.pin } }),
      `Pesado: ${qu(n(q), 'receita')} de ${f?.nome} (fora da programação).`);
    if (r) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo=${`Base fora da programação · ${operador.nome}`} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec btn-grande" onClick=${aoFechar}>Voltar</button>
      <button class="btn btn-pri btn-grande" disabled=${ocupado} onClick=${ok}>${ocupado ? 'Registrando…' : 'Pesar base avulsa'}</button>`}>
    <p class="nota">Use só quando alguém pedir uma base que não está na programação. Fica registrado quem pesou e o motivo.</p>
    <${Campo} rotulo="Qual base" obrigatorio><${Escolher} itens=${fichas} valor=${ficha} aoMudar=${setFicha} rotuloDe=${(x) => `${x.codigo} · ${x.nome}`} /></${Campo}>
    <${Campo} rotulo="Quantas bases" obrigatorio><${Numero} valor=${q} aoMudar=${setQ} /></${Campo}>
    <${Campo} rotulo="Motivo (quem pediu e por quê)" obrigatorio><textarea class="entrada" rows="3" maxlength="500" value=${motivo} onInput=${(e) => setMotivo(e.target.value)}
      placeholder="Ex.: o gestor pediu 2 bases a mais para adiantar amanhã cedo" /></${Campo}>
    <label class="check destaque"><input type="checkbox" checked=${enviar} onChange=${(e) => setEnviar(e.target.checked)} />
      Enviar já a base para a <b>Produção Masseiras</b>.</label>
    ${f && html`<p class="nota">${num(n(q) || 0, 3)} × ${f.nome}</p>`}
  </${Modal}>`;
}
