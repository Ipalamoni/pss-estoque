// Monta os 3 manuais da requisição de embalagem (PCP, almoxarifado, comprador) em PDF a partir dos prints
// do roteiro (requisicao-roteiro.cjs em modo manual). Cada passo aponta a foto pelo NOME (o número vermelho do texto = o do print).
// uso: node requisicao-pdf.cjs <pasta> ["Nome do PCP,Nome do almoxarifado,Nome do comprador"]
// (os nomes das pessoas NÃO ficam no repositório: vêm pela linha de comando; sem nomes, o manual usa só a função)
const { chromium } = require('playwright');
const fs = require('fs');
const D = process.argv[2];
if (!D) { console.error('uso: node requisicao-pdf.cjs <pasta> ["Nome PCP,Nome almox,Nome comprador"]'); process.exit(1); }
const [N1, N2, N3] = String(process.argv[3] || '').split(',').map((x) => x.trim());
const com = (papel, nome) => (nome ? `${papel} (${nome})` : papel);
const arqNome = (nome) => (nome ? '-' + nome.normalize('NFD').replace(/[^A-Za-z0-9]/g, '') : '');
const FOTOS = fs.readdirSync(`${D}/fotos`);
const F = (nome) => {
  const f = FOTOS.find((x) => x.replace(/^\d+-/, '').replace(/\.png$/, '') === nome);
  if (!f) throw new Error('Foto não encontrada: ' + nome);
  return 'data:image/png;base64,' + fs.readFileSync(`${D}/fotos/${f}`).toString('base64');
};
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const fmt = (s) => esc(s).replace(/\*\*(.+?)\*\*/g, '<b>$1</b>');

const AVISO = 'Os prints são do modo de demonstração (dados de exemplo). No sistema de vocês, os produtos, nomes e números serão os reais. Os números vermelhos nos prints mostram onde clicar, na ordem.';

const MANUAIS = [
  {
    arq: `Manual-1-PCP${arqNome(N1)}-pedir-receber-consumir.pdf`,
    titulo: `Embalagem por requisição · Parte 1: ${com('PCP', N1)}`,
    sub: 'Pedir a embalagem ao almoxarifado, receber (conferindo na frente de quem entregou) e dar baixa no que foi usado.',
    passos: [
      { sec: 'A) Pedir a embalagem' },
      { t: 'Entre no Artas com o seu usuário. No menu da esquerda, em **ESTOQUE**, clique em **Requisições e consumo** (1). Atalho: no Início, o botão **Pedir material (requisição)** leva para o mesmo lugar.', f: 'pcp-menu' },
      { t: 'Clique em **+ Nova requisição** (2).', f: 'pcp-nova' },
      { t: 'No campo do produto, digite uma parte do nome (3) e clique no produto certo na lista (4). A lista mostra o código, o nome e quanto tem no almoxarifado.', f: 'pcp-escolhe-produto' },
      { t: 'Confira **Quem atende: Almoxarifado** (1) e **Entregar em: PCP** (2). Digite a **quantidade** (5): bobina (controlada em quilo) → em **kg**, por exemplo 20; caixa (controlada em unidade) → em **unidades**, por exemplo 200. Para pedir outro produto na mesma requisição, clique em **+ Item**. Clique em **Enviar requisição** (6).', f: 'pcp-quantidade-enviar' },
      { t: 'A requisição aparece em **Pedidas em aberto** (7). Cada produto mostra o **Pedido** e o **Enviado** (laranja: nada enviado ainda; azul: enviado em parte; verde: enviado tudo). **Cancelar:** só quem fez a requisição (ou o administrador) cancela, e só enquanto o almoxarifado ainda não separou nem enviou.', f: 'pcp-pedida-em-aberto' },
      { sec: 'B) Receber: contar na frente de quem entregou (pode ser pelo celular)' },
      { t: 'Quem entrega (o almoxarifado ou outra pessoa) não deixa o material no chão: entrega na sua mão e vocês **contam juntos**. Abra o Artas no celular. No Início, toque em **Receber transferências** (1).', f: 'pcp-celular-inicio' },
      { t: 'Na aba **A receber**, toque em **Receber** (1) na entrega que chegou.', f: 'pcp-celular-a-receber' },
      { t: '**Chegou diferente?** No exemplo, foram enviadas 200 caixas e, contando juntos, deram 198. Troque o número para o que chegou (1): o sistema mostra a diferença, que **volta para o almoxarifado**. Escreva o que aconteceu na observação (2), que é obrigatória quando há diferença (ex.: "Faltaram 2 caixas na contagem"), e toque em **Receber com diferença** (3).', f: 'pcp-celular-receber-198' },
      { t: '**Chegou igual?** É só tocar em **Receber tudo** (1). Bobina: o almoxarifado pode mandar um pouco mais ou um pouco menos do que foi pedido (pediu 20 kg, veio a bobina inteira de 21 kg). Isso é normal: receba o que chegou.', f: 'pcp-celular-receber-tudo' },
      { t: 'A requisição fica **atendida**. Na aba **Histórico** (1) fica guardado o que foi **pedido**, o que foi **enviado** e o que foi **recebido** (e o que não chegou e voltou ao estoque).', f: 'pcp-celular-historico' },
      { sec: 'C) Dar baixa no que foi usado (consumo)' },
      { t: 'Em **Requisições e consumo**, abra a aba **Consumo no setor** (1). Em cada embalagem usada, digite **quanto foi usado** (2) e clique em **Baixar consumo** (3).', f: 'pcp-consumo' },
      { t: '**Importante:** dê baixa sempre que usar (o ideal é no fim de cada turno). É esse lançamento que mostra ao comprador quanto se consome e quando comprar de novo. Sem a baixa, o sistema acha que nada foi usado. Correção do consumo: até 1 hora depois; depois disso, o acerto é pelo inventário.' },
    ],
  },
  {
    arq: `Manual-2-Almoxarifado${arqNome(N2)}-atender-requisicao.pdf`,
    titulo: `Embalagem por requisição · Parte 2: ${com('Almoxarifado', N2)}`,
    sub: 'Atender a requisição do PCP (separar e enviar depois, ou de uma vez) e receber de volta o que não chegou.',
    passos: [
      { sec: 'A) Separar agora e enviar depois' },
      { t: 'Entre no Artas com o seu usuário. Quando o PCP pedir embalagem, aparece no Início o aviso **Requisições para atender** (1). Clique nele (ou vá no menu **ESTOQUE › Requisições e consumo**).', f: 'almox-inicio' },
      { t: 'Na aba **A atender**, veja o pedido (1): o que foi pedido, quanto, quem pediu e quanto tem no estoque. Clique em **Separar e enviar** (2).', f: 'almox-a-atender' },
      { t: 'As quantidades **separadas** (1)(2) já vêm com o que foi pedido. Embaixo, o sistema escreve o que **vai enviar**, para conferir. Para só separar agora, **desmarque Já sair agora** (3): o botão muda para **Separar** (4). O material fica reservado no Almoxarifado, esperando a hora de sair.', f: 'almox-so-separar' },
      { t: 'Na hora de sair: menu **Transferências**, aba **Separadas** (1). Confira a entrega (2) e clique em **Enviar** (3). Agora está a caminho do PCP. Antes de enviar, se precisar, **Cancelar separação** devolve o material ao disponível.', f: 'almox-separadas-enviar' },
      { sec: 'B) Separar e enviar de uma vez' },
      { t: 'Abra a requisição e clique em **Separar e enviar**. Bobina não é padronizada: se pediram 20 kg e a bobina inteira tem 21 kg, **mande a bobina inteira** e troque o número para **21** (1). Mandar mais do que foi pedido é normal. Deixe marcado **Já sair agora** (2) e clique em **Separar e enviar** (3).', f: 'almox-21kg-separar-enviar' },
      { t: '**Aviso "Confira antes de enviar":** aparece só se você digitar **mais do que tem no estoque** (por exemplo, um erro de digitação: 6200 no lugar de 6,2). Confira: se contou certo, clique em **Sim, contei certo** (o acerto do estoque é feito depois, pelo inventário); se errou, **Voltar e corrigir**.' },
      { t: '**Entregar:** leve o material até o PCP e **conte junto com quem recebe**, na frente dele (ele confere pelo celular). Quem atende **não cancela** a requisição: só quem pediu (ou o administrador). Se não puder atender, a requisição fica em aberto.' },
      { sec: 'C) Receber de volta o que não chegou (diferença)' },
      { t: 'Se o PCP recebeu menos do que foi enviado, aparece no seu Início **Receber transferências** (1).', f: 'almox-inicio-diferenca' },
      { t: 'Em **Transferências › A receber**, o cartão laranja **Diferença não recebida** (1) mostra o que não chegou e o **motivo** escrito por quem recebeu. Clique em **Receber** (2).', f: 'almox-diferenca' },
      { t: 'A janela confirma que você está **ciente** e que a quantidade **volta para o estoque do Almoxarifado**. Clique em **Receber** (1). Se o estoque estiver errado, o acerto é feito depois, pelo inventário.', f: 'almox-diferenca-confirmar' },
    ],
  },
  {
    arq: `Manual-3-Comprador${arqNome(N3)}-acompanhar-estoque.pdf`,
    titulo: `Embalagem por requisição · Parte 3: ${com('Comprador', N3)}`,
    sub: 'Ver quanto tinha no estoque, quanto tem agora, onde está e cada movimentação das embalagens.',
    passos: [
      { t: 'Menu **ESTOQUE › Estoque por local**, aba **Detalhado por produto e local** (1). Busque o produto (2): a linha do produto (3) mostra o **total da empresa** e, embaixo, quanto está em cada local. No exemplo: 1.000 caixas no total, 802 no Almoxarifado e 198 no PCP. A embalagem que foi para o PCP **continua contando como estoque** até o PCP dar baixa no consumo.', f: 'comprador-estoque-por-local-caixa' },
      { t: 'O mesmo para a bobina (1): saíram 20 kg e depois 21 kg para o PCP. Ficaram 259 kg no Almoxarifado e 41 kg no PCP; o total continua 300 kg.', f: 'comprador-estoque-por-local-bobina' },
      { t: 'Menu **COMPRAS › Kardex (movimentações)**: escolha o produto (1) e o local (2). Os cartões mostram quanto tinha **no início** (3) e quanto tem **no fim** (4), com as entradas e saídas no meio. Cada linha mostra o que aconteceu, quando, quem fez e o saldo depois: saíram 200 caixas para o PCP e voltaram 2 (a diferença que não chegou). Sem escolher o local, o Kardex mostra a empresa toda.', f: 'comprador-kardex' },
      { t: 'Menu **COMPRAS › Posição de estoque**: busque o produto (1) e veja o **saldo** total (2). Rolando a tabela para a direita: consumo por dia, semana e mês, cobertura, mínimo, sugestão de compra e situação (OK, Comprar, Crítico, Zerado).', f: 'comprador-posicao' },
      { t: 'Menu **COMPRAS › Painel do comprador**: o que vai faltar, o que está abaixo do mínimo e o que já está a caminho. O consumo só aparece quando o PCP dá baixa no **Consumo no setor**: se o consumo de uma embalagem parecer baixo demais, confirme com o PCP se as baixas estão sendo feitas.' },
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
    let n = 0; let titulo = '';   // o título da seção vai junto do 1º passo dela (nunca sozinho no fim da página)
    const corpo = m.passos.map((x) => {
      if (x.sec) { titulo = `<h2>${esc(x.sec)}</h2>`; return ''; }
      const h = titulo; titulo = '';
      return `<div class="passo">${h}<p><span class="n">${++n}</span>${fmt(x.t)}</p>${x.f ? `<img src="${F(x.f)}">` : ''}</div>`;
    }).join('');
    await p.setContent(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><style>${CSS}</style></head><body>
      <h1>${esc(m.titulo)}</h1><p class="sub">${esc(m.sub)}</p><div class="aviso">${esc(AVISO)}</div>${corpo}
      <p class="rodape">Artas Indústria · manual de uso · ${new Date().toLocaleDateString('pt-BR')}</p></body></html>`, { waitUntil: 'load' });
    await p.pdf({ path: `${D}/${m.arq}`, format: 'A4', printBackground: true });
    console.log('pdf', m.arq);
  }
  await b.close();
})();
