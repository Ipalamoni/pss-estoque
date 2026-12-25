// Cadastro de fornecedores
import { html, useState, useMemo, useEffect, useApp, Tabela, Modal, Campo, Numero, Busca, Etiqueta, Cabecalho, useAcao, confirmar, n, Filtros, limparSe } from '../ui.js';
import { contem, hojeISO, pl, formatarDoc, mascaraDoc, docLimpo, problemaDoc, rotuloDoc, TIPOS_PESSOA } from '../util.js';
import { Exportar } from '../exportar.js';
import { Icone } from '../icones.js';
import { UltimaAlteracao, HistoricoAuditoria } from '../historico.js';

export function TelaFornecedores() {
  const { dados, podeFazer, estadoRota, setEstadoRota } = useApp();
  const [busca, setBusca] = useState('');
  const [inativos, setInativos] = useState(false);
  const [editando, setEditando] = useState(null);
  const pode = podeFazer('cadastro_fornecedor');
  // veio do sininho ("Completar cadastro"): abre o fornecedor direto
  useEffect(() => { const id = estadoRota?.abrirId; if (id) { const f = dados.mapa.fornecedor.get(id); if (f) setEditando(f); setEstadoRota(null); } }, [estadoRota]);
  const pre = dados.fornecedores.filter((f) => f.pre_cadastro);
  const linhas = useMemo(() => dados.fornecedores.filter((f) => (inativos || f.ativo) && contem(`${f.nome} ${f.razao_social || ''} ${f.cnpj || ''} ${formatarDoc(f.cnpj, f.tipo_pessoa)} ${f.contato} ${f.cidade || ''}`, busca)), [dados, busca, inativos]);
  const qtdProdutos = (id) => dados.produtos.filter((p) => p.fornecedor_padrao_id === id).length;

  return html`
    <${Cabecalho} titulo="Fornecedores">
      ${pode && html`<button class="btn btn-pri" onClick=${() => setEditando({})}><${Icone} nome="mais" tam=${18} /> Novo fornecedor</button>`}
    </${Cabecalho}>
    ${pre.length > 0 && html`<div class="alerta alerta-pre"><b>${pre.length === 1 ? '1 fornecedor pré-cadastrado' : `${pre.length} fornecedores pré-cadastrados`} no recebimento.</b> ${pode ? 'Abra, complete e salve:' : 'O comprador vai completar:'}
      <span class="pre-lista">${pre.map((f) => html`<button type="button" class="chip" key=${f.id} onClick=${() => setEditando(f)}>${f.nome}</button>`)}</span></div>`}
    <${Filtros} aoLimpar=${limparSe([[busca, '', setBusca], [inativos, false, setInativos]])} acoes=${html`<span class="nota">${pl(linhas.length, 'fornecedor', 'fornecedores')}</span>
      <${Exportar} tabela="fornecedores.telafornecedores" titulo="Cadastro de fornecedores" filtros=${pl(linhas.length, 'fornecedor', 'fornecedores')} arquivo=${`fornecedores-${hojeISO()}`} linhas=${linhas} colunas=${[
        { titulo: 'Nome fantasia', valor: (f) => f.nome, largura: 28 }, { titulo: 'Razão social', valor: (f) => f.razao_social, largura: 32 }, { titulo: 'Tipo', valor: (f) => (f.tipo_pessoa === 'PF' ? 'Pessoa física' : 'Pessoa jurídica') }, { titulo: 'CNPJ / CPF', valor: (f) => formatarDoc(f.cnpj, f.tipo_pessoa), largura: 20 },
        { titulo: 'Inscr. estadual', valor: (f) => f.inscricao_estadual }, { titulo: 'Contato', valor: (f) => f.contato }, { titulo: 'Telefone', valor: (f) => f.telefone },
        { titulo: 'WhatsApp', valor: (f) => f.whatsapp }, { titulo: 'E-mail', valor: (f) => f.email, largura: 28 }, { titulo: 'Endereço', valor: (f) => f.endereco, largura: 30 },
        { titulo: 'Bairro', valor: (f) => f.bairro }, { titulo: 'Cidade', valor: (f) => f.cidade }, { titulo: 'UF', valor: (f) => f.uf }, { titulo: 'CEP', valor: (f) => f.cep },
        { titulo: 'Condição de pagamento', valor: (f) => f.condicao_pagamento }, { titulo: 'Prazo (dias)', valor: (f) => f.prazo_entrega_dias, num: true },
        { titulo: 'Ativo', valor: (f) => (f.ativo ? 'sim' : 'não') }]} />`} ativos=${inativos ? 1 : 0} fixo=${html`<${Busca} valor=${busca} aoMudar=${setBusca} placeholder="Buscar por nome, CNPJ, CPF ou contato" />`}>
      <label class="check"><input type="checkbox" checked=${inativos} onChange=${(e) => setInativos(e.target.checked)} /> Mostrar inativos</label>
    </${Filtros}>
    <${Tabela} id="fornecedores.telafornecedores" linhas=${linhas} aoClicar=${setEditando} ordemInicial=${{ chave: 'nome', dir: 1 }}
      colunas=${[
        { chave: 'nome', titulo: 'Fornecedor', render: (f) => html`<b>${f.nome}</b>${f.pre_cadastro && html`<span class="tag-pre">pré-cadastro</span>`}${!f.ativo && html` <${Etiqueta}>inativo</${Etiqueta}>`}` },
        { chave: 'cnpj', titulo: 'CNPJ / CPF', render: (f) => formatarDoc(f.cnpj, f.tipo_pessoa) || '–' },
        { chave: 'cidade', titulo: 'Cidade', render: (f) => [f.cidade, f.uf].filter(Boolean).join('/') || '–' },
        { chave: 'contato', titulo: 'Contato', render: (f) => [f.contato, f.whatsapp || f.telefone].filter(Boolean).join(' · ') },
        { chave: 'email', titulo: 'E-mail' },
        { chave: 'prazo_entrega_dias', titulo: 'Prazo (dias)', num: true },
        { chave: 'qtd', titulo: 'Produtos', num: true, valor: (f) => qtdProdutos(f.id), render: (f) => qtdProdutos(f.id) },
      ]} />
    ${editando && html`<${FormFornecedor} fornecedor=${editando} aoFechar=${() => setEditando(null)} somenteLeitura=${!pode} />`}`;
}

function FormFornecedor({ fornecedor, aoFechar, somenteLeitura }) {
  const { recarregar, api } = useApp();
  const [f, setF] = useState({ nome: '', razao_social: '', tipo_pessoa: 'PJ', cnpj: '', inscricao_estadual: '', contato: '', telefone: '', whatsapp: '', email: '',
    endereco: '', bairro: '', cidade: '', uf: '', cep: '', condicao_pagamento: '', prazo_entrega_dias: '', observacao: '', ativo: true,
    ...Object.fromEntries(Object.entries(fornecedor).map(([k, v]) => [k, v ?? ''])), tipo_pessoa: fornecedor.tipo_pessoa || 'PJ' });
  const problema = problemaDoc(f.cnpj, f.tipo_pessoa);
  const [ocupado, executar] = useAcao();
  const set = (k) => (e) => setF((x) => ({ ...x, [k]: e?.target ? e.target.value : e }));
  async function salvar() {
    const ok = await executar(() => api.rpc('salvar_fornecedor', { p: { ...f, id: fornecedor.id || null, cnpj: docLimpo(f.cnpj, f.tipo_pessoa), prazo_entrega_dias: n(f.prazo_entrega_dias) } }), 'Fornecedor salvo.');
    if (ok) { await recarregar(); aoFechar(); }
  }
  async function alternarAtivo() {
    const desativar = fornecedor.ativo !== false;
    const ok = await confirmar({ titulo: desativar ? 'Desativar fornecedor' : 'Reativar fornecedor', perigo: desativar, ok: desativar ? 'Desativar' : 'Reativar',
      mensagem: desativar ? `"${fornecedor.nome}" deixa de aparecer para novos pedidos. Pedidos e histórico continuam guardados.` : `"${fornecedor.nome}" volta a aparecer nas listas.` });
    if (!ok) return;
    if (await executar(() => api.rpc('salvar_fornecedor', { p: { ...fornecedor, ativo: !desativar } }), desativar ? 'Fornecedor desativado.' : 'Fornecedor reativado.')) { await recarregar(); aoFechar(); }
  }
  return html`<${Modal} titulo=${fornecedor.id ? `${fornecedor.nome}${fornecedor.ativo === false ? ' (inativo)' : ''}` : 'Novo fornecedor'} aoFechar=${aoFechar} largo
    rodape=${somenteLeitura ? html`<button class="btn btn-sec" onClick=${aoFechar}>Fechar</button>`
      : html`${fornecedor.id && html`<button class=${'btn ' + (fornecedor.ativo === false ? 'btn-sec' : 'btn-perigo-sec')} disabled=${ocupado} onClick=${alternarAtivo}>
          ${fornecedor.ativo === false ? 'Reativar fornecedor' : 'Desativar fornecedor'}</button>`}<span class="espaco"></span>
        <button class="btn btn-sec" onClick=${aoFechar}>Cancelar</button><button class="btn btn-pri" disabled=${ocupado} onClick=${salvar}>${ocupado ? 'Salvando…' : 'Salvar'}</button>`}>
    <fieldset disabled=${somenteLeitura} class="grade">
      <${Campo} rotulo="Nome fantasia (aparece nas telas)" obrigatorio><input class="entrada" value=${f.nome} onInput=${set('nome')} /></${Campo}>
      <${Campo} rotulo="Razão social" classe="larga2"><input class="entrada" value=${f.razao_social} onInput=${set('razao_social')} /></${Campo}>
      <${Campo} rotulo="Tipo de pessoa"><select class="entrada" value=${f.tipo_pessoa}
          onChange=${(e) => setF((x) => ({ ...x, tipo_pessoa: e.target.value, cnpj: docLimpo(x.cnpj, e.target.value) }))}>
        ${TIPOS_PESSOA.map((t) => html`<option value=${t.id}>${t.titulo}</option>`)}</select></${Campo}>
      <${Campo} rotulo=${rotuloDoc(f.tipo_pessoa)} ajuda=${problema ? html`<span class="texto-erro">${problema}</span>` : 'Digite só os números; a pontuação entra sozinha. Opcional.'}>
        <input class="entrada" inputmode="numeric" autocomplete="off" value=${mascaraDoc(f.cnpj, f.tipo_pessoa)}
          onInput=${(e) => set('cnpj')(docLimpo(e.target.value, f.tipo_pessoa))}
          placeholder=${f.tipo_pessoa === 'PF' ? '000.000.000-00' : '00.000.000/0000-00'} /></${Campo}>
      <${Campo} rotulo="Inscrição estadual"><input class="entrada" value=${f.inscricao_estadual} onInput=${set('inscricao_estadual')} /></${Campo}>
      <${Campo} rotulo="Contato (vendedor)"><input class="entrada" value=${f.contato} onInput=${set('contato')} /></${Campo}>
      <${Campo} rotulo="Telefone"><input class="entrada" inputmode="tel" value=${f.telefone} onInput=${set('telefone')} /></${Campo}>
      <${Campo} rotulo="WhatsApp"><input class="entrada" inputmode="tel" value=${f.whatsapp} onInput=${set('whatsapp')} /></${Campo}>
      <${Campo} rotulo="E-mail"><input class="entrada" type="email" value=${f.email} onInput=${set('email')} /></${Campo}>
      <${Campo} rotulo="Endereço (rua, número)" classe="larga2"><input class="entrada" value=${f.endereco} onInput=${set('endereco')} /></${Campo}>
      <${Campo} rotulo="Bairro"><input class="entrada" value=${f.bairro} onInput=${set('bairro')} /></${Campo}>
      <${Campo} rotulo="Cidade"><input class="entrada" value=${f.cidade} onInput=${set('cidade')} /></${Campo}>
      <${Campo} rotulo="UF"><input class="entrada" maxlength="2" value=${f.uf} onInput=${(e) => set('uf')(e.target.value.toUpperCase())} placeholder="SP" /></${Campo}>
      <${Campo} rotulo="CEP"><input class="entrada" inputmode="numeric" value=${f.cep} onInput=${set('cep')} /></${Campo}>
      <${Campo} rotulo="Condição de pagamento" ajuda="Vem preenchida no pedido."><input class="entrada" value=${f.condicao_pagamento} onInput=${set('condicao_pagamento')} placeholder="ex.: 28 dias" /></${Campo}>
      <${Campo} rotulo="Prazo de entrega habitual (dias)" ajuda="Sugere a previsão de entrega no pedido."><${Numero} valor=${f.prazo_entrega_dias} aoMudar=${set('prazo_entrega_dias')} /></${Campo}>
      <${Campo} rotulo="Observação" classe="larga"><textarea class="entrada" rows="2" value=${f.observacao} onInput=${set('observacao')}></textarea></${Campo}>
    </fieldset>
    ${fornecedor.id && html`<${UltimaAlteracao} reg=${fornecedor} /><${HistoricoAuditoria} tabela="fornecedores" id=${fornecedor.id} />`}
  </${Modal}>`;
}
