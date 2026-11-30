// =====================================================================
// FATURAMENTO (v2.33) — conta "o que dá para faturar hoje" (sem tela: dá para testar sozinho)
// Regras do dono (30/11/2026):
//  · Olha SÓ de hoje para frente: pedido atrasado conta como produção de HOJE.
//  · Oferta de cada massa = bateladas programadas para hoje × rendimento da ficha (em PACOTES, unidade comercial),
//    supondo que tudo o que está programado hoje seja finalizado (o já finalizado conta pelo que foi produzido).
//  · Massa com destino (marca) definido é SÓ daquela marca. Massa "a definir" pode virar qualquer marca dela.
//  · Pedidos na ordem de chegada (data; no mesmo dia, nº do pedido menor primeiro), ou na ordem da simulação.
//  · Pedido só "fatura hoje" se TODOS os itens estiverem completos; senão é parcial (e não segura o pão).
//  · Produto do pedido sem ligação com uma massa = "não parametrizado" (não entra na conta, ganha etiqueta).
//  · Estoque de pão pronto: fica para depois (não conta).
// =====================================================================

const numPedido = (n) => { const x = Number(String(n).replace(/\D/g, '')); return Number.isFinite(x) && String(n).trim() !== '' ? x : Infinity; };
export const chavePedido = (p) => `${p.empresa}|${p.numero}`;

// pedidos (um por empresa|número) com os itens, na ordem de chegada
export function montarPedidos(linhas) {
  const m = new Map();
  for (const r of linhas || []) {
    const k = chavePedido(r);
    let p = m.get(k);
    if (!p) {
      p = { chave: k, empresa: r.empresa, numero: r.numero, data: r.data, cliente: r.cliente || r.cliente_codigo || '—', cliente_codigo: r.cliente_codigo,
        cliente_nome: r.cliente_nome, rede: r.rede, cidade: r.cidade, uf: r.uf, vendedor: r.vendedor, romaneio: r.romaneio, itens: [], valor: 0, semValor: false, pacotes: 0 };
      m.set(k, p);
    }
    if (r.data < p.data) p.data = r.data;
    p.itens.push({ codigo: r.produto_codigo, nome: r.produto_nome, grupo: r.grupo, quantidade: Number(r.quantidade) || 0, valor: r.valor === null || r.valor === undefined ? null : Number(r.valor) });
    p.pacotes += Number(r.quantidade) || 0;
    if (r.valor === null || r.valor === undefined) p.semValor = true; else p.valor += Number(r.valor);
  }
  return [...m.values()].sort(ordemChegada);
}
export const ordemChegada = (a, b) => String(a.data).localeCompare(String(b.data)) || numPedido(a.numero) - numPedido(b.numero)
  || String(a.numero).localeCompare(String(b.numero)) || String(a.empresa).localeCompare(String(b.empresa));

// aplica uma ordem salva (lista de chaves); pedidos novos (fora da lista) vão para o fim, na ordem de chegada
export function aplicarOrdem(pedidos, lista) {
  if (!lista || !lista.length) return pedidos;
  const pos = new Map(lista.map((k, i) => [k, i]));
  return [...pedidos].sort((a, b) => (pos.has(a.chave) ? pos.get(a.chave) : 1e9) - (pos.has(b.chave) ? pos.get(b.chave) : 1e9) || ordemChegada(a, b));
}

// OFERTA DE HOJE: por marca (massa com destino) e por massa sem marca
export function ofertaHoje(d) {
  const fichas = new Map((d.fichas || []).map((f) => [f.id, f]));
  const marcada = new Map();   // produto comercial → pacotes
  const livre = new Map();     // ficha (massa) → pacotes sem marca
  const massas = new Map();    // ficha → resumo para a tela
  for (const g of d.programacao || []) {
    const f = fichas.get(g.ficha_id);
    const rend = Number(f?.rendimento) || 0;
    const receitas = Number(g.receitas) || 0;
    const fin = Number(g.finalizadas) || 0;
    const produzido = Number(g.produzido) || 0;
    const faltam = g.encerrada ? 0 : Math.max(0, receitas - fin);
    const pacotes = produzido + faltam * rend;
    const ms = massas.get(g.ficha_id) || { ficha_id: g.ficha_id, nome: f?.nome || 'Massa', codigo: f?.codigo, rendimento: rend, unidade: f?.unidade,
      receitas: 0, receitasLivres: 0, finalizadas: 0, produzido: 0, pacotes: 0, livre: 0, marcadas: new Map() };
    ms.receitas += receitas; ms.finalizadas += fin; ms.produzido += produzido; ms.pacotes += pacotes;
    if (g.destino_id) { marcada.set(g.destino_id, (marcada.get(g.destino_id) || 0) + pacotes); ms.marcadas.set(g.destino_id, (ms.marcadas.get(g.destino_id) || 0) + pacotes); }
    else { livre.set(g.ficha_id, (livre.get(g.ficha_id) || 0) + pacotes); ms.livre += pacotes; ms.receitasLivres += receitas; }
    massas.set(g.ficha_id, ms);
  }
  return { marcada, livre, massas, fichas };
}

// A CONTA: percorre os pedidos na ordem e diz o que fatura hoje
export function calcularFaturamento(d, pedidos) {
  const of = ofertaHoje(d);
  const pas = new Map((d.produtos || []).map((p) => [String(p.codigo).trim(), p]));
  const marcada = new Map(of.marcada);
  const livre = new Map(of.livre);
  const resultado = [];
  const naoParam = new Map();
  for (const ped of pedidos) {
    const tm = new Map(marcada); const tl = new Map(livre);   // tentativa: só vira consumo se o pedido sair inteiro
    let completos = 0; let faltando = 0; let np = 0; let algum = 0;
    const itens = ped.itens.map((it) => {
      const pa = pas.get(String(it.codigo).trim());
      const f = pa?.ficha_id ? of.fichas.get(pa.ficha_id) : null;
      if (!pa || !pa.ficha_id) {
        np += 1;
        const x = naoParam.get(it.codigo) || { codigo: it.codigo, nome: it.nome, pacotes: 0, pedidos: 0, semFicha: !!pa };
        x.pacotes += it.quantidade; x.pedidos += 1; naoParam.set(it.codigo, x);
        return { ...it, situacao: 'nao_param', motivo: pa ? 'produto sem massa ligada' : 'produto não cadastrado em Produtos comerciais' };
      }
      const semRend = !(Number(f?.rendimento) > 0);
      const doMarcado = Math.min(tm.get(pa.id) || 0, it.quantidade);
      const doLivre = Math.min(tl.get(pa.ficha_id) || 0, it.quantidade - doMarcado);
      const coberto = doMarcado + doLivre;
      tm.set(pa.id, (tm.get(pa.id) || 0) - doMarcado); tl.set(pa.ficha_id, (tl.get(pa.ficha_id) || 0) - doLivre);
      const ok = coberto >= it.quantidade - 1e-9;
      if (ok) completos += 1; else faltando += 1;
      if (coberto > 0) algum += 1;
      return { ...it, pa, massa: f?.nome || '', ficha_id: pa.ficha_id, situacao: ok ? 'ok' : 'falta', coberto, falta: Math.max(0, it.quantidade - coberto), doMarcado, doLivre, semRend };
    });
    let situacao;
    if (faltando === 0 && completos > 0) {
      for (const [k, v] of tm) marcada.set(k, v);   // o pedido sai inteiro: o pão fica com ele
      for (const [k, v] of tl) livre.set(k, v);
      situacao = np ? 'fatura_np' : 'fatura';
    } else situacao = completos === 0 && algum === 0 ? (np && !faltando ? 'so_np' : 'nao') : 'parcial';
    resultado.push({ ...ped, itensCalc: itens, situacao, np, faltando });
  }
  // por massa: pedido × produção (com a parte de cada marca)
  const porMassa = new Map();
  const garantir = (fid) => {
    if (!porMassa.has(fid)) {
      const ms = of.massas.get(fid);
      const f = of.fichas.get(fid);
      porMassa.set(fid, { ficha_id: fid, nome: ms?.nome || f?.nome || 'Massa', rendimento: Number(f?.rendimento) || 0, receitas: ms?.receitas || 0, receitasLivres: ms?.receitasLivres || 0,
        finalizadas: ms?.finalizadas || 0, produzido: ms?.produzido || 0, pacotes: ms?.pacotes || 0, livre: ms?.livre || 0, pedido: 0, marcas: new Map() });
    }
    return porMassa.get(fid);
  };
  for (const fid of of.massas.keys()) garantir(fid);
  for (const ped of pedidos) for (const it of ped.itens) {
    const pa = pas.get(String(it.codigo).trim());
    if (!pa || !pa.ficha_id) continue;
    const m = garantir(pa.ficha_id);
    m.pedido += it.quantidade;
    const mk = m.marcas.get(pa.id) || { pa, pedido: 0, marcado: 0 };
    mk.pedido += it.quantidade; m.marcas.set(pa.id, mk);
  }
  for (const m of porMassa.values()) {
    const ms = of.massas.get(m.ficha_id);
    if (ms) for (const [paId, q] of ms.marcadas) {
      const pa = (d.produtos || []).find((x) => x.id === paId);
      const mk = m.marcas.get(paId) || { pa: pa || { id: paId, nome: 'Marca', codigo: '' }, pedido: 0, marcado: 0 };
      mk.marcado += q; m.marcas.set(paId, mk);
    }
    let precisaLivre = 0; let sobraMarcada = 0;
    for (const mk of m.marcas.values()) { mk.precisaLivre = Math.max(0, mk.pedido - mk.marcado); mk.sobra = Math.max(0, mk.marcado - mk.pedido); precisaLivre += mk.precisaLivre; sobraMarcada += mk.sobra; }
    m.precisaLivre = precisaLivre; m.sobraMarcada = sobraMarcada;
    m.saldoLivre = m.livre - precisaLivre;           // > 0 sobra sem marca; < 0 falta
    m.falta = Math.max(0, -m.saldoLivre);
    m.marcasLista = [...m.marcas.values()].sort((a, b) => b.pedido - a.pedido || b.marcado - a.marcado);
  }
  const fatura = resultado.filter((p) => p.situacao === 'fatura' || p.situacao === 'fatura_np');
  return {
    pedidos: resultado, massas: [...porMassa.values()].sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR')), naoParam: [...naoParam.values()].sort((a, b) => b.pacotes - a.pacotes),
    resumo: {
      fatura: fatura.length, valorFatura: fatura.reduce((s, p) => s + p.valor, 0),
      parcial: resultado.filter((p) => p.situacao === 'parcial').length, nao: resultado.filter((p) => p.situacao === 'nao' || p.situacao === 'so_np').length,
      total: resultado.length, valorTotal: resultado.reduce((s, p) => s + p.valor, 0),
    },
  };
}
