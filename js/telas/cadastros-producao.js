// =====================================================================
// CADASTROS DA PRODUÇÃO: maceiras, linhas, operadores (masseira e balança, senha de 6 números) e tempos do semáforo
// =====================================================================
import { html, useState, useApp, Cabecalho, Abas, Tabela, Etiqueta, Modal, Campo, Numero, Vazio, useAcao, avisar, n } from '../ui.js';
import { num, pode } from '../util.js';
import { Icone } from '../icones.js';
import { prazoBatelada, tempoMedio, inatividadeMax } from '../producao-util.js';

export function TelaCadastrosProducao() {
  const { papeis } = useApp();
  const [aba, setAba] = useState('maceiras');
  const edita = pode(papeis, 'producao_config');
  return html`
    <${Cabecalho} titulo="Cadastros da produção"  ajuda="Masseiras, linhas, operadores (padeiros e balança) e os tempos que acendem o semáforo." />
    <${Abas} abas=${[{ id: 'maceiras', icone: 'masseira', titulo: 'Masseiras' }, { id: 'padeiros', icone: 'usuarios', titulo: 'Operadores' }, { id: 'celulas', icone: 'grade', titulo: 'Células produtivas' }, { id: 'linhas', icone: 'linhas', titulo: 'Linhas' }, { id: 'tempos', icone: 'relogio', titulo: 'Tempos e semáforo' }]} ativa=${aba} aoMudar=${setAba} />
    ${aba === 'maceiras' && html`<${Maceiras} edita=${edita} />`}
    ${aba === 'padeiros' && html`<${Padeiros} edita=${edita} />`}
    ${aba === 'celulas' && html`<${Celulas} edita=${edita} />`}
    ${aba === 'linhas' && html`<${Linhas} edita=${edita} />`}
    ${aba === 'tempos' && html`<${Tempos} edita=${edita} />`}`;
}

function Chips({ itens, sel, aoMudar, rotulo = (x) => x.nome }) {
  return html`<div class="chips">${itens.map((x) => html`<button type="button" class=${'chip' + (sel.includes(x.id) ? ' ativo' : '')} aria-pressed=${!!(sel.includes(x.id))}
    onClick=${() => aoMudar(sel.includes(x.id) ? sel.filter((y) => y !== x.id) : [...sel, x.id])}>${rotulo(x)}</button>`)}</div>`;
}

function Maceiras({ edita }) {
  const { dados } = useApp();
  const [ed, setEd] = useState(null);
  const nomes = (ids, mapa) => (ids || []).map((id) => mapa.get(id)?.nome).filter(Boolean).join(', ');
  return html`
    ${edita && html`<div class="titulo-com-acao"><span></span><button class="btn btn-pri" onClick=${() => setEd({})}><${Icone} nome="mais" tam=${16} /> Nova masseira</button></div>`}
    ${!dados.maceiras.length ? html`<${Vazio} texto="Nenhuma masseira cadastrada." />` : html`<div class="grade-cartoes-mac">${dados.maceiras.map((m) => html`
      <button class=${'mac-cad' + (m.ativa ? '' : ' inativa')} key=${m.id} onClick=${() => edita && setEd(m)} disabled=${!edita}>
        <span class="mac-ico" aria-hidden="true"><${Icone} nome="masseira" tam=${36} /></span>
        <div class="mac-cad-topo"><b>${m.nome}</b>${!m.ativa && html`<${Etiqueta} cor="cinza">inativa</${Etiqueta}>`}</div>
        <div class="mac-cad-info"><span><small>Capacidade</small>${m.capacidade_kg ? `${num(m.capacidade_kg, 0)} kg` : '–'}</span>
          <span><small>Tempo próprio</small>${m.tempo_min ? `${m.tempo_min} min` : 'o da receita'}</span>
          <span><small>Inatividade máx.</small>${inatividadeMax(m)} min</span></div>
        <div class="mac-cad-linha"><small>Linha</small>${nomes(m.linhas, dados.mapa.linha) || '–'}</div>
        <div class="mac-cad-linha"><small>Padeiros habituais</small>${nomes(m.operadores, dados.mapa.operador) || '–'}</div>
      </button>`)}</div>`}
    <p class="nota">Os padeiros habituais servem só de orientação: qualquer padeiro pode trabalhar em qualquer masseira.</p>
    ${ed && html`<${EditarMaceira} m=${ed} aoFechar=${() => setEd(null)} />`}`;
}

function EditarMaceira({ m, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [v, setV] = useState({ nome: m.nome || '', capacidade_kg: m.capacidade_kg != null ? String(Number(m.capacidade_kg)) : '', tempo_min: m.tempo_min ? String(m.tempo_min) : '',
    inatividade_max_min: String(inatividadeMax(m)),
    ordem: m.ordem != null ? String(m.ordem) : '', linhas: (m.linhas || []).slice(0, 1), operadores: m.operadores || [], ativa: m.ativa !== false });
  const [ocupado, executar] = useAcao();
  async function salvar() {
    const ina = Math.round(n(v.inatividade_max_min));
    if (!(ina >= 1 && ina <= 240)) return avisar('Tempo máximo de inatividade: de 1 a 240 minutos.', 'erro');
    const p = { id: m.id || null, nome: v.nome, capacidade_kg: n(v.capacidade_kg), tempo_min: v.tempo_min ? Math.round(n(v.tempo_min)) : null, inatividade_max_min: ina,
      ordem: v.ordem === '' ? null : Math.round(n(v.ordem)), linhas: v.linhas, operadores: v.operadores, ativa: v.ativa };
    if (await executar(() => api.rpc('salvar_maceira', { p }), 'Masseira salva.')) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo=${m.id ? `Masseira ${m.nome}` : 'Nova masseira'} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>Salvar</button>`}>
    <div class="grade">
      <${Campo} rotulo="Nome" obrigatorio><input class="entrada" value=${v.nome} onInput=${(e) => setV({ ...v, nome: e.target.value })} placeholder="ex.: Masseira 1" /></${Campo}>
      <${Campo} rotulo="Capacidade (kg de farinha por batelada)"><${Numero} valor=${v.capacidade_kg} aoMudar=${(x) => setV({ ...v, capacidade_kg: x })} /></${Campo}>
      <${Campo} rotulo="Tempo próprio (min)" ajuda="Deixe vazio para usar o tempo de cada receita."><${Numero} valor=${v.tempo_min} aoMudar=${(x) => setV({ ...v, tempo_min: x })} /></${Campo}>
      <${Campo} rotulo="Tempo máximo de inatividade (min)" ajuda="Livre com base na fila por mais tempo que isso: a masseira fica VERMELHA, “Inativa há muito tempo · Inicie”. Padrão 10.">
        <${Numero} valor=${v.inatividade_max_min} aoMudar=${(x) => setV({ ...v, inatividade_max_min: x })} /></${Campo}>
      <${Campo} rotulo="Ordem na tela"><${Numero} valor=${v.ordem} aoMudar=${(x) => setV({ ...v, ordem: x })} /></${Campo}>
    </div>
    <${Campo} rotulo="Linha desta masseira" ajuda="Cada masseira atende UMA linha: as masseiras da mesma linha puxam a mesma fila.">${dados.linhas.length
      ? html`<select class="entrada" value=${v.linhas[0] ?? ''} onChange=${(e) => setV({ ...v, linhas: e.target.value ? [Number(e.target.value)] : [] })}>
          <option value="">Sem linha</option>${dados.linhas.filter((l) => l.ativo || v.linhas.includes(l.id)).map((l) => html`<option value=${l.id}>${l.nome}</option>`)}</select>`
      : html`<small>Cadastre as linhas na aba “Linhas”.</small>`}</${Campo}>
    <${Campo} rotulo="Padeiros habituais (orientação)">${dados.operadores.length ? html`<${Chips} itens=${dados.operadores.filter((o) => o.ativo && (o.areas || ['masseira']).includes('masseira'))} sel=${v.operadores} aoMudar=${(x) => setV({ ...v, operadores: x })} />` : html`<small>Cadastre os padeiros na aba “Operadores”.</small>`}</${Campo}>
    <label class="check"><input type="checkbox" checked=${v.ativa} onChange=${(e) => setV({ ...v, ativa: e.target.checked })} /> Ativa</label>
  </${Modal}>`;
}

const AREAS = [{ id: 'masseira', t: 'Masseira' }, { id: 'pesagem', t: 'Balança (pesagem)' }];
const textoAreas = (o) => (o.areas || ['masseira']).map((a) => AREAS.find((x) => x.id === a)?.t || a).join(' + ');

// OPERADORES DA PRODUÇÃO (v2.28): cada pessoa da masseira e da balança, com a sua senha de 6 números.
// No tablet, cada AÇÃO pede a senha de quem fez (fica registrado quem pesou, quem recebeu, quem bateu).
function Padeiros({ edita }) {
  const { dados } = useApp();
  const [ed, setEd] = useState(null);
  const macs = (id) => dados.maceiras.filter((m) => (m.operadores || []).includes(id)).map((m) => m.nome).join(', ');
  return html`
    ${edita && html`<div class="titulo-com-acao"><span></span><button class="btn btn-pri" onClick=${() => setEd({})}><${Icone} nome="mais" tam=${16} /> Novo operador</button></div>`}
    <${Tabela} linhas=${dados.operadores} aoClicar=${edita ? setEd : null} vazio="Nenhum operador cadastrado." colunas=${[
      { chave: 'nome', titulo: 'Nome' },
      { chave: 'areas', titulo: 'Onde trabalha', valor: (o) => textoAreas(o), render: (o) => textoAreas(o) },
      { chave: 'mac', titulo: 'Masseiras habituais', render: (o) => macs(o.id) || '–' },
      { chave: 'ativo', titulo: 'Situação', render: (o) => (o.ativo ? html`<${Etiqueta} cor="verde">ativo</${Etiqueta}>` : html`<${Etiqueta} cor="cinza">inativo</${Etiqueta}>`) },
    ]} />
    <p class="nota">No tablet da produção fica um usuário só. A cada ação (pesar, receber, iniciar, finalizar, saída avulsa) a pessoa toca no nome e digita a senha de 6 números; depois da ação ela sai sozinha. A senha ninguém vê, nem o administrador: se alguém esquecer, toque no nome dele aqui e use <b>Redefinir senha</b>, entregando o aparelho para a pessoa digitar a nova.</p>
    ${ed && html`<${EditarPadeiro} o=${ed} aoFechar=${() => setEd(null)} />`}`;
}

function EditarPadeiro({ o, aoFechar }) {
  const { api, recarregar } = useApp();
  const [nome, setNome] = useState(o.nome || '');
  const [areas, setAreas] = useState(o.areas || ['masseira']);
  const [trocarPin, setTrocarPin] = useState(!o.id);
  const [pin, setPin] = useState('');
  const [pin2, setPin2] = useState('');
  const [ativo, setAtivo] = useState(o.ativo !== false);
  const [ocupado, executar] = useAcao();
  const so6 = (v) => v.replace(/\D/g, '').slice(0, 6);
  const alternar = (a) => setAreas((l) => (l.includes(a) ? l.filter((x) => x !== a) : [...l, a]));
  async function salvar() {
    if (!nome.trim()) return avisar('Informe o nome.', 'erro');
    if (!areas.length) return avisar('Marque onde a pessoa trabalha: masseira e/ou balança.', 'erro');
    if (trocarPin) {
      if (!/^\d{6}$/.test(pin)) return avisar('A senha precisa ter exatamente 6 números.', 'erro');
      if (pin !== pin2) return avisar('As duas senhas não são iguais. Digite de novo.', 'erro');
    }
    if (await executar(() => api.rpc('salvar_operador', { p: { id: o.id || null, nome, areas, pin: trocarPin ? pin : null, ativo } }), trocarPin && o.id ? 'Senha redefinida.' : 'Operador salvo.')) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo=${o.id ? o.nome : 'Novo operador'} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>${trocarPin && o.id ? 'Salvar nova senha' : 'Salvar operador'}</button>`}>
    <${Campo} rotulo="Nome" obrigatorio><input class="entrada" maxlength="80" value=${nome} onInput=${(e) => setNome(e.target.value)} /></${Campo}>
    <fieldset class="campo"><legend class="campo-rotulo">Onde trabalha <b class="obrig"> *</b></legend>
      <div class="chips grandes">${AREAS.map((a) => html`<button type="button" class=${'chip' + (areas.includes(a.id) ? ' ativo' : '')} aria-pressed=${areas.includes(a.id)} onClick=${() => alternar(a.id)}>${a.t}</button>`)}</div>
    </fieldset>
    ${o.id && !trocarPin && html`<button class="btn btn-sec" onClick=${() => setTrocarPin(true)}><${Icone} nome="chave" tam=${16} /> Redefinir senha</button>`}
    ${trocarPin && html`<div class="alerta">${o.id ? 'Entregue o aparelho para a pessoa digitar a nova senha.' : 'Peça para a pessoa digitar a senha dela.'} A senha não aparece depois de salva, para ninguém.</div>
      <div class="grade">
        <${Campo} rotulo="Senha (6 números)"><input class="entrada entrada-pin" type="password" inputmode="numeric" maxlength="6" autocomplete="new-password" value=${pin} onInput=${(e) => setPin(so6(e.target.value))} placeholder="••••••" /></${Campo}>
        <${Campo} rotulo="Digite de novo"><input class="entrada entrada-pin" type="password" inputmode="numeric" maxlength="6" autocomplete="new-password" value=${pin2} onInput=${(e) => setPin2(so6(e.target.value))} placeholder="••••••" /></${Campo}>
      </div>`}
    <label class="check"><input type="checkbox" checked=${ativo} onChange=${(e) => setAtivo(e.target.checked)} /> Ativo</label>
  </${Modal}>`;
}

// CÉLULAS PRODUTIVAS (v2.30): setores que fazem os PIs (Pesagem faz a base, Prod_Massas faz a massa, Prod_Pão de Alho…).
// Cada PI (ficha técnica) diz em que célula é feito; a sequência sai da estrutura do produto.
function Celulas({ edita }) {
  const { dados } = useApp();
  const [ed, setEd] = useState(null);
  const pis = (id) => dados.fichas.filter((f) => f.ativo && f.celula_id === id).length;
  return html`
    ${edita && html`<div class="titulo-com-acao"><span></span><button class="btn btn-pri" onClick=${() => setEd({})}><${Icone} nome="mais" tam=${16} /> Nova célula</button></div>`}
    <${Tabela} linhas=${dados.celulas || []} aoClicar=${edita ? setEd : null} vazio="Nenhuma célula cadastrada." colunas=${[
      { chave: 'nome', titulo: 'Célula', render: (c) => html`<b>${c.nome}</b>${c.descricao ? html`<br /><small>${c.descricao}</small>` : ''}` },
      { chave: 'local', titulo: 'Local de estoque', render: (c) => dados.mapa.local.get(c.local_id)?.nome || '–' },
      { chave: 'pis', titulo: 'PIs feitos aqui', num: true, valor: (c) => pis(c.id), render: (c) => pis(c.id) },
      { chave: 'tela', titulo: 'Tela no tablet', render: (c) => (c.area === 'pesagem' ? 'Pesagem' : c.area === 'masseira' ? 'Produção Masseiras' : html`<small class="texto-cinza">entra depois</small>`) },
      { chave: 'ativa', titulo: 'Situação', render: (c) => (c.ativa ? html`<${Etiqueta} cor="verde">ativa</${Etiqueta}>` : html`<${Etiqueta} cor="cinza">inativa</${Etiqueta}>`) },
    ]} />
    <p class="nota">Em cada ficha técnica (PI) você escolhe a célula que faz. Ex.: a base é feita na Pesagem e vai para quem faz a massa (Prod_Massas).</p>
    ${ed && html`<${EditarCelula} c=${ed} aoFechar=${() => setEd(null)} />`}`;
}
function EditarCelula({ c, aoFechar }) {
  const { dados, api, recarregar } = useApp();
  const [v, setV] = useState({ nome: c.nome || '', descricao: c.descricao || '', local_id: c.local_id || '', ativa: c.ativa !== false });
  const [ocupado, executar] = useAcao();
  async function salvar() {
    if (await executar(() => api.rpc('salvar_celula', { p: { id: c.id || null, ...v, local_id: v.local_id || null } }), 'Célula salva.')) { await recarregar(true); aoFechar(); }
  }
  return html`<${Modal} titulo=${c.id ? c.nome : 'Nova célula produtiva'} aoFechar=${aoFechar}
    rodape=${html`<button class="btn btn-sec" onClick=${aoFechar}>Voltar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>Salvar célula</button>`}>
    <${Campo} rotulo="Nome" obrigatorio><input class="entrada" maxlength="60" value=${v.nome} onInput=${(e) => setV({ ...v, nome: e.target.value })} placeholder="Ex.: Prod_Pão de Alho" /></${Campo}>
    <${Campo} rotulo="O que faz"><input class="entrada" maxlength="300" value=${v.descricao} onInput=${(e) => setV({ ...v, descricao: e.target.value })} /></${Campo}>
    <${Campo} rotulo="Local de estoque (onde fica o que ela produz)"><select class="entrada" value=${v.local_id} onChange=${(e) => setV({ ...v, local_id: e.target.value ? Number(e.target.value) : '' })}>
      <option value="">–</option>${dados.locais.filter((l) => l.ativo || l.id === v.local_id).map((l) => html`<option value=${l.id}>${l.nome}</option>`)}</select></${Campo}>
    <label class="check"><input type="checkbox" checked=${v.ativa} onChange=${(e) => setV({ ...v, ativa: e.target.checked })} /> Ativa</label>
  </${Modal}>`;
}

function Linhas({ edita }) {
  const { dados, api, recarregar } = useApp();
  const [nome, setNome] = useState('');
  const [ocupado, executar] = useAcao();
  async function salvar(l) {
    if (await executar(() => api.rpc('salvar_linha', { p: l }), 'Linha salva.')) { setNome(''); await recarregar(true); }
  }
  const fichas = (id) => dados.fichas.filter((f) => f.linha_id === id && f.ativo).length;
  return html`
    ${edita && html`<div class="filtros"><input class="entrada" placeholder="Nova linha (ex.: Pão de forma)" value=${nome} onInput=${(e) => setNome(e.target.value)} />
      <button class="btn btn-pri" disabled=${ocupado || !nome.trim()} onClick=${() => salvar({ nome })}>Adicionar</button></div>`}
    <${Tabela} linhas=${dados.linhas} vazio="Nenhuma linha cadastrada." colunas=${[
      { chave: 'nome', titulo: 'Linha' },
      { chave: 'f', titulo: 'Receitas', num: true, valor: (l) => fichas(l.id), render: (l) => fichas(l.id) },
      { chave: 'm', titulo: 'Masseiras', render: (l) => dados.maceiras.filter((m) => (m.linhas || []).includes(l.id)).map((m) => m.nome).join(', ') || '–' },
      { chave: 'ativo', titulo: '', ordenar: false, render: (l) => (edita ? html`<button class="btn btn-sec btn-peq" disabled=${ocupado} onClick=${(e) => { e.stopPropagation(); salvar({ id: l.id, nome: l.nome, ativo: !l.ativo }); }}>${l.ativo ? 'Desativar' : 'Ativar'}</button>`
        : l.ativo ? 'ativa' : 'inativa') },
    ]} />
    <p class="nota">A linha da receita (na ficha técnica) ajuda a sugerir a masseira na programação.</p>`;
}

const TEMPOS = [
  { chave: 'producao_inicio_turno', rotulo: 'Início do turno das masseiras', ajuda: 'A contagem da inatividade nunca começa antes desta hora. Depois dela, masseira livre com base na fila por mais que o “Tempo máximo de inatividade” (cadastro da masseira) fica vermelha.', hora: true },
  { chave: 'producao_tempo_padrao_min', rotulo: 'Tempo padrão da batelada (min)', ajuda: 'Usado quando a receita não tem tempo próprio.' },
  { chave: 'producao_prazo_finalizar_h', rotulo: 'Avisar batelada sem finalizar depois de (horas)', ajuda: 'Na tela Finalizar bateladas.' },
  { chave: 'producao_tolerancia_batelada_min', rotulo: 'Tolerância padrão da batelada (min)', ajuda: 'Minutos além do tempo da receita antes de a batelada ficar ATRASADA (vermelho). Cada receita pode ter a sua.' },
  { chave: 'mistura_parada_h', rotulo: 'Avisar base parada depois de (horas)', ajuda: 'Base pesada que não foi usada.' },
];

function Tempos({ edita }) {
  const { dados, api, recarregar } = useApp();
  const lista = TEMPOS.filter((t) => !t.hora || dados.params[t.chave] !== undefined);   // início do turno: depois da atualização 005 do banco
  const [v, setV] = useState(Object.fromEntries(lista.map((t) => [t.chave, String(dados.params[t.chave] ?? '')])));
  const [ocupado, executar] = useAcao();
  async function salvar() {
    if (await executar(() => api.rpc('salvar_parametros_producao', { p: Object.fromEntries(Object.entries(v).map(([k, x]) => [k, k === 'producao_inicio_turno' ? x : String(Math.round(n(x) || 0))])) }), 'Tempos salvos.')) await recarregar(true);
  }
  const fichas = dados.fichas.filter((f) => f.ativo);
  return html`<section class="painel">
    <p class="nota"><b>Regra das cores:</b> VERMELHO = o padeiro precisa agir agora · AMARELO = máquina parada, não depende dele.</p>
    <div class="semaforo-explica lista">
      <div><span class="luz s-verde"></span><b>Verde</b> batendo, até o tempo da receita + a tolerância (passou do tempo: “Pronta para finalizar?”)</div>
      <div><span class="luz s-vermelho"></span><b>Vermelho</b> batendo além do tempo + tolerância (“Finalize”) ou livre com base na fila além do tempo máximo de inatividade da masseira (“Inicie”)</div>
      <div><span class="luz s-azul"></span><b>Azul</b> livre, com base na fila, dentro do tempo máximo de inatividade</div>
      <div><span class="luz s-amarelo"></span><b>Amarelo</b> parada (manutenção ou sem carrinho ou forma): não conta inatividade</div>
      <div><span class="luz s-cinza"></span><b>Cinza</b> aguardando programação, aguardando pesagem ou base chegando (receba)</div>
    </div>
    <p class="nota">A inatividade só corre com base na fila. Começa no mais tarde entre: fim da última batelada, fim da última parada, início do turno e a chegada da base na fila vazia. Se a fila tem menos bases do que masseiras livres na linha, só ficam vermelhas tantas quantas as bases (as livres há mais tempo).</p>
    <div class="grade">${lista.map((t) => html`<${Campo} rotulo=${t.rotulo} ajuda=${t.ajuda}>
      ${!edita ? html`<b>${v[t.chave]}</b>` : t.hora ? html`<input class="entrada" type="time" value=${v[t.chave]} onInput=${(e) => setV({ ...v, [t.chave]: e.target.value })} />`
        : html`<${Numero} valor=${v[t.chave]} aoMudar=${(x) => setV({ ...v, [t.chave]: x })} />`}</${Campo}>`)}</div>
    ${edita && html`<button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>Salvar tempos</button>`}
  </section>
  <h3 class="titulo-secao">Tempo de cada receita</h3>
  <${Tabela} linhas=${fichas} vazio="Nenhuma ficha técnica." colunas=${[
    { chave: 'codigo', titulo: 'Código' }, { chave: 'nome', titulo: 'Receita' },
    { chave: 'l', titulo: 'Linha', render: (f) => dados.mapa.linha.get(f.linha_id)?.nome || '–' },
    { chave: 't', titulo: 'Tempo (min)', num: true, valor: (f) => tempoMedio(dados, f.id), render: (f) => html`${tempoMedio(dados, f.id)}${f.tempo_batelada_min ? '' : html` <small class="texto-cinza">(padrão)</small>`}` },
    { chave: 'tol', titulo: 'Tolerância (min)', num: true, valor: (f) => prazoBatelada(dados, f.id).tol, render: (f) => html`${prazoBatelada(dados, f.id).tol}${f.tolerancia_batelada_min != null ? '' : html` <small class="texto-cinza">(padrão)</small>`}` },
  ]} />
  <p class="nota">Para mudar o tempo de uma receita, abra a ficha técnica dela.</p>`;
}
