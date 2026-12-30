// Cadastro de fichas técnicas (receitas)
import { html, useState, useMemo, useEffect, useApp, Tabela, Modal, Campo, Escolher, QtdUnidade, Busca, Etiqueta, Cabecalho, Carregando, useAcao, confirmar, avisar, n, Filtros, limparSe } from '../ui.js';
import { contem, qtd, moeda, fator, dataHora, nomeUsuario, pl, hojeISO } from '../util.js';
import { Exportar } from '../exportar.js';
import { UltimaAlteracao } from '../historico.js';
import { Icone } from '../icones.js';
import { EstruturaProduto } from '../estrutura.js';

export function custoFicha(itens, mapaProduto) {
  // só os ingredientes (a embalagem é por unidade produzida e entra no custo da batelada)
  return itens.filter((it) => mapaProduto.get(it.produto_id)?.categoria !== 'embalagem').reduce((s, it) => s + Number(it.quantidade) * Number(mapaProduto.get(it.produto_id)?.custo_medio || 0), 0);
}

export function TelaFichas() {
  const { dados, podeFazer, ir } = useApp();
  const verCusto = podeFazer('custos');   // custo da receita só para a controladoria
  const [busca, setBusca] = useState('');
  const [inativos, setInativos] = useState(false);
  const [editando, setEditando] = useState(null);
  const [vendo, setVendo] = useState(null);   // ficha completa / estrutura do produto
  const pode = podeFazer('ficha_tecnica');
  const itensDe = (id) => dados.fichaItens.filter((i) => i.ficha_id === id);
  const linhas = useMemo(() => dados.fichas.filter((f) => (inativos || f.ativo) && contem(`${f.codigo} ${f.nome} ${f.produto_final}`, busca)), [dados, busca, inativos]);

  return html`
    <${Cabecalho} titulo="Fichas técnicas"  ajuda="Cada ficha é um PI (base, massa…) feito numa célula. Um PI pode ter matérias-primas e outros PIs dentro (estrutura do produto).">
      ${pode && html`<button class="btn btn-pri" onClick=${() => setEditando({})}><${Icone} nome="mais" tam=${18} /> Nova ficha</button>`}
    </${Cabecalho}>
    <${Filtros} aoLimpar=${limparSe([[busca, '', setBusca], [inativos, false, setInativos]])} acoes=${html`<span class="nota">${pl(linhas.length, 'receita', 'receitas')}</span>
      <${Exportar} titulo="Fichas técnicas" filtros=${pl(linhas.length, 'receita', 'receitas')} arquivo=${`fichas-tecnicas-${hojeISO()}`} linhas=${linhas.flatMap((f) => itensDe(f.id).map((it, i) => ({ f, it, i })))}
        colunas=${[{ titulo: 'Código', valor: (x) => (x.i === 0 ? x.f.codigo : '') }, { titulo: 'Nome da produção', valor: (x) => (x.i === 0 ? x.f.nome : ''), largura: 28 },
          { titulo: 'Produto final', valor: (x) => (x.i === 0 ? x.f.produto_final : '') }, { titulo: 'Rende por receita', valor: (x) => (x.i === 0 && x.f.rendimento_qtd ? Number(x.f.rendimento_qtd) : '') },
          { titulo: 'Unid. rendimento', valor: (x) => (x.i === 0 ? x.f.rendimento_unidade || '' : '') },
          { titulo: 'Cód. ingrediente', valor: (x) => dados.mapa.produto.get(x.it.produto_id)?.codigo }, { titulo: 'Ingrediente', valor: (x) => dados.mapa.produto.get(x.it.produto_id)?.descricao, largura: 32 },
          { titulo: 'Quantidade por receita', valor: (x) => Number(x.it.quantidade), num: true }, { titulo: 'Unid.', valor: (x) => dados.mapa.produto.get(x.it.produto_id)?.unidade_estoque },
          verCusto && { titulo: 'Custo estimado', valor: (x) => Math.round(Number(x.it.quantidade) * Number(dados.mapa.produto.get(x.it.produto_id)?.custo_medio || 0) * 100) / 100, num: true }].filter(Boolean)} />`} ativos=${inativos ? 1 : 0} fixo=${html`<${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Buscar receita" />`}>
      <label class="check"><input type="checkbox" checked=${inativos} onChange=${(e) => setInativos(e.target.checked)} /> Mostrar inativas</label>
    </${Filtros}>
    <${Tabela} linhas=${linhas} aoClicar=${setEditando} ordemInicial=${{ chave: 'nome', dir: 1 }}
      colunas=${[
        { chave: 'codigo', titulo: 'Código', render: (f) => html`<b>${f.codigo}</b>` },
        { chave: 'nome', titulo: 'Nome da produção', render: (f) => html`<b>${f.nome}</b>${!f.ativo && html` <${Etiqueta}>inativa</${Etiqueta}>`}` },
        { chave: 'celula', titulo: 'Feito na célula', valor: (f) => dados.mapa.celula?.get(f.celula_id)?.nome || '', render: (f) => dados.mapa.celula?.get(f.celula_id)?.nome || html`<small class="texto-cinza">–</small>` },
        { chave: 'rendimento_qtd', titulo: 'Rende por receita', num: true, valor: (f) => Number(f.rendimento_qtd || 0),
          render: (f) => (f.rendimento_qtd ? `${qtd(f.rendimento_qtd)} ${f.rendimento_unidade || ''}` : html`<${Etiqueta} cor="laranja">preencher</${Etiqueta}>`) },
        { chave: 'temp', titulo: 'Temperatura', valor: (f) => faixaTemperatura(f), render: (f) => faixaTemperatura(f) || html`<small class="texto-cinza">–</small>` },
        { chave: 'n', titulo: 'Ingredientes', num: true, valor: (f) => itensDe(f.id).length, render: (f) => itensDe(f.id).length },
        { chave: 'peso', titulo: 'Massa (kg)', num: true, valor: (f) => pesoKg(itensDe(f.id), dados.mapa.produto), render: (f) => qtd(pesoKg(itensDe(f.id), dados.mapa.produto)) },
        { chave: 'atualizado_em', titulo: 'Última alteração', render: (f) => (f.atualizado_em ? html`${dados.mapa.perfil.get(f.atualizado_por)?.nome}` : '–') }, { chave: 'quando', titulo: 'Quando', valor: (f) => f.atualizado_em || '', render: (f) => (f.atualizado_em ? dataHora(f.atualizado_em) : '–') },
        verCusto && { chave: 'custo', titulo: 'Custo estimado', num: true, valor: (f) => custoFicha(itensDe(f.id), dados.mapa.produto), render: (f) => moeda(custoFicha(itensDe(f.id), dados.mapa.produto)) },
        { chave: 'est', titulo: '', ordenar: false, render: (f) => html`<span class="acoes-linha" onClick=${(e) => e.stopPropagation()}><button class="btn btn-sec btn-peq" onClick=${() => setVendo(f)}>Ficha completa</button></span>` },
      ].filter(Boolean)} />
    ${verCusto && html`<p class="nota">Custo estimado = quantidade de cada ingrediente × custo médio atual do estoque. Custo completo (último e médio, por unidade) em Gestão de custos.</p>`}
    ${vendo && html`<${EstruturaProduto} dados=${dados} fichaId=${vendo.id} verCusto=${verCusto} aoFechar=${() => setVendo(null)} />`}
    ${editando && html`<${FormFicha} ficha=${editando} itens=${editando.id ? itensDe(editando.id) : []} aoFechar=${() => setEditando(null)}
      somenteLeitura=${!pode} aoUsar=${podeFazer('saida_receita') && editando.id ? () => ir('saidas', { aba: 'receita', ficha: editando.id }) : null} />`}`;
}

// v2.41: temperatura com vírgula (22,5) e sem zeros sobrando
const grau = (v) => (v === null || v === undefined || v === '' ? '' : String(Number(v)).replace('.', ','));
export const faixaTemperatura = (f) => (f?.controla_temperatura ? `${grau(f.temperatura_min)} a ${grau(f.temperatura_max)} °C` : '');

function pesoKg(itens, mp) {
  return itens.reduce((s, it) => s + (mp.get(it.produto_id)?.categoria !== 'embalagem' && String(mp.get(it.produto_id)?.unidade_estoque).toLowerCase() === 'kg' ? Number(it.quantidade) : 0), 0);
}

// aoCriado(id): cadastro de cima para baixo (a ficha de cima pediu um "+ Novo PI")
function FormFicha({ ficha, itens, aoFechar, somenteLeitura, aoUsar, aoCriado }) {
  const { dados, recarregar, api, podeFazer } = useApp();
  // ingredientes: matérias-primas e PIs (produto intermediário de outra ficha; nunca a própria)
  const mps = dados.produtos.filter((p) => p.ativo && (p.categoria === 'materia_prima' || (p.categoria === 'intermediario' && p.ficha_id && p.ficha_id !== ficha.id)));
  const [novoPI, setNovoPI] = useState(null);       // abre a ficha de um PI novo por cima
  const [esperandoPI, setEsperandoPI] = useState(null);   // ficha criada: quando o PI dela chegar nos dados, entra como ingrediente
  const [vendo, setVendo] = useState(false);
  const embs = dados.produtos.filter((p) => p.categoria === 'embalagem' && p.ativo);
  const ehEmb = (id) => dados.mapa.produto.get(id)?.categoria === 'embalagem';
  const [f, setF] = useState({ codigo: ficha.codigo || '', nome: ficha.nome || '', nome_base: ficha.nome_base || '', produto_final: ficha.produto_final || '', rendimento: ficha.rendimento || '',
    rendimento_qtd: ficha.rendimento_qtd ? String(Number(ficha.rendimento_qtd)).replace('.', ',') : '', rendimento_unidade: ficha.rendimento_unidade || 'pacotes',
    observacao: ficha.observacao || '', ativo: ficha.ativo !== false, linha_id: ficha.linha_id || null,
    tempo_batelada_min: ficha.tempo_batelada_min ? String(ficha.tempo_batelada_min) : '',
    tolerancia_batelada_min: ficha.tolerancia_batelada_min != null ? String(ficha.tolerancia_batelada_min) : '', celula_id: ficha.celula_id || null,
    // v2.41: controle da temperatura da massa (faixa mín./máx.; o padeiro digita ao finalizar; fora da faixa só registra)
    controla_temperatura: !!ficha.controla_temperatura, temperatura_min: grau(ficha.temperatura_min), temperatura_max: grau(ficha.temperatura_max) });
  const [embLinhas, setEmbLinhas] = useState(() => itens.filter((i) => ehEmb(i.produto_id)).map((i) => ({ k: Math.random(), produto_id: i.produto_id, quantidade: String(Number(i.quantidade)).replace('.', ',') })));
  const mudarEmb = (k, ch) => setEmbLinhas((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  itens = itens.filter((i) => !ehEmb(i.produto_id));
  const [linhas, setLinhas] = useState(() => itens.length ? itens.map((i) => ({ k: Math.random(), produto_id: i.produto_id, quantidade: String(i.quantidade).replace('.', ','), unidade: dados.mapa.produto.get(i.produto_id)?.unidade_estoque }))
    : [{ k: Math.random(), produto_id: null, quantidade: '', unidade: null }]);
  const [ocupado, executar] = useAcao();
  const set = (k) => (e) => setF((x) => ({ ...x, [k]: e?.target ? e.target.value : e }));
  const mudar = (k, ch) => setLinhas((l) => l.map((x) => (x.k === k ? { ...x, ...ch } : x)));
  useEffect(() => {   // o PI novo já chegou: entra como ingrediente (1 unidade)
    if (!esperandoPI) return;
    const pi = dados.produtos.find((p) => p.categoria === 'intermediario' && p.ficha_id === esperandoPI);
    if (!pi) return;
    setEsperandoPI(null);
    setLinhas((l) => [...l.filter((x) => x.produto_id), { k: Math.random(), produto_id: pi.id, quantidade: '1', unidade: pi.unidade_estoque }]);
  }, [dados, esperandoPI]);
  const custoEmbUn = (p, q) => { const pg = Number(p.peso_embalagem_g || 0); const u = String(p.unidade_estoque).toLowerCase();
    return (q || 0) * (u === 'kg' ? pg / 1000 : u === 'g' ? pg : 1) * Number(p.custo_medio || 0); };
  const custo = linhas.reduce((s, l) => { const p = dados.mapa.produto.get(l.produto_id); return s + (p ? (n(l.quantidade) || 0) * fator(p, l.unidade) * p.custo_medio : 0); }, 0);
  const custoEmb = embLinhas.reduce((s, l) => { const p = dados.mapa.produto.get(l.produto_id); return s + (p ? custoEmbUn(p, n(l.quantidade)) : 0); }, 0) * (n(f.rendimento_qtd) || 0);

  async function salvar() {
    const its = [...linhas.filter((l) => l.produto_id && n(l.quantidade) > 0).map((l) => ({ produto_id: l.produto_id, quantidade: n(l.quantidade), unidade: l.unidade })),
      ...embLinhas.filter((l) => l.produto_id && n(l.quantidade) > 0).map((l) => ({ produto_id: l.produto_id, quantidade: n(l.quantidade), unidade: dados.mapa.produto.get(l.produto_id).unidade_estoque }))];
    if (embLinhas.some((l) => l.produto_id && n(l.quantidade) > 0) && !(n(f.rendimento_qtd) > 0)) return avisar('Com embalagem na ficha, informe quanto 1 receita rende (para saber quantas embalagens usa).', 'erro');
    if (f.controla_temperatura) {
      const tmin = n(f.temperatura_min), tmax = n(f.temperatura_max);
      if (tmin === null || tmax === null) return avisar('Controlar temperatura: informe a temperatura mínima e a máxima (°C).', 'erro');
      if (tmin > tmax) return avisar('A temperatura mínima não pode ser maior que a máxima.', 'erro');
    }
    const rq = n(f.rendimento_qtd);
    if (f.rendimento_qtd && !(rq > 0)) return avisar('O rendimento por receita precisa ser um número maior que zero.', 'erro');
    const rend = rq > 0 ? { rendimento_qtd: rq, rendimento_unidade: String(f.rendimento_unidade || 'un').trim(), rendimento: `${String(f.rendimento_qtd).trim()} ${String(f.rendimento_unidade || 'un').trim()}` }
      : { rendimento_qtd: null, rendimento_unidade: null };
    const ok = await executar(() => api.rpc('salvar_ficha', { p: { ...f, ...rend, id: ficha.id || null, itens: its, tempo_batelada_min: f.tempo_batelada_min ? Math.round(n(f.tempo_batelada_min)) : null,
      tolerancia_batelada_min: f.tolerancia_batelada_min !== '' && f.tolerancia_batelada_min != null && n(f.tolerancia_batelada_min) !== null ? Math.round(n(f.tolerancia_batelada_min)) : null } }), 'Ficha técnica salva.');
    if (ok) { await recarregar(); if (aoCriado && !ficha.id) aoCriado(ok); aoFechar(); }
  }
  async function alternarAtivo() {
    const desativar = ficha.ativo !== false;
    const ok = await confirmar({ titulo: desativar ? 'Desativar receita' : 'Reativar receita', perigo: desativar, ok: desativar ? 'Desativar' : 'Reativar',
      mensagem: desativar ? `"${ficha.nome}" deixa de aparecer para a pesagem. O histórico das produções continua guardado.` : `"${ficha.nome}" volta a aparecer para a pesagem.` });
    if (!ok) return;
    const its = [...itens, ...embLinhas.map((l) => ({ produto_id: l.produto_id, quantidade: n(l.quantidade) }))].map((i) => ({ produto_id: i.produto_id, quantidade: i.quantidade, unidade: dados.mapa.produto.get(i.produto_id)?.unidade_estoque }));
    if (await executar(() => api.rpc('salvar_ficha', { p: { ...ficha, ativo: !desativar, itens: its } }), desativar ? 'Receita desativada.' : 'Receita reativada.')) { await recarregar(); aoFechar(); }
  }
  return html`<${Modal} titulo=${ficha.id ? `${ficha.codigo} · ${ficha.nome}${ficha.ativo === false ? ' (inativa)' : ''}` : 'Nova ficha técnica'} aoFechar=${aoFechar} largo
    rodape=${html`${ficha.id && html`<button class="btn btn-sec" onClick=${() => setVendo(true)}>Ficha completa e estrutura</button>`}
      ${aoUsar && html`<button class="btn btn-sec" onClick=${aoUsar}>Dar saída com esta receita</button>`}
      ${!somenteLeitura && ficha.id && html`<button class=${'btn ' + (ficha.ativo === false ? 'btn-sec' : 'btn-perigo-sec')} disabled=${ocupado} onClick=${alternarAtivo}>
        ${ficha.ativo === false ? 'Reativar receita' : 'Desativar receita'}</button>`}
      <span class="espaco"></span>
      ${somenteLeitura ? html`<button class="btn btn-sec" onClick=${aoFechar}>Fechar</button>`
        : html`<button class="btn btn-sec" onClick=${aoFechar}>Cancelar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>${ocupado ? 'Salvando…' : 'Salvar'}</button>`}`}>
    <fieldset disabled=${somenteLeitura} class="grade">
      <${Campo} rotulo="Código da receita" ajuda=${ficha.id ? '' : 'Deixe vazio para gerar automático (R001, R002…).'}>
        <input class="entrada" value=${f.codigo} placeholder=${ficha.id ? '' : 'automático'} onInput=${set('codigo')} /></${Campo}>
      <${Campo} rotulo="Nome da produção (a massa: aparece na programação, pesagem e masseiras)" obrigatorio classe="larga"><input class="entrada" value=${f.nome} onInput=${set('nome')} /></${Campo}>
      <${Campo} rotulo="Feito na célula" ajuda="Qual setor produz este PI (ex.: Pesagem faz a base; Prod_Massas faz a massa).">
        <select class="entrada" value=${f.celula_id || ''} onChange=${(e) => set('celula_id')(e.target.value ? Number(e.target.value) : null)}>
          <option value="">–</option>${(dados.celulas || []).filter((c) => c.ativa || c.id === f.celula_id).map((c) => html`<option value=${c.id}>${c.nome}</option>`)}</select></${Campo}>
      ${!f.celula_id && html`<${Campo} rotulo="Nome da base (modelo antigo, sem célula)" classe="larga" ajuda=${`Só para fichas sem célula. Vazio = "Base – ${f.nome || 'nome da massa'}".`}>
        <input class="entrada" maxlength="120" value=${f.nome_base} onInput=${set('nome_base')} placeholder="Base do …" /></${Campo}>`}
      <${Campo} rotulo="Produto final"><input class="entrada" value=${f.produto_final} onInput=${set('produto_final')} /></${Campo}>
      <${Campo} rotulo="Rende por receita (batelada)" ajuda="Quanto 1 batelada produz. Em kg de massa, o sistema calcula os pacotes de cada produto comercial pelo peso do pacote.">
        <div class="linha-campo"><input class="entrada" inputmode="decimal" placeholder="ex.: 180" value=${f.rendimento_qtd} onInput=${set('rendimento_qtd')} />
          <input class="entrada" list="unidades-rendimento" placeholder="pacotes" value=${f.rendimento_unidade} onInput=${set('rendimento_unidade')} />
          <datalist id="unidades-rendimento"><option value="pacotes" /><option value="unidades" /><option value="pães" /><option value="kg" /><option value="caixas" /></datalist></div></${Campo}>
      <${Campo} rotulo="Linha de produção" ajuda="Ajuda a sugerir a masseira na programação.">
        <select class="entrada" value=${f.linha_id || ''} onChange=${(e) => set('linha_id')(e.target.value ? Number(e.target.value) : null)}>
          <option value="">–</option>${dados.linhas.filter((l) => l.ativo || l.id === f.linha_id).map((l) => html`<option value=${l.id}>${l.nome}</option>`)}</select></${Campo}>
      <${Campo} rotulo="Tempo normal de 1 batelada (min)" ajuda=${`Do início até finalizar. Passou disso: fica em ATENÇÃO. Vazio = padrão (${dados.params.producao_tempo_padrao_min || 20} min).`}>
        <input class="entrada" inputmode="numeric" value=${f.tempo_batelada_min} onInput=${set('tempo_batelada_min')} placeholder=${String(dados.params.producao_tempo_padrao_min || 20)} /></${Campo}>
      <${Campo} rotulo="Tolerância (min)" ajuda=${`Minutos a mais permitidos (ex.: panetone com 2 fases tem tolerância maior). Passou do tempo + tolerância: ATRASADA. Vazio = padrão (${dados.params.producao_tolerancia_batelada_min ?? 10} min).`}>
        <input class="entrada" inputmode="numeric" value=${f.tolerancia_batelada_min} onInput=${set('tolerancia_batelada_min')} placeholder=${String(dados.params.producao_tolerancia_batelada_min ?? 10)} /></${Campo}>
      <${Campo} rotulo="Temperatura da massa" classe="larga" ajuda="Marcado: ao finalizar a batelada deste PI, o padeiro digita a temperatura da massa. Fora da faixa só fica registrado (não avisa nem trava).">
        <label class="check"><input type="checkbox" checked=${f.controla_temperatura} onChange=${(e) => set('controla_temperatura')(e.target.checked)} /> Controlar temperatura</label></${Campo}>
      ${f.controla_temperatura && html`<${Campo} rotulo="Temperatura mínima (°C)" obrigatorio>
          <input class="entrada" inputmode="decimal" maxlength="5" placeholder="ex.: 22" value=${f.temperatura_min} onInput=${set('temperatura_min')} /></${Campo}>
        <${Campo} rotulo="Temperatura máxima (°C)" obrigatorio>
          <input class="entrada" inputmode="decimal" maxlength="5" placeholder="ex.: 28" value=${f.temperatura_max} onInput=${set('temperatura_max')} /></${Campo}>`}
      <${Campo} rotulo="Observação" classe="larga"><textarea class="entrada" rows="2" value=${f.observacao} onInput=${set('observacao')}></textarea></${Campo}>
    </fieldset>
    <h3>Ingredientes: matérias-primas e PIs (quantidade para 1 receita)</h3>
    <div class="linhas-itens">
      ${linhas.map((l) => { const p = dados.mapa.produto.get(l.produto_id); return html`<div class="linha-item" key=${l.k}>
        <${Escolher} itens=${mps} valor=${l.produto_id} desabilitado=${somenteLeitura} rotuloDe=${(x) => `${x.categoria === 'intermediario' ? 'PI · ' : ''}${x.codigo} · ${x.descricao}`}
          detalheDe=${(x) => (x.categoria === 'intermediario' ? `PI feito em ${dados.mapa.celula?.get(dados.mapa.ficha.get(x.ficha_id)?.celula_id)?.nome || '–'}` : [x.grupo, x.classificacao && `classificação ${x.classificacao}`, x.marca].filter(Boolean).join(' · '))}
          aoMudar=${(id, pr) => mudar(l.k, { produto_id: id, unidade: pr.unidade_estoque })} placeholder="Matéria-prima ou PI…" />
        <${QtdUnidade} produto=${p} valor=${l.quantidade} unidade=${l.unidade} desabilitado=${somenteLeitura || !p}
          aoMudar=${(v, u) => mudar(l.k, { quantidade: v, unidade: u })} />
        ${!somenteLeitura && html`<button class="btn-icone" title="Remover" onClick=${() => setLinhas((x) => x.filter((y) => y.k !== l.k))}>✕</button>`}
      </div>`; })}
    </div>
    ${!somenteLeitura && html`<div class="acoes-linha"><button class="btn btn-sec" onClick=${() => setLinhas((x) => [...x, { k: Math.random(), produto_id: null, quantidade: '', unidade: null }])}>+ Ingrediente</button>
      <button class="btn btn-sec" onClick=${() => setNovoPI({})} title="Cria a ficha de um PI de baixo (ex.: a base) e já coloca ele aqui">+ Novo PI</button></div>`}
    <h3>Embalagem (só para o custo)</h3>
    <p class="nota">Quantas embalagens por <b>1 unidade produzida</b> (ex.: 1 saquinho por pacote). Não baixa o estoque aqui: a embalagem sai por requisição. Quando a embalagem for marcada como “baixa pela produção”, ela passa a baixar ao finalizar a batelada.</p>
    <div class="linhas-itens">${embLinhas.map((l) => { const p = dados.mapa.produto.get(l.produto_id); return html`<div class="linha-item" key=${l.k}>
      <${Escolher} itens=${embs} valor=${l.produto_id} desabilitado=${somenteLeitura} rotuloDe=${(x) => `${x.codigo} · ${x.descricao}`}
        detalheDe=${(x) => (x.peso_embalagem_g ? `${x.peso_embalagem_g} g cada` : 'sem peso médio')} aoMudar=${(id) => mudarEmb(l.k, { produto_id: id })} placeholder="Embalagem…" />
      <div class="qtd-un"><input class="entrada" inputmode="decimal" value=${l.quantidade} disabled=${somenteLeitura || !p} onInput=${(e) => mudarEmb(l.k, { quantidade: e.target.value })} /><span>por ${f.rendimento_unidade ? f.rendimento_unidade.replace(/s$/, '') : 'unidade'}</span></div>
      ${!somenteLeitura && html`<button class="btn-icone" title="Remover" onClick=${() => setEmbLinhas((x) => x.filter((y) => y.k !== l.k))}>✕</button>`}
      ${p && !p.peso_embalagem_g && ['kg', 'g'].includes(String(p.unidade_estoque).toLowerCase()) && html`<small class="larga texto-vermelho">Esta embalagem não tem peso médio no cadastro: o custo fica zerado.</small>`}
    </div>`; })}</div>
    ${!somenteLeitura && html`<button class="btn btn-sec btn-peq" onClick=${() => setEmbLinhas((x) => [...x, { k: Math.random(), produto_id: null, quantidade: '1' }])}>+ Embalagem</button>`}
    ${podeFazer('custos') && html`<p class="nota">Custo estimado de 1 receita: <b>${moeda(custo)}</b>${custoEmb > 0 ? html` + embalagem <b>${moeda(custoEmb)}</b> = <b>${moeda(custo + custoEmb)}</b>` : ''}.</p>`}
    ${ficha.id && html`<${UltimaAlteracao} reg=${ficha} /><${HistoricoFicha} fichaId=${ficha.id} />`}
    ${novoPI && html`<${FormFicha} ficha=${novoPI} itens=${[]} aoFechar=${() => setNovoPI(null)} aoCriado=${(id) => setEsperandoPI(id)} />`}
    ${vendo && html`<${EstruturaProduto} dados=${dados} fichaId=${ficha.id} verCusto=${podeFazer('custos')} aoFechar=${() => setVendo(false)} />`}
  </${Modal}>`;
}

// Histórico legível das alterações da ficha (quem, quando e o que mudou)
function HistoricoFicha({ fichaId }) {
  const { dados, api } = useApp();
  const [h, setH] = useState(null);
  useEffect(() => { api.listar('fichas_historico', { eq: { ficha_id: fichaId }, ordem: ['id', 'desc'] }).then(setH).catch(() => setH([])); }, [fichaId]);
  return html`<div class="historico"><h3>Histórico de alterações da receita</h3>
    ${h === null ? html`<${Carregando} />` : h.length === 0 ? html`<p class="nota">Sem alterações registradas.</p>`
      : html`<ul class="linha-tempo">${h.map((x) => html`<li><div><b>${nomeUsuario(dados.mapa.perfil.get(x.usuario_id))}</b> <small>${dataHora(x.data_hora)}</small></div>
          <div class="quebra">${x.descricao}</div></li>`)}</ul>`}</div>`;
}
