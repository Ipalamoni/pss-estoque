// Monta os 3 manuais da requisição de embalagem (PCP, almoxarifado, comprador) em PDF a partir dos prints.
// uso: node requisicao-pdf.cjs <pasta> ["Nome do PCP,Nome do almoxarifado,Nome do comprador"]
// (os nomes das pessoas NÃO ficam no repositório: vêm pela linha de comando; sem nomes, o manual usa só a função)
const { chromium } = require('playwright');
const fs = require('fs');
const D = process.argv[2];
if (!D) { console.error('uso: node requisicao-pdf.cjs <pasta> ["Nome PCP,Nome almox,Nome comprador"]'); process.exit(1); }
const [N1, N2, N3] = String(process.argv[3] || '').split(',').map((x) => x.trim());
const com = (papel, nome) => (nome ? `${papel} (${nome})` : papel);
const arqNome = (nome) => (nome ? '-' + nome.normalize('NFD').replace(/[^A-Za-z0-9]/g, '') : '');
const F = (n) => {
  const f = fs.readdirSync(`${D}/fotos`).find((x) => x.startsWith(String(n).padStart(2, '0') + '-'));
  return 'data:image/png;base64,' + fs.readFileSync(`${D}/fotos/${f}`).toString('base64');
};
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const fmt = (s) => esc(s).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>');

const AVISO = 'Os prints são do modo de demonstração (dados de exemplo). No sistema de vocês, os produtos, nomes e números serão os reais. Os números vermelhos nos prints mostram onde clicar, na ordem.';

const MANUAIS = [
  {
    arq: `Manual-1-PCP${arqNome(N1)}-pedir-receber-consumir.pdf`,
    titulo: `Embalagem por requisição · Parte 1: ${com('PCP', N1)}`,
    sub: 'Pedir a embalagem ao almoxarifado, receber e dar baixa no que foi usado.',
    passos: [
      { sec: 'A) Pedir a embalagem' },
      { t: 'Entre no Artas com o seu usuário. No menu da esquerda, em **ESTOQUE**, clique em **Requisições e consumo** (1). Atalho: no Início, o botão **Pedir material (requisição)** leva para o mesmo lugar.', f: 1 },
      { t: 'Clique em **+ Nova requisição** (2).', f: 2 },
      { t: 'No campo do produto, digite uma parte do nome (ex.: "bobina pão") (3) e clique no produto certo na lista (4). A lista mostra o código, o nome e quanto tem no almoxarifado.', f: 3 },
      { t: 'Confira **Quem atende: Almoxarifado** (1) e **Entregar em: PCP** (2). Digite a **quantidade** (5): embalagem em quilo → em **kg**; embalagem em unidade → em **unidades**. Para pedir outra embalagem na mesma requisição, clique em **+ Item**. Se quiser, escreva uma observação (ex.: "para a produção de amanhã"). Clique em **Enviar requisição** (6).', f: 4 },
      { t: 'Pronto: a requisição aparece na aba **Pedidas em aberto** (7), com a barra de quanto já foi atendido. Agora é a vez do almoxarifado separar e enviar.', f: 5 },
      { sec: 'B) Receber o que o almoxarifado mandou' },
      { t: 'Quando o almoxarifado enviar, aparece no seu Início o cartão laranja **Receber transferências** (1). Clique nele (ou vá no menu **Transferências**).', f: 10 },
      { t: 'Na aba **A receber**, clique em **Receber** (1).', f: 11 },
      { t: 'Confira o que chegou (2). Chegou igual → clique em **Receber tudo** (3). Chegou diferente → corrija o número para o que chegou e escreva o que aconteceu na observação: o botão muda para **Receber com diferença** e a diferença volta para o almoxarifado.', f: 12 },
      { sec: 'C) Dar baixa no que foi usado (consumo)' },
      { t: 'Volte em **Requisições e consumo** e abra a aba **Consumo no setor** (1). Em cada embalagem que foi usada, escolha **kg** (2) (ou unidade), digite **quanto foi usado** (3) e clique em **Baixar consumo** (4).', f: 13 },
      { t: '**Importante:** dê baixa sempre que usar (o ideal é no fim de cada turno). É esse lançamento que mostra ao comprador quanto se consome por dia, por semana e por mês, e quando comprar de novo. Sem a baixa, o sistema acha que nada foi usado.', f: 14 },
    ],
  },
  {
    arq: `Manual-2-Almoxarifado${arqNome(N2)}-atender-requisicao.pdf`,
    titulo: `Embalagem por requisição · Parte 2: ${com('Almoxarifado', N2)}`,
    sub: 'Atender a requisição do PCP: separar e enviar a embalagem.',
    passos: [
      { t: 'Entre no Artas com o seu usuário. Quando o PCP pedir embalagem, aparece no Início o cartão laranja **Requisições para atender** (1). Clique nele (ou vá no menu **ESTOQUE › Requisições e consumo**).', f: 6 },
      { t: 'Na aba **A atender**, veja o pedido (1): o que foi pedido, quanto e quem pediu. Clique em **Separar e enviar** (2).', f: 7 },
      { t: 'Confira a quantidade **separada** (3): já vem preenchida com o que foi pedido; se mandar menos, troque o número (pode mandar parte agora e o resto depois). Nas embalagens que contam bobinas, informe também **quantas bobinas** (4). Deixe marcado **Já sair agora** (5) e clique em **Separar e enviar** (6).', f: 8 },
      { t: 'Pronto: a embalagem sai do Almoxarifado e fica "a caminho" até o PCP receber. Se a requisição foi atendida só em parte, ela continua em **A atender** com o que falta. Se não for mandar o resto, use **Encerrar o que falta** e escreva o motivo.', f: 9 },
    ],
  },
  {
    arq: `Manual-3-Comprador${arqNome(N3)}-acompanhar-estoque.pdf`,
    titulo: `Embalagem por requisição · Parte 3: ${com('Comprador', N3)}`,
    sub: 'Acompanhar o estoque, o consumo e as movimentações das embalagens.',
    passos: [
      { t: 'Menu **COMPRAS › Posição de estoque**. Digite o nome na busca (1). O **saldo** (2) é o total da empresa: soma o que está no Almoxarifado e no PCP. A embalagem que foi para o PCP continua contando como estoque até o PCP dar baixa no consumo.', f: 15 },
      { t: 'Role a tabela para a direita: **consumo por dia, semana e mês** (3), **cobertura** (para quantos dias o estoque dá), **mínimo definido** (4) e **mínimo calculado**, **sugestão de compra** e a **situação** (5): OK, Comprar, Crítico, Zerado. O mínimo começa pelo que foi informado na planilha; com 30 dias de uso, o sistema passa a usar o calculado pelo consumo real.', f: 16 },
      { t: 'Menu **ESTOQUE › Estoque por local**: quanto tem em cada local (Almoxarifado, PCP...).', f: 17 },
      { t: 'Menu **COMPRAS › Kardex (movimentações)**: escolha o produto (1) e veja cada lançamento (entradas, transferências e consumos), quem fez, quando e o saldo depois de cada um. Os cartões do topo resumem o período.', f: 18 },
      { t: 'Menu **COMPRAS › Painel do comprador**: o que vai faltar, o que está abaixo do mínimo e o que já está a caminho. O bloco **Embalagem** e a lista **Precisa de ação** mostram o que comprar primeiro.', f: 19 },
    ],
  },
];

const CSS = `@page{size:A4;margin:14mm 12mm}body{font-family:system-ui,Segoe UI,Arial,sans-serif;color:#1f2a2a;font-size:12.5pt;line-height:1.45}
h1{font-size:19pt;margin:0 0 4px;color:#0b5d4b}p.sub{margin:0 0 8px;font-size:12.5pt;color:#444}.aviso{background:#fff6e5;border:1px solid #f0c46b;border-radius:8px;padding:8px 12px;font-size:10.5pt;margin:0 0 14px}
.passo{break-inside:avoid;margin:0 0 16px}.passo .n{display:inline-flex;width:28px;height:28px;border-radius:50%;background:#0b5d4b;color:#fff;font-weight:700;align-items:center;justify-content:center;margin-right:8px;vertical-align:middle}
.passo p{margin:0 0 6px}img{width:100%;border:1px solid #ccd;border-radius:6px}h2{font-size:14.5pt;color:#0b5d4b;margin:18px 0 8px;border-bottom:2px solid #0b5d4b;padding-bottom:3px}
.rodape{font-size:9.5pt;color:#777;margin-top:10px}`;

(async () => {
  const b = await chromium.launch(); const p = await b.newPage();
  for (const m of MANUAIS) {
    let n = 0;
    const corpo = m.passos.map((x) => x.sec ? `<h2>${esc(x.sec)}</h2>`
      : `<div class="passo"><p><span class="n">${++n}</span>${fmt(x.t)}</p>${x.f ? `<img src="${F(x.f)}">` : ''}</div>`).join('');
    await p.setContent(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><style>${CSS}</style></head><body>
      <h1>${esc(m.titulo)}</h1><p class="sub">${esc(m.sub)}</p><div class="aviso">${esc(AVISO)}</div>${corpo}
      <p class="rodape">Artas Indústria · manual de uso · ${new Date().toLocaleDateString('pt-BR')}</p></body></html>`, { waitUntil: 'load' });
    await p.pdf({ path: `${D}/${m.arq}`, format: 'A4', printBackground: true });
    console.log('pdf', m.arq);
  }
  await b.close();
})();
