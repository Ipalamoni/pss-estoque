// Prints do manual da requisição de embalagem: PCP pede → almoxarifado separa e envia → PCP recebe e dá baixa → comprador acompanha.
// Roda no MODO DEMONSTRAÇÃO (usuários de exemplo do banco-demo: juliano = engenharia/PCP, carlos = almoxarifado, ivan = comprador).
// uso: node requisicao-prints.cjs <pasta-das-fotos> <endereço do index.html do site em modo demo>
// Normalmente chamado por gerar_manuais.sh (que monta o site e o servidor). Precisa das funções _q/_uid no js/demo.js (o .sh acrescenta).
const { chromium } = require('playwright');
const SAIDA = process.argv[2];
const URL = process.argv[3];
if (!SAIDA || !URL) { console.error('uso: node requisicao-prints.cjs <pasta-das-fotos> <url do index.html>'); process.exit(1); }
const erros = [];
const esperar = (ms) => new Promise((r) => setTimeout(r, ms));

async function comoUsuario(page, login, rota) {
  await page.evaluate(async (login) => { const d = await import('./js/demo.js'); localStorage.setItem('pss-estoque-demo-v2-sessao', await d._uid(login)); }, login);
  await page.goto(URL + '#' + rota); await page.reload();
  await page.waitForSelector('.topo', { timeout: 120000 }); await esperar(2000);
  await page.addStyleTag({ content: '.faixa-demo{display:none!important}' }); await esperar(300);
}
async function ir(page, rota) { await page.evaluate((r) => { location.hash = r; }, rota); await esperar(1500); }
async function limpar(page) { await page.evaluate(() => { document.querySelectorAll('.mk-badge').forEach((b) => b.remove()); document.querySelectorAll('[data-mk]').forEach((e) => { e.style.outline = ''; e.style.outlineOffset = ''; e.removeAttribute('data-mk'); }); }); }
async function marcar(page, loc, n) {
  await loc.first().scrollIntoViewIfNeeded().catch(() => {});
  await loc.first().evaluate((el, n) => {
    el.setAttribute('data-mk', '1'); el.style.outline = '4px solid #E5484D'; el.style.outlineOffset = '3px';
    const r = el.getBoundingClientRect(); const b = document.createElement('div'); b.className = 'mk-badge'; b.textContent = n;
    Object.assign(b.style, { position: 'fixed', left: Math.max(2, r.left - 18) + 'px', top: Math.max(2, r.top - 18) + 'px', width: '32px', height: '32px', borderRadius: '50%',
      background: '#E5484D', color: '#fff', font: '700 18px system-ui', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: 99999, boxShadow: '0 1px 4px #0006' });
    document.body.appendChild(b);
  }, String(n));
}
let k = 0;
async function foto(page, nome) { k += 1; await page.screenshot({ path: `${SAIDA}/${String(k).padStart(2, '0')}-${nome}.png` }); console.log('foto', nome); await limpar(page); }

(async () => {
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 }, deviceScaleFactor: 2, timezoneId: 'America/Sao_Paulo', locale: 'pt-BR' });
  const page = await ctx.newPage();
  page.on('pageerror', (e) => erros.push(e.message));
  page.on('console', (m) => { if (m.type() === 'error') erros.push('console: ' + m.text()); });
  await page.goto(URL); await page.waitForSelector('.login, .topo', { timeout: 120000 });
  await page.evaluate(async () => { const d = await import('./js/demo.js'); await d._q(null, "update requisicoes set situacao='cancelada' where situacao in ('pendente','parcial')"); });

  // ---------------- PARTE 1: PCP PEDE ----------------
  await comoUsuario(page, 'juliano', 'inicio');
  await marcar(page, page.locator('nav a, nav button, aside a, aside button').filter({ hasText: 'Requisições e consumo' }), 1);
  await foto(page, 'pcp-menu');
  await ir(page, 'requisicoes');
  await marcar(page, page.getByRole('button', { name: 'Nova requisição' }), 2);
  await foto(page, 'pcp-nova');
  await page.getByRole('button', { name: 'Nova requisição' }).click(); await esperar(800);
  const modal = page.locator('.modal').last();
  await modal.locator('.escolher input').first().click(); await modal.locator('.escolher input').first().fill('bobina pão'); await esperar(500);
  await marcar(page, modal.locator('.escolher input'), 3);
  await marcar(page, modal.locator('.escolher-item').first(), 4);
  await foto(page, 'pcp-escolhe-produto');
  await modal.locator('.escolher-item').first().click(); await esperar(400);
  const qtd = modal.locator('.qtd-un input').first();
  await qtd.click(); await qtd.fill('50'); await esperar(300);
  await modal.getByRole('button', { name: '+ Item' }).click(); await esperar(400);
  await modal.locator('.escolher input').nth(1).click(); await modal.locator('.escolher input').nth(1).fill('caixa'); await esperar(400);
  await modal.locator('.escolher-item').first().click(); await esperar(400);
  const q2 = modal.locator('.linha-item').nth(1).locator('.qtd-un input').first();
  await q2.click(); await q2.fill('2'); await esperar(300);
  await marcar(page, modal.locator('select').nth(0), 1);
  await marcar(page, modal.locator('select').nth(1), 2);
  await marcar(page, qtd, 5);
  await marcar(page, q2, 5);
  await marcar(page, modal.getByRole('button', { name: 'Enviar requisição' }), 6);
  await foto(page, 'pcp-quantidade-enviar');
  await modal.getByRole('button', { name: 'Enviar requisição' }).click(); await esperar(2000);
  const abaMinhas = page.locator('[role=tab], .aba, .abas button').filter({ hasText: 'Pedidas em aberto' });
  await abaMinhas.first().click(); await esperar(800);
  await marcar(page, page.locator('.transf-cartao').first(), 7);
  await foto(page, 'pcp-pedida-em-aberto');

  // ---------------- PARTE 2: ALMOXARIFADO ATENDE ----------------
  await comoUsuario(page, 'carlos', 'inicio');
  await marcar(page, page.getByText('Requisições para atender'), 1);
  await foto(page, 'almox-inicio');
  await ir(page, 'requisicoes'); await esperar(500);
  await marcar(page, page.locator('.transf-cartao').first(), 1);
  await marcar(page, page.getByRole('button', { name: 'Separar e enviar' }), 2);
  await foto(page, 'almox-a-atender');
  await page.getByRole('button', { name: 'Separar e enviar' }).first().click(); await esperar(800);
  const m2 = page.locator('.modal').last();
  const ins = m2.locator('.conf-entrada input');
  if (await ins.count() > 1) { await ins.nth(1).click(); await ins.nth(1).fill('1'); }
  await esperar(300);
  await marcar(page, ins.nth(0), 3);
  if (await ins.count() > 1) await marcar(page, ins.nth(1), 4);
  await marcar(page, m2.locator('label.check.destaque'), 5);
  await marcar(page, m2.getByRole('button', { name: 'Separar e enviar' }), 6);
  await foto(page, 'almox-separar-enviar');
  await m2.getByRole('button', { name: 'Separar e enviar' }).click(); await esperar(2000);
  await foto(page, 'almox-depois');

  // ---------------- PARTE 1 (cont.): PCP RECEBE E DÁ BAIXA ----------------
  await comoUsuario(page, 'juliano', 'inicio');
  const chg = page.getByText('Receber transferências');
  if (await chg.count()) await marcar(page, chg, 1);
  await foto(page, 'pcp-inicio-chegando');
  await ir(page, 'transferencias'); await esperar(500);
  await marcar(page, page.getByRole('button', { name: 'Receber', exact: true }), 1);
  await foto(page, 'pcp-a-receber');
  await page.getByRole('button', { name: 'Receber', exact: true }).first().click(); await esperar(800);
  const m3 = page.locator('.modal').last();
  await marcar(page, m3.locator('.conf-entrada').first(), 2);
  await marcar(page, m3.getByRole('button', { name: /Receber tudo/ }), 3);
  await foto(page, 'pcp-receber-tudo');
  await m3.getByRole('button', { name: /Receber tudo/ }).click(); await esperar(2000);
  await ir(page, 'requisicoes'); await esperar(500);
  await page.locator('[role=tab], .aba, .abas button').filter({ hasText: 'Consumo no setor' }).first().click(); await esperar(800);
  const item = page.locator('.consumo-item').filter({ hasText: 'Bobina pão de forma' });
  const seg = item.locator('.seg button').filter({ hasText: /^kg$/ });
  if (await seg.count()) await seg.first().click();
  await item.locator('.passo input').fill('30'); await esperar(300);
  await marcar(page, page.locator('[role=tab], .aba, .abas button').filter({ hasText: 'Consumo no setor' }), 1);
  if (await seg.count()) await marcar(page, seg, 2);
  await marcar(page, item.locator('.passo input'), 3);
  await marcar(page, page.getByRole('button', { name: 'Baixar consumo' }), 4);
  await foto(page, 'pcp-consumo');
  await page.getByRole('button', { name: 'Baixar consumo' }).click(); await esperar(2000);
  await foto(page, 'pcp-consumo-feito');

  // ---------------- PARTE 3: COMPRADOR ACOMPANHA ----------------
  await page.setViewportSize({ width: 1920, height: 1000 });
  await comoUsuario(page, 'ivan', 'estoque');
  const busca = page.locator('input[type=search]').first();
  await busca.fill('bobina pão'); await esperar(800);
  await marcar(page, busca, 1);
  await marcar(page, page.locator('tr').filter({ hasText: 'Bobina pão de forma' }).locator('td').nth(1), 2);
  await foto(page, 'comprador-posicao');
  const rolou = await page.evaluate(() => { const els = [...document.querySelectorAll('*')].filter((e) => e.scrollWidth > e.clientWidth + 20 && e.querySelector('table')); const e = els[els.length - 1]; if (!e) return false; e.scrollLeft = e.scrollWidth; return true; });
  await esperar(500);
  const cab = page.locator('th').filter({ hasText: /^Situação/ });
  if (rolou && await cab.count()) { await marcar(page, page.locator('th').filter({ hasText: 'Consumo/semana' }), 3); await marcar(page, page.locator('th').filter({ hasText: 'Mín. definido' }), 4); await marcar(page, cab, 5); }
  await foto(page, 'comprador-posicao-direita');
  await ir(page, 'estoque-local'); await esperar(800);
  const b2 = page.locator('input[type=search]').first(); if (await b2.count()) { await b2.fill('bobina pão'); await esperar(800); await marcar(page, b2, 1); }
  await foto(page, 'comprador-estoque-por-local');
  await ir(page, 'movimentos'); await esperar(800);
  const pk = page.locator('.filtro-escolher input').first();
  await pk.click(); await pk.fill('bobina pão'); await esperar(500);
  await page.locator('.escolher-item').first().click(); await esperar(1500);
  await marcar(page, page.locator('.filtro-escolher input'), 1);
  await foto(page, 'comprador-kardex');
  await ir(page, 'painel-comprador'); await esperar(1500);
  await foto(page, 'comprador-painel-comprador');

  console.log('ERROS:', erros.length ? erros.join('\n') : 'nenhum');
  await browser.close();
})().catch((e) => { console.error('FALHOU', e); process.exit(1); });
