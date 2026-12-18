// ROTEIRO ÚNICO do treinamento da requisição de embalagem: o mesmo passo a passo gera
//   - os PRINTS dos manuais em PDF (modo "manual": fotos em alta, com números vermelhos de onde clicar), e
//   - o VÍDEO de treinamento (modo "video": grava a tela, com legenda, cursor e voz sintética em cada passo).
// Casos (pedido do dono, 17/12/2026):
//   1) pede 20 kg de bobina, vão 20 kg;            2) pede 20 kg, a bobina inteira tem 21 kg: vão 21 kg (não se abre bobina);
//   3) pede 200 caixas, na contagem há 198: o PCP recebe 198 com o motivo, e as 2 caixas voltam para o almoxarifado
//      ("Diferença não recebida" → Receber → voltam ao estoque). O comprador vê o antes e o depois.
//   O almoxarifado SEPARA e depois ENVIA (caso 1 e 3) e SEPARA E ENVIA DE UMA VEZ (caso 2). O PCP recebe pelo celular.
// Roda no MODO DEMONSTRAÇÃO (usuários de exemplo: juliano = PCP, carlos = almoxarifado, ivan = comprador).
// uso: node requisicao-roteiro.cjs <pasta-de-saída> <url do index.html em modo demo> [manual|video]
// Normalmente chamado por gerar_manuais.sh (monta o site, o servidor, as funções _q/_uid e a página celular.html).
// No modo video precisa das variáveis PIPER_PY (python com piper-tts) e PIPER_VOZ (arquivo .onnx da voz).
const { chromium } = require('playwright');
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');
const readline = require('readline');

const SAIDA = path.resolve(process.argv[2] || '');
const URL = process.argv[3];
const MODO = process.argv[4] || 'manual';
const VIDEO = MODO === 'video';
if (!process.argv[2] || !URL) { console.error('uso: node requisicao-roteiro.cjs <saída> <url do index.html> [manual|video]'); process.exit(1); }
const BASE = URL.replace(/index\.html.*$/, '');
const FOTOS = path.join(SAIDA, 'fotos');
const BRUTO = path.join(SAIDA, 'video-bruto');
fs.mkdirSync(VIDEO ? BRUTO : FOTOS, { recursive: true });
const erros = [];
const esperar = (ms) => new Promise((r) => setTimeout(r, ms));

// ---------------- voz sintética (só no vídeo) ----------------
let voz = null; const filaVoz = [];
function iniciarVoz() {
  const py = process.env.PIPER_PY; const modelo = process.env.PIPER_VOZ;
  if (!py || !modelo) throw new Error('Modo video: defina PIPER_PY e PIPER_VOZ.');
  voz = spawn(py, [path.join(__dirname, '..', 'videos', 'fala.py'), modelo, process.env.VOZ_VELOCIDADE || '1.0'], { stdio: ['pipe', 'pipe', 'inherit'] });
  const rl = readline.createInterface({ input: voz.stdout });
  return new Promise((ok) => { rl.on('line', (l) => { if (l === 'pronto') return ok(); const f = filaVoz.shift(); if (f) f(JSON.parse(l).d); }); });
}
// o que a voz fala: "kg" vira "quilos", "nº" vira "número" (a legenda continua curta)
const paraFala = (t) => t.replace(/(\d)\s*kg\b/g, '$1 quilos').replace(/\bkg\b/g, 'quilos').replace(/nº\s*/g, 'número ').replace(/→/g, ', ');
let nVoz = 0;
function falar(texto) {
  nVoz += 1; const arq = path.join(BRUTO, `fala-${String(nVoz).padStart(3, '0')}.wav`);
  return new Promise((ok) => { filaVoz.push((d) => ok({ arq, d })); voz.stdin.write(JSON.stringify({ t: paraFala(texto), o: arq }) + '\n'); });
}

// ---------------- marcas do vídeo (tempo de cada fala, cortes, cenas) ----------------
let T0 = 0; const agora = () => (Date.now() - T0) / 1000;
const marcas = { passos: [], cortes: [], cenas: [], cartoes: {} };
let cenaAtual = null;

// ---------------- página ----------------
let page; let browser; let ctx;
const ehCelular = () => page.url().includes('celular.html');
const app = () => (ehCelular() ? page.frameLocator('#app') : page);

// recursos visuais do vídeo: legenda, cursor, cartão de cena (injetados em toda página; só na janela principal)
const VISUAL = `(() => {
  const css = '.faixa-demo{display:none!important}';
  const st = () => { const s = document.createElement('style'); s.textContent = css; (document.head || document.documentElement).appendChild(s); };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', st); else st();
  if (window.top !== window || !${VIDEO}) return;
  const montar = () => {
    if (document.getElementById('v-leg')) return;
    const s = document.createElement('style');
    s.textContent = '#v-leg{position:fixed;left:50%;bottom:18px;transform:translateX(-50%);max-width:1120px;width:max-content;background:rgba(15,20,25,.88);color:#fff;font:600 23px/1.35 system-ui,Segoe UI,Arial;padding:12px 22px;border-radius:12px;z-index:2147483646;text-align:center;box-shadow:0 4px 18px #0007;opacity:0;transition:opacity .25s;pointer-events:none}'
      + '#v-leg.lado{left:700px;bottom:110px;transform:none;width:520px;max-width:520px;text-align:left;font-size:22px}'
      + '#v-leg.on{opacity:1}#v-cur{position:fixed;left:-50px;top:-50px;width:26px;height:26px;z-index:2147483647;pointer-events:none;transition:left .55s ease,top .55s ease}'
      + '#v-cur svg{filter:drop-shadow(0 2px 3px #0008)}.v-clique{position:fixed;width:46px;height:46px;margin:-23px 0 0 -23px;border-radius:50%;border:4px solid #E5484D;z-index:2147483646;pointer-events:none;animation:vck .6s ease-out forwards}'
      + '@keyframes vck{from{transform:scale(.3);opacity:1}to{transform:scale(1.4);opacity:0}}'
      + '#v-card{position:fixed;inset:0;z-index:2147483645;display:flex;flex-direction:column;align-items:center;justify-content:center;background:linear-gradient(135deg,#0b5d4b,#123c34);color:#fff;font-family:system-ui,Segoe UI,Arial;opacity:0;transition:opacity .5s;pointer-events:none;text-align:center;padding:40px}'
      + '#v-card.on{opacity:1}#v-card small{font-size:22px;letter-spacing:2px;text-transform:uppercase;opacity:.85}#v-card b{font-size:54px;margin:14px 0 10px}#v-card span{font-size:27px;max-width:900px;opacity:.95}';
    document.head.appendChild(s);
    const leg = document.createElement('div'); leg.id = 'v-leg'; document.body.appendChild(leg);
    const cur = document.createElement('div'); cur.id = 'v-cur';
    cur.innerHTML = '<svg width="26" height="26" viewBox="0 0 24 24"><path d="M3 2l7 19 2.6-7.4L20 11z" fill="#fff" stroke="#111" stroke-width="1.6" stroke-linejoin="round"/></svg>';
    document.body.appendChild(cur);
    const card = document.createElement('div'); card.id = 'v-card'; document.body.appendChild(card);
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', montar); else montar();
  window.__leg = (t) => { montar(); const l = document.getElementById('v-leg'); if (!t) { l.classList.remove('on'); return; } l.textContent = t; l.classList.toggle('lado', !!document.querySelector('iframe#app')); l.classList.add('on'); };
  window.__cur = (x, y, clique) => { montar(); const c = document.getElementById('v-cur'); c.style.left = x + 'px'; c.style.top = y + 'px';
    if (clique) { const k = document.createElement('div'); k.className = 'v-clique'; k.style.left = x + 'px'; k.style.top = y + 'px'; document.body.appendChild(k); setTimeout(() => k.remove(), 700); } };
  window.__card = (a, b, c) => { montar(); const e = document.getElementById('v-card'); if (!b) { e.classList.remove('on'); return; }
    e.innerHTML = ''; [['small', a], ['b', b], ['span', c]].forEach(([t, x]) => { if (x) { const el = document.createElement(t); el.textContent = x; e.appendChild(el); } }); e.classList.add('on'); };
})();`;

async function legenda(t) { if (VIDEO) await page.evaluate((t) => window.__leg && window.__leg(t), t).catch(() => {}); }
async function cartao(a, b, c) { if (VIDEO) await page.evaluate(([a, b, c]) => window.__card && window.__card(a, b, c), [a, b, c]).catch(() => {}); }

// Um passo do vídeo: mostra a legenda, fala e faz a ação AO MESMO TEMPO; segue quando os dois terminarem.
async function diga(texto, acao) {
  if (!VIDEO) { if (acao) await acao(); return; }
  const f = await falar(texto);
  await legenda(texto);
  const t = agora(); const ini = Date.now();
  marcas.passos.push({ t, arq: f.arq, d: f.d, leg: texto, cena: cenaAtual });
  if (acao) await acao();
  const resta = f.d * 1000 + 450 - (Date.now() - ini);
  if (resta > 0) await esperar(resta);
}

async function moverCursor(loc, clique) {
  if (!VIDEO) return;
  await loc.first().scrollIntoViewIfNeeded().catch(() => {});
  const b = await loc.first().boundingBox(); if (!b) return;
  const x = b.x + Math.min(b.width / 2, 60); const y = b.y + b.height / 2;
  await page.evaluate(([x, y]) => window.__cur(x, y, false), [x, y]); await esperar(650);
  if (clique) { await page.evaluate(([x, y]) => window.__cur(x, y, true), [x, y]); await esperar(250); }
}
async function clicar(loc) { await moverCursor(loc, true); await loc.first().click(); await esperar(VIDEO ? 700 : 500); }
async function digitar(loc, txt) {
  await moverCursor(loc, true); await loc.first().click();
  if (VIDEO) { await loc.first().fill(''); await loc.first().pressSequentially(txt, { delay: 110 }); } else await loc.first().fill(txt);
  await esperar(400);
}
async function apontar(loc) { await moverCursor(loc, false); }

// ---------------- marcações e fotos (só nos manuais) ----------------
async function limpar() {
  const fr = [page.mainFrame(), ...page.frames()];
  for (const f of fr) await f.evaluate(() => { document.querySelectorAll('.mk-badge').forEach((b) => b.remove()); document.querySelectorAll('[data-mk]').forEach((e) => { e.style.outline = ''; e.style.outlineOffset = ''; e.removeAttribute('data-mk'); }); }).catch(() => {});
}
async function marcar(loc, n) {
  await loc.first().scrollIntoViewIfNeeded().catch(() => {});
  const b = await loc.first().boundingBox();
  await loc.first().evaluate((el) => { el.setAttribute('data-mk', '1'); el.style.outline = '4px solid #E5484D'; el.style.outlineOffset = '3px'; });
  if (!b) return;
  await page.evaluate(([x, y, n]) => {
    const d = document.createElement('div'); d.className = 'mk-badge'; d.textContent = n;
    Object.assign(d.style, { position: 'fixed', left: Math.max(2, x - 18) + 'px', top: Math.max(2, y - 18) + 'px', width: '32px', height: '32px', borderRadius: '50%',
      background: '#E5484D', color: '#fff', font: '700 18px system-ui', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: 2147483647, boxShadow: '0 1px 4px #0006' });
    document.body.appendChild(d);
  }, [b.x, b.y, String(n)]);
}
let k = 0;
async function foto(nome, marcacoes = []) {
  if (VIDEO) return;
  for (const [loc, n] of marcacoes) { if (await loc.count()) await marcar(loc, n); }
  await esperar(300);
  k += 1; await page.screenshot({ path: `${FOTOS}/${String(k).padStart(2, '0')}-${nome}.png`, ...(ehCelular() ? { clip: { x: 200, y: 0, width: 880, height: 800 } } : {}) }); console.log('foto', nome); await limpar();
}

// ---------------- troca de usuário / cenas ----------------
async function pronto() {
  if (ehCelular()) await page.frameLocator('#app').locator('.topo').waitFor({ timeout: 120000 });
  else await page.waitForSelector('.topo', { timeout: 120000 });
  await esperar(1800);
}
async function entrar(login, rota, celular = false) {
  const c0 = VIDEO ? agora() : 0;
  await page.evaluate(async (login) => { const d = await import('./js/demo.js'); localStorage.setItem('pss-estoque-demo-v2-sessao', await d._uid(login)); }, login);
  await page.goto(celular ? `${BASE}celular.html#${rota}` : `${URL}#${rota}`); await page.reload();
  await pronto();
  if (VIDEO) marcas.cortes.push([c0, agora()]);
}
async function cena(id, quem, titulo, texto, login, rota, celular = false) {
  if (VIDEO && cenaAtual) marcas.cenas[marcas.cenas.length - 1].fim = agora();
  if (login) await entrar(login, rota, celular);
  cenaAtual = id; if (VIDEO) marcas.cenas.push({ id, ini: agora(), fim: null });
  if (VIDEO && titulo) { await cartao(quem, titulo, ''); await diga(texto); await cartao(); await esperar(500); }
}
async function ir(rota) {
  if (ehCelular()) await page.frameLocator('#app').locator('body').evaluate((_, r) => { location.hash = r; }, rota);
  else await page.evaluate((r) => { location.hash = r; }, rota);
  await esperar(1500);
}
const aba = (nome) => app().locator('[role=tab], .aba, .abas button').filter({ hasText: nome }).first();
const modal = () => app().locator('.modal').last();
const menu = (nome) => page.locator('nav a, nav button, aside a, aside button').filter({ hasText: nome });

// ---------------- dados do treinamento (só na cópia de demonstração) ----------------
const PROD_BOB = 'Bobina saco pão de forma'; const PROD_CX = 'Caixa de papelão para pão';
async function prepararDados() {
  await page.evaluate(async ([bob, cx]) => {
    const d = await import('./js/demo.js');
    const q = (l, s) => d._q(l, s);
    await q(null, "update requisicoes set situacao='cancelada' where situacao in ('pendente','parcial')");
    await q(null, "update transferencias set situacao='cancelada' where situacao in ('separada','enviada')");
    const ex = await q(null, "select count(*)::int n from produtos where codigo in ('EMB101','EMB102')");
    if (ex[0].n) return;
    await q('ivan', `select public.salvar_produto(jsonb_build_object('codigo','EMB101','descricao','${bob}','categoria','embalagem','grupo','Bobina','unidade_estoque','kg','unidade_compra','kg','peso_embalagem_g',12,'estoque_minimo',150))`);
    await q('ivan', `select public.salvar_produto(jsonb_build_object('codigo','EMB102','descricao','${cx}','categoria','embalagem','grupo','Caixa','unidade_estoque','un','unidade_compra','un','estoque_minimo',400))`);
    await q(null, "update produtos set baixa_requisicao = true, controla_estoque = true, ativo = true where codigo in ('EMB101','EMB102')");
    await q('carlos', "select public._movimentar(id, 'entrada_manual', 300, 16.8, jsonb_build_object('local_id', public._local_tipo('almoxarifado'))) from produtos where codigo = 'EMB101'");
    await q('carlos', "select public._movimentar(id, 'entrada_manual', 1000, 1.25, jsonb_build_object('local_id', public._local_tipo('almoxarifado'))) from produtos where codigo = 'EMB102'");
    // a entrada inicial fica 20 dias atrás (vira o "saldo no início" do Kardex); só na cópia de demonstração
    await q(null, 'alter table movimentos disable trigger user');
    await q(null, "update movimentos set data_hora = now() - interval '20 days' where produto_id in (select id from produtos where codigo in ('EMB101','EMB102'))");
    await q(null, 'alter table movimentos enable trigger user');
  }, [PROD_BOB, PROD_CX]);
}

// cartões de abertura dos vídeos (imagem + fala), montados depois pelo montar_video.py
async function cartoesDeAbertura() {
  const lista = {
    completo: ['Treinamento', 'Requisição de embalagem', 'PCP pede · almoxarifado separa e envia · PCP recebe · comprador acompanha',
      'Treinamento do Artas: requisição de embalagem. Neste vídeo, o Juliano, do PCP, pede as embalagens. O Carlos, do almoxarifado, separa e envia. O Juliano recebe, e o Ivan, o comprador, acompanha o estoque.'],
    juliano: ['Treinamento · PCP', 'Requisição de embalagem', 'Como pedir as embalagens e receber o que chegou',
      'Treinamento do Artas para o PCP: como pedir embalagem ao almoxarifado e como receber o que chegou, inclusive quando chega diferente.'],
    carlos: ['Treinamento · Almoxarifado', 'Requisição de embalagem', 'Como separar, enviar e receber a diferença de volta',
      'Treinamento do Artas para o almoxarifado: como atender a requisição do PCP, separando e enviando, e como receber de volta o que não chegou.'],
    ivan: ['Treinamento · Comprador', 'Requisição de embalagem', 'Onde ver o estoque e as movimentações',
      'Treinamento do Artas para o comprador: onde ver quanto tinha no estoque, quanto tem agora e cada movimentação das embalagens.'],
    fim: ['Artas Indústria', 'Fim do treinamento', 'Dúvidas: fale com a controladoria.', 'Fim do treinamento. Em caso de dúvida, fale com a controladoria.'],
  };
  const p = await ctx.newPage();
  await p.setViewportSize({ width: 1280, height: 800 });
  for (const [id, [a, b, c, fala]] of Object.entries(lista)) {
    await p.setContent(`<html><body style="margin:0"><div style="width:1280px;height:800px;display:flex;flex-direction:column;align-items:center;justify-content:center;background:linear-gradient(135deg,#0b5d4b,#123c34);color:#fff;font-family:system-ui,Segoe UI,Arial;text-align:center">
      <small style="font-size:24px;letter-spacing:2px;text-transform:uppercase;opacity:.85">${a}</small><b style="font-size:60px;margin:16px 0 12px">${b}</b><span style="font-size:28px;max-width:950px">${c}</span>
      <span style="position:absolute;bottom:34px;font-size:20px;opacity:.75">Artas Indústria</span></div></body></html>`);
    const png = path.join(BRUTO, `cartao-${id}.png`); await p.screenshot({ path: png });
    const f = await falar(fala); marcas.cartoes[id] = { png, arq: f.arq, d: f.d, leg: fala };
  }
  await p.close();
}

(async () => {
  browser = await chromium.launch();
  ctx = await browser.newContext({ viewport: { width: 1280, height: 800 }, deviceScaleFactor: VIDEO ? 1 : 2, timezoneId: 'America/Sao_Paulo', locale: 'pt-BR',
    ...(VIDEO ? { recordVideo: { dir: BRUTO, size: { width: 1280, height: 800 } } } : {}) });
  await ctx.addInitScript(VISUAL);
  if (VIDEO) await iniciarVoz();
  page = await ctx.newPage(); T0 = Date.now();
  page.on('pageerror', (e) => erros.push(e.message));
  page.on('console', (m) => { if (m.type() === 'error') erros.push('console: ' + m.text()); });
  await page.goto(URL); await page.waitForSelector('.login, .topo', { timeout: 120000 });
  await prepararDados();

  // ================= CENA J1: o PCP pede (bobina em kg + caixas em unidade) =================
  await cena('J1', 'Juliano · PCP', 'Pedir a embalagem', 'Primeiro, o Juliano, do PCP, pede as embalagens ao almoxarifado.', 'juliano', 'inicio');
  await diga('Esta é a tela do Juliano. Para pedir embalagem, ele abre o menu Requisições e consumo.', async () => {
    await foto('pcp-menu', [[menu('Requisições e consumo'), 1]]);
    await clicar(menu('Requisições e consumo')); await esperar(800);
  });
  await diga('Ele clica em Nova requisição.', async () => {
    await foto('pcp-nova', [[app().getByRole('button', { name: 'Nova requisição' }), 2]]);
    await clicar(app().getByRole('button', { name: 'Nova requisição' }));
  });
  await diga('No produto, digita parte do nome e clica no produto certo. A lista mostra quanto tem no almoxarifado.', async () => {
    await digitar(modal().locator('.escolher input').first(), 'bobina saco'); await esperar(500);
    await foto('pcp-escolhe-produto', [[modal().locator('.escolher input').first(), 3], [modal().locator('.escolher-item').first(), 4]]);
    await clicar(modal().locator('.escolher-item').first());
  });
  await diga('Esta bobina é controlada em quilos. O Juliano pede 20 kg.', async () => {
    await digitar(modal().locator('.qtd-un input').first(), '20');
  });
  await diga('Para pedir mais um produto na mesma requisição, clica em mais Item e escolhe a caixa de papelão, que é contada em unidades.', async () => {
    await clicar(modal().getByRole('button', { name: '+ Item' }));
    await digitar(modal().locator('.escolher input').nth(1), 'papelão para'); await esperar(400);
    await clicar(modal().locator('.escolher-item').first());
  });
  await diga('Pede 200 caixas.', async () => {
    await digitar(modal().locator('.linha-item').nth(1).locator('.qtd-un input').first(), '200');
  });
  await diga('Confere: quem atende é o Almoxarifado, e a entrega é no PCP. Então clica em Enviar requisição.', async () => {
    await apontar(modal().locator('select').nth(0)); await apontar(modal().locator('select').nth(1));
    await foto('pcp-quantidade-enviar', [[modal().locator('select').nth(0), 1], [modal().locator('select').nth(1), 2],
      [modal().locator('.qtd-un input').first(), 5], [modal().locator('.linha-item').nth(1).locator('.qtd-un input').first(), 5],
      [modal().getByRole('button', { name: 'Enviar requisição' }), 6]]);
    await clicar(modal().getByRole('button', { name: 'Enviar requisição' })); await esperar(1500);
  });
  await diga('A requisição aparece em Pedidas em aberto. Cada produto mostra o que foi pedido e o que já foi enviado. Por enquanto, está aguardando o almoxarifado.', async () => {
    await clicar(aba('Pedidas em aberto')); await esperar(600);
    await apontar(app().locator('.req-item').first());
    await foto('pcp-pedida-em-aberto', [[app().locator('.transf-cartao').first(), 7]]);
  });

  // ================= CENA C1: o almoxarifado SEPARA (e envia depois) =================
  await cena('C1', 'Carlos · Almoxarifado', 'Separar e enviar depois', 'Agora é a vez do Carlos, do almoxarifado.', 'carlos', 'inicio');
  await diga('No Início, o Carlos vê o aviso: Requisições para atender. Ele clica no aviso.', async () => {
    const av = app().getByText('Requisições para atender');
    await foto('almox-inicio', [[av, 1]]);
    await clicar(av); await esperar(800);
    if (!(await app().getByRole('button', { name: 'Separar e enviar' }).count())) await ir('requisicoes');
  });
  await diga('Na aba A atender, ele vê o que o Juliano pediu: 20 kg de bobina e 200 caixas, e quanto tem no estoque. Clica em Separar e enviar.', async () => {
    await apontar(app().locator('.req-item').first()); await apontar(app().locator('.req-item').nth(1));
    await foto('almox-a-atender', [[app().locator('.transf-cartao').first(), 1], [app().getByRole('button', { name: 'Separar e enviar' }), 2]]);
    await clicar(app().getByRole('button', { name: 'Separar e enviar' }));
  });
  await diga('As quantidades já vêm preenchidas com o que foi pedido. Embaixo de cada uma, o sistema escreve o que vai ser enviado, para conferir.', async () => {
    await apontar(modal().locator('.conf-entendido').first()); await apontar(modal().locator('.conf-entendido').nth(1));
  });
  await diga('Neste caso, o Carlos vai separar agora e enviar depois. Ele desmarca Já sair agora, e o botão muda para Separar.', async () => {
    await clicar(modal().locator('label.check.destaque input'));
    await foto('almox-so-separar', [[modal().locator('.conf-entrada input').first(), 1], [modal().locator('.conf-entrada input').nth(1), 2],
      [modal().locator('label.check.destaque'), 3], [modal().getByRole('button', { name: 'Separar', exact: true }), 4]]);
  });
  await diga('Clica em Separar. O material fica reservado no almoxarifado, esperando a hora de sair.', async () => {
    await clicar(modal().getByRole('button', { name: 'Separar', exact: true })); await esperar(1500);
  });

  // ================= CENA C2: o almoxarifado ENVIA o que separou =================
  await cena('C2');
  await diga('Quando o material for sair, o Carlos abre Transferências, na aba Separadas.', async () => {
    await clicar(menu('Transferências')); await esperar(800);
    await clicar(aba('Separadas')); await esperar(600);
  });
  await diga('Confere o que vai, e clica em Enviar. Agora o material está a caminho do PCP.', async () => {
    await foto('almox-separadas-enviar', [[aba('Separadas'), 1], [app().locator('.transf-cartao').first(), 2], [app().getByRole('button', { name: 'Enviar' }).first(), 3]]);
    await clicar(app().getByRole('button', { name: 'Enviar' }).first()); await esperar(1500);
  });

  // ================= CENA J2: o PCP faz outra requisição (bobina 20 kg) =================
  await cena('J2', 'Juliano · PCP', 'Outra requisição', 'O Juliano precisa de mais bobina e faz outra requisição.', 'juliano', 'requisicoes');
  await diga('Ele pede mais 20 kg da mesma bobina, e clica em Enviar requisição.', async () => {
    await clicar(app().getByRole('button', { name: 'Nova requisição' }));
    await digitar(modal().locator('.escolher input').first(), 'bobina saco'); await esperar(400);
    await clicar(modal().locator('.escolher-item').first());
    await digitar(modal().locator('.qtd-un input').first(), '20');
    await clicar(modal().getByRole('button', { name: 'Enviar requisição' })); await esperar(1500);
  });

  // ================= CENA C3: o almoxarifado SEPARA E ENVIA DE UMA VEZ, com 21 kg =================
  await cena('C3', 'Carlos · Almoxarifado', 'Separar e enviar de uma vez', 'O Carlos vai atender a nova requisição.', 'carlos', 'requisicoes');
  await diga('A bobina não é padronizada. A que está no estoque tem 21 kg, e não dá para abrir a bobina. Então vai a bobina inteira.', async () => {
    await apontar(app().locator('.req-item').first());
    await clicar(app().getByRole('button', { name: 'Separar e enviar' }));
  });
  await diga('Ele troca a quantidade para 21. Mandar mais do que foi pedido é normal nas bobinas: o sistema não reclama. Só pergunta se for mais do que tem no estoque.', async () => {
    await digitar(modal().locator('.conf-entrada input').first(), '21');
    await apontar(modal().locator('.conf-entendido').first());
  });
  await diga('Desta vez, deixa marcado Já sair agora, e clica em Separar e enviar. Separa e envia de uma vez.', async () => {
    await apontar(modal().locator('label.check.destaque'));
    await foto('almox-21kg-separar-enviar', [[modal().locator('.conf-entrada input').first(), 1], [modal().locator('label.check.destaque'), 2],
      [modal().getByRole('button', { name: 'Separar e enviar' }), 3]]);
    await clicar(modal().getByRole('button', { name: 'Separar e enviar' })); await esperar(1500);
  });

  // ================= CENA J3: o PCP recebe pelo celular, contando na frente de quem entregou =================
  await cena('J3', 'Juliano · PCP', 'Receber pelo celular', 'O material chegou ao PCP. Quem entrega não deixa as caixas no chão: entrega na mão do Juliano, e os dois contam juntos.', 'juliano', 'inicio', true);
  await diga('O Juliano confere pelo celular, na frente de quem entregou. No Início, ele toca em Receber transferências.', async () => {
    const av = app().getByText('Receber transferências');
    await foto('pcp-celular-inicio', [[av, 1]]);
    await clicar(av); await esperar(1000);
    if (!(await app().getByRole('button', { name: 'Receber', exact: true }).count())) await ir('transferencias');
  });
  const cartaoCx = () => app().locator('.transf-cartao').filter({ hasText: PROD_CX }).first();
  await diga('Primeiro, a entrega com a bobina e as caixas. Ele toca em Receber.', async () => {
    await foto('pcp-celular-a-receber', [[cartaoCx().getByRole('button', { name: 'Receber', exact: true }), 1]]);
    await clicar(cartaoCx().getByRole('button', { name: 'Receber', exact: true }));
  });
  const itemCx = () => modal().locator('.conf-item').filter({ hasText: PROD_CX });
  await diga('A bobina chegou certa: 20 kg. Mas as caixas, contando juntos, deram 198. Faltaram duas.', async () => {
    await apontar(modal().locator('.conf-item').filter({ hasText: PROD_BOB }));
    await apontar(itemCx());
  });
  await diga('Ele troca o número das caixas para 198. O sistema mostra a diferença de duas caixas, que volta para o almoxarifado.', async () => {
    await digitar(itemCx().locator('.conf-entrada input').first(), '198');
    await apontar(itemCx().locator('.conf-dif'));
  });
  await diga('Quando chega diferente, a observação é obrigatória. Ele escreve o que aconteceu, e toca em Receber com diferença.', async () => {
    await digitar(modal().locator('.campo input.entrada, label input.entrada').last(), 'Faltaram 2 caixas na contagem');
    await foto('pcp-celular-receber-198', [[itemCx().locator('.conf-entrada input').first(), 1], [modal().locator('.campo input.entrada, label input.entrada').last(), 2],
      [modal().getByRole('button', { name: 'Receber com diferença' }), 3]]);
    await clicar(modal().getByRole('button', { name: 'Receber com diferença' })); await esperar(1500);
  });
  await diga('Agora, a bobina de 21 kg. Chegou igual ao que foi enviado, então é só tocar em Receber, e depois em Receber tudo.', async () => {
    await clicar(app().getByRole('button', { name: 'Receber', exact: true }).first());
    await foto('pcp-celular-receber-tudo', [[modal().getByRole('button', { name: /Receber tudo/ }), 1]]);
    await clicar(modal().getByRole('button', { name: /Receber tudo/ })); await esperar(1500);
  });
  await diga('As duas requisições ficam atendidas. No Histórico das requisições, fica guardado o que foi pedido, o que foi enviado e o que foi recebido.', async () => {
    await ir('requisicoes'); await clicar(aba('Histórico')); await esperar(1200);
    await foto('pcp-celular-historico', [[aba('Histórico'), 1]]);
  });

  // ================= CENA C4: as 2 caixas voltam para o almoxarifado =================
  await cena('C4', 'Carlos · Almoxarifado', 'Receber a diferença', 'As duas caixas que faltaram voltam para o Carlos.', 'carlos', 'inicio');
  await diga('No Início do Carlos aparece Receber transferências. Ele clica no aviso.', async () => {
    const av = app().getByText('Receber transferências');
    await foto('almox-inicio-diferenca', [[av, 1]]);
    await clicar(av); await esperar(1000);
    if (!(await app().locator('.s-diferenca').count())) await ir('transferencias');
  });
  await diga('O cartão laranja diz: Diferença não recebida. O PCP recebeu menos do que foi enviado: duas caixas, com o motivo que o Juliano escreveu.', async () => {
    await apontar(app().locator('.s-diferenca .dif-texto')); await apontar(app().locator('.s-diferenca .dif-motivo'));
    await foto('almox-diferenca', [[app().locator('.s-diferenca'), 1], [app().locator('.s-diferenca').getByRole('button', { name: 'Receber' }), 2]]);
  });
  await diga('O Carlos clica em Receber. A janela confirma que ele está ciente, e que as duas caixas voltam para o estoque do almoxarifado.', async () => {
    await clicar(app().locator('.s-diferenca').getByRole('button', { name: 'Receber' }));
    await foto('almox-diferenca-confirmar', [[modal().getByRole('button', { name: 'Receber', exact: true }), 1]]);
  });
  await diga('Ele clica em Receber. Pronto: as duas caixas voltaram para o estoque. Se a contagem do estoque estiver errada, o acerto é feito depois, pelo inventário.', async () => {
    await clicar(modal().getByRole('button', { name: 'Receber', exact: true })); await esperar(1500);
  });

  // ================= CENA I1: o comprador vê o antes e o depois =================
  await cena('I1', 'Ivan · Comprador', 'Acompanhar o estoque', 'Agora, o Ivan, o comprador, vai ver o que aconteceu com o estoque.', 'ivan', 'estoque-local');
  const busca = () => app().locator('input[type=search]').first();
  await diga('Em Estoque por local, ele abre o Detalhado por produto e local, e busca as caixas. Tem 802 no almoxarifado e 198 no PCP.', async () => {
    await clicar(aba('Detalhado por produto e local')); await esperar(800);
    await digitar(busca(), 'papelão para'); await esperar(900);
    await apontar(app().locator('tr').filter({ hasText: PROD_CX }).first());
    await foto('comprador-estoque-por-local-caixa', [[aba('Detalhado por produto e local'), 1], [busca(), 2], [app().locator('tr').filter({ hasText: PROD_CX }).first(), 3]]);
  });
  await diga('As caixas que foram para o PCP continuam contando como estoque da empresa, até o PCP dar baixa no consumo.');
  await diga('A bobina: saíram 20 kg e depois 21 kg para o PCP. Ficaram 259 kg no almoxarifado e 41 kg no PCP.', async () => {
    await digitar(busca(), 'bobina saco'); await esperar(900);
    await apontar(app().locator('tr').filter({ hasText: PROD_BOB }).first());
    await foto('comprador-estoque-por-local-bobina', [[app().locator('tr').filter({ hasText: PROD_BOB }).first(), 1]]);
  });
  await diga('Para ver cada movimentação, ele abre o Kardex, escolhe o produto e o local.', async () => {
    await clicar(menu('Kardex')); await esperar(1000);
    await digitar(app().locator('.filtro-escolher input').first(), 'papelão para'); await esperar(500);
    await clicar(app().locator('.escolher-item').first()); await esperar(1200);
    const sel = app().locator('select[aria-label^="Local"]');
    const val = await sel.locator('option').filter({ hasText: 'Almoxarifado' }).first().getAttribute('value');
    await moverCursor(sel, true); await sel.selectOption(val); await esperar(1500);
  });
  await diga('Os cartões mostram: no início, o almoxarifado tinha 1000 caixas. No fim, tem 802.', async () => {
    await apontar(app().locator('.cartoes .cartao').first()); await apontar(app().locator('.cartoes .cartao').last());
    await foto('comprador-kardex', [[app().locator('.filtro-escolher input'), 1], [app().locator('select[aria-label^="Local"]'), 2],
      [app().locator('.cartoes .cartao').first(), 3], [app().locator('.cartoes .cartao').last(), 4]]);
  });
  await diga('E cada linha mostra o que aconteceu, quem fez, quando, e o saldo depois: saíram 200 caixas para o PCP, e voltaram 2.', async () => {
    await apontar(app().locator('table tbody tr').first()); await apontar(app().locator('table tbody tr').last());
  });
  await diga('Em Posição de estoque, ele vê o saldo total da empresa, o consumo e quando precisa comprar de novo.', async () => {
    await clicar(menu('Posição de estoque')); await esperar(1000);
    await digitar(busca(), 'papelão para'); await esperar(900);
    await foto('comprador-posicao', [[busca(), 1], [app().locator('tr').filter({ hasText: PROD_CX }).locator('td').nth(1), 2]]);
  });
  if (VIDEO) marcas.cenas[marcas.cenas.length - 1].fim = agora();
  await legenda('');

  // só no manual: a tela da baixa de consumo do PCP (preenche, mas não grava, para não mudar os números acima)
  if (!VIDEO) {
    await entrar('juliano', 'requisicoes');
    await clicar(aba('Consumo no setor')); await esperar(800);
    const item = app().locator('.consumo-item').filter({ hasText: PROD_CX });
    await digitar(item.locator('.passo input'), '50');
    await foto('pcp-consumo', [[aba('Consumo no setor'), 1], [item.locator('.passo input'), 2], [app().getByRole('button', { name: 'Baixar consumo' }), 3]]);
  }

  if (VIDEO) {
    const vid = page.video(); await page.close();
    await cartoesDeAbertura();
    marcas.video = await vid.path();
    marcas.curtos = { juliano: ['J1', 'J2', 'J3'], carlos: ['C1', 'C2', 'C3', 'C4'], ivan: ['I1'] };
    fs.writeFileSync(path.join(BRUTO, 'marcas.json'), JSON.stringify(marcas, null, 1));
    voz.stdin.end();
  }
  console.log('ERROS:', erros.length ? erros.join('\n') : 'nenhum');
  await ctx.close(); await browser.close();
})().catch((e) => { console.error('FALHOU', e); process.exit(1); });
