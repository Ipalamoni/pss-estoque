// =====================================================================
// QUADRO DAS MASSEIRAS (PCP) · v2.45 (decisão 005): cada coluna é uma LINHA (com as masseiras dela no
// cabeçalho); arraste os cartões para mudar de linha ou de ordem. Setas para quem usa o dedo. "Dividir" saiu.
// =====================================================================
import { html, useState, useApp, Modal, Campo, Etiqueta, Carregando, useAcao, avisar } from '../ui.js';
import { hora } from '../producao-util.js';
import { num } from '../util.js';
import { Icone } from '../icones.js';
import { avisosPendentes, avisosGuardados, linhaDoAviso } from '../aviso-producao.js';
import { useFluxo, ETAPAS, useEventos, LinhaTempo } from '../producao-util.js';

export function QuadroMaceiras({ dia, setDia, SeletorDia }) {
  const { dados, api, recarregar } = useApp();
  const fluxo = useFluxo(dia);
  const [arrastando, setArrastando] = useState(null);
  const [sobre, setSobre] = useState(null);
  const [recado, setRecado] = useState(null);   // linha que vai receber o recado
  const [ocupado, executar] = useAcao();
  const fx = new Map((fluxo?.fluxo || []).map((x) => [x.programacao_id, x]));
  const progs = dados.programacoes.filter((p) => p.data === dia && p.situacao === 'ativa' && !p.finalizada_em);
  // v2.45 (decisão 005): uma coluna por LINHA (as masseiras da linha puxam a mesma fila); "Sem linha" no fim
  const macsDa = (lid) => dados.maceiras.filter((m) => m.ativa && (m.linhas || [])[0] === lid);
  const linhasAtivas = (dados.linhas || []).filter((l) => l.ativo !== false && (macsDa(l.id).length || progs.some((p) => p.linha_id === l.id)));
  const daCol = (id) => progs.filter((p) => (p.linha_id || null) === id).sort((a, b) => (a.prioridade ?? 999) - (b.prioridade ?? 999) || a.id - b.id);
  const eventos = useEventos(progs.map((p) => p.id));
  const travada = (p) => { const f = fx.get(p.id); return f && f.iniciado > 0 && f.iniciado >= Number(p.quantidade) - 0.0001; };
  const semLinha = daCol(null);
  const cols = [...linhasAtivas, ...(semLinha.length ? [{ id: null, nome: 'Sem linha' }] : [])];   // "Sem linha" só aparece quando tem produção nela
  const fichasSemLinha = dados.fichas.filter((f) => f.ativo && !f.linha_id && dados.programacoes.some((p) => p.ficha_id === f.id && p.situacao === 'ativa' && !p.finalizada_em));

  async function mover(pid, linId, pos) {
    const p = progs.find((x) => x.id === pid); if (!p) return;
    const destino = daCol(linId).filter((x) => x.id !== pid);
    destino.splice(Math.max(0, Math.min(pos, destino.length)), 0, p);
    const lista = destino.map((x, i) => ({ id: x.id, linha_id: linId, prioridade: i + 1 }));
    if ((p.linha_id || null) !== linId) daCol(p.linha_id || null).filter((x) => x.id !== pid).forEach((x, i) => lista.push({ id: x.id, prioridade: i + 1 }));
    if (await executar(() => api.rpc('reordenar_programacao', { p: lista }))) await recarregar(true);
  }
  function soltar(e, linId, pos) {
    e.preventDefault(); setSobre(null);
    const id = Number(e.dataTransfer.getData('text/plain') || arrastando);
    setArrastando(null);
    if (id) mover(id, linId, pos);
  }
  const alvo = (linId, pos) => ({
    onDragOver: (e) => { e.preventDefault(); setSobre(`${linId}-${pos}`); },
    onDragLeave: () => setSobre(null),
    onDrop: (e) => soltar(e, linId, pos),
  });
  const avisosDa = (lid, lista) => lista.filter((a) => linhaDoAviso(dados, a) === lid);

  return html`
    <${SeletorDia} dia=${dia} setDia=${setDia} />
    ${(semLinha.length > 0 || fichasSemLinha.length > 0) && html`<div class="avisos-linha" role="status">
      ${semLinha.length > 0 && html`<div class="aviso-chip aviso-chip-vermelho"><${Icone} nome="aviso" tam=${18} />
        <span>${semLinha.length === 1 ? '1 produção sem linha' : `${semLinha.length} produções sem linha`}: nenhuma masseira vai fazer</span>
        <a class="btn btn-sec btn-peq" href="#programacao" onClick=${(e) => { e.preventDefault(); document.querySelector('.quadro-col.sem')?.scrollIntoView({ behavior: 'smooth', inline: 'center', block: 'nearest' }); }}>Ver</a></div>`}
      ${fichasSemLinha.length > 0 && html`<div class="aviso-chip aviso-chip-amarelo"><${Icone} nome="fichas" tam=${18} />
        <span>${fichasSemLinha.length === 1 ? '1 receita sem linha' : `${fichasSemLinha.length} receitas sem linha`} no cadastro</span>
        <a class="btn btn-sec btn-peq" href="#fichas">Corrigir</a></div>`}
    </div>`}
    <p class="nota">Cada coluna é uma LINHA: as masseiras dela puxam a mesma fila (o de cima é o próximo). Arraste para mudar de linha ou de ordem; no tablet/celular use as setas.</p>
    ${!fluxo ? html`<${Carregando} />` : html`
    <div class="quadro">${cols.map((l) => { const itens = daCol(l.id); const tot = itens.reduce((s, p) => s + Number(p.quantidade), 0); const macs = l.id ? macsDa(l.id) : [];
      return html`<section class=${'quadro-col' + (l.id ? '' : ' sem')} key=${l.id ?? 'sem'} ...${alvo(l.id, itens.length)}>
        <header><b class="qc-nome">${l.id ? html`<${Icone} nome="linhas" tam=${20} /> ` : html`<${Icone} nome="aviso" tam=${20} /> `}${l.id ? `Linha ${l.nome}` : l.nome}</b>
          <small>${num(tot, 1)} ${Number(tot) === 1 ? 'receita' : 'receitas'}</small>
          ${l.id ? html`<span class="qc-masseiras">${macs.length ? macs.map((m) => html`<span key=${m.id} class="qc-mac"><${Icone} nome="masseira" tam=${16} />${m.nome}</span>`)
            : html`<span class="qc-mac qc-mac-sem">Nenhuma masseira nesta linha</span>`}</span>` : html`<small class="qc-sem-txt">Arraste para uma linha: sem linha, ninguém faz.</small>`}
          ${l.id && (() => { const pend = avisosDa(l.id, avisosPendentes(dados, 'masseira'));
            const guard = avisosDa(l.id, avisosGuardados(dados));
            return html`${pend.length > 0 && html`<span class="qc-aviso" title="O tablet ainda não confirmou que viu"><${Icone} nome="aviso" tam=${14} /> ${pend.length} ${pend.length === 1 ? 'aviso não visto' : 'avisos não vistos'} desde ${hora(pend[0].criado_em)}</span>`}
              ${guard.length > 0 && html`<span class="qc-guardado" title="A masseira recebe o aviso quando a pesagem enviar a base desta produção"><${Icone} nome="relogio" tam=${14} /> ${guard.length} ${guard.length === 1 ? 'aviso esperando' : 'avisos esperando'} a base sair da pesagem</span>`}
              <button type="button" class="btn btn-discreto qc-recado" onClick=${() => setRecado(l)}><${Icone} nome="aviso" tam=${16} /> Recado para a linha</button>`; })()}
        </header>
        ${itens.map((p, i) => { const f = dados.mapa.ficha.get(p.ficha_id); const fl = fx.get(p.id); const trav = travada(p);
          return html`<div class=${'quadro-cartao' + (sobre === `${l.id}-${i}` ? ' alvo' : '') + (arrastando === p.id ? ' arrastando' : '') + (trav ? ' travado' : '')} key=${p.id}
            draggable=${!trav} onDragStart=${(e) => { e.dataTransfer.setData('text/plain', String(p.id)); setArrastando(p.id); }} onDragEnd=${() => { setArrastando(null); setSobre(null); }}
            ...${alvo(l.id, i)}>
            <div class="qc-topo"><span class="qc-ordem">${i + 1}º</span><b>${f?.codigo}</b><span class="qc-nome">${f?.nome}</span></div>
            <div class="qc-qtd"><b>${num(p.quantidade, 1)}</b> ${Number(p.quantidade) === 1 ? 'receita' : 'receitas'}${p.operador_id ? html` · <small>${dados.mapa.operador.get(p.operador_id)?.nome}</small>` : ''}</div>
            ${fl && html`<div class="qc-barra">${ETAPAS.map((e) => fl[e.id] > 0.0001 && html`<i style=${`flex:${fl[e.id]};background:${e.cor}`} title=${`${e.titulo}: ${num(fl[e.id], 1)}`}></i>`)}</div>`}
            <div class="qc-horas"><${LinhaTempo} p=${p} ev=${eventos.get(p.id)} bateladas=${fluxo?.bateladas || []} curta /></div>
            ${p.itens_alterados && html`<${Etiqueta} cor="laranja">receita alterada</${Etiqueta}>`}
            <div class="qc-acoes">
              <button class="btn-icone" title="Subir" aria-label="Subir na fila" disabled=${ocupado || i === 0} onClick=${() => mover(p.id, l.id, i - 1)}>▲</button>
              <button class="btn-icone" title="Descer" aria-label="Descer na fila" disabled=${ocupado || i === itens.length - 1} onClick=${() => mover(p.id, l.id, i + 1)}>▼</button>
              <select class="entrada qc-mover" value=${l.id ?? ''} disabled=${ocupado || trav} title="Mudar de linha" aria-label="Mudar de linha" onChange=${(e) => mover(p.id, e.target.value ? Number(e.target.value) : null, 999)}>
                ${cols.map((c) => html`<option value=${c.id ?? ''}>${c.nome}</option>`)}</select>
            </div>
          </div>`; })}
        ${!itens.length && html`<div class="quadro-vazio">${l.id ? 'Solte aqui' : 'Nenhuma produção sem linha'}</div>`}
      </section>`; })}</div>
    <div class="legenda">${ETAPAS.map((e) => html`<span><i style=${`background:${e.cor}`}></i>${e.titulo}</span>`)}</div>`}
    ${recado && html`<${EnviarRecado} l=${recado} aoFechar=${() => setRecado(null)} />`}`;
}

// recado do engenheiro/gestor para a LINHA: aparece no tablet como aviso (o padeiro confirma com nome + senha)
function EnviarRecado({ l, aoFechar }) {
  const { api, recarregar } = useApp();
  const [txt, setTxt] = useState('');
  const [ocupado, executar] = useAcao();
  async function enviar() {
    if (!txt.trim()) return avisar('Escreva o recado.', 'erro');
    const r = await executar(() => api.rpc('enviar_recado_producao', { p_linha: l.id, p_texto: txt.trim() }), 'Recado enviado para o tablet.');
    if (r !== null) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo=${`Recado para a linha ${l.nome}`} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Cancelar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${enviar}>Enviar recado</button>`}>
    <${Campo} rotulo="Recado" ajuda="Aparece em destaque no tablet, para todas as masseiras da linha. Escreva curto e direto (máx. 300 letras).">
      <textarea class="entrada" rows="3" maxlength="300" value=${txt} onInput=${(e) => setTxt(e.target.value)} placeholder="Ex.: Limpar a masseira antes do hot dog."></textarea></${Campo}>
  </${Modal}>`;
}
