// =====================================================================
// Artas · TESTE DE RECONSTRUÇÃO DO ZERO (passo obrigatório do backup, ver CLAUDE.md › BACKUP)
// Uso: node ferramentas/reconstruir_e_comparar.cjs <pasta do backup descompactado> <pasta de saída> [arquivo-da-senha]
// 1) Sobe o site/ do zip num servidor local e monta o banco SÓ com o que está no zip (banco completo + dados), dentro
//    do navegador (PGlite, modo demonstração com o banco restaurado no lugar do banco de exemplo).
// 2) Entra como o usuário `conferencia` e lê as telas principais (título, cartões, contagens, linhas).
// 3) Se receber o arquivo com a senha do usuário `conferencia` (fica SÓ no rascunho do Claude, nunca no repositório),
//    entra no site OFICIAL com ele e compara tela a tela. Sem o arquivo, só mostra o reconstruído.
// Grava as imagens de Pedidos pendentes (reconstruído e oficial) na pasta de saída. Sai com 1 se alguma tela diferir.
// Requer o Playwright (já instalado no ambiente do Claude Code).
// =====================================================================
const { chromium } = require('playwright');
const fs = require('fs'); const http = require('http'); const path = require('path');
const [B, SAIDA, ARQ_SENHA] = process.argv.slice(2);
if (!B || !SAIDA) { console.error('Uso: node ferramentas/reconstruir_e_comparar.cjs <pasta do backup> <pasta de saída> [arquivo-da-senha]'); process.exit(2); }
const SITE = path.join(B, 'site'); const OFICIAL = 'https://ipalamoni.github.io/pss-estoque/';
const TELAS = ['fat-pendentes', 'painel', 'produtos', 'fichas', 'fornecedores', 'frota', 'estoque', 'cadastros-producao', 'movimentos', 'auditoria'];
const PRELUDIO = `create role anon nologin; create role authenticated nologin; create role service_role nologin;
create schema auth; create schema extensions;
create table auth.users (instance_id uuid, id uuid primary key default gen_random_uuid(), aud text, role text, email text, encrypted_password text,
  email_confirmed_at timestamptz, raw_app_meta_data jsonb, raw_user_meta_data jsonb, created_at timestamptz default now(), updated_at timestamptz,
  confirmation_token text, recovery_token text, email_change_token_new text, email_change text);
create table auth.identities (id uuid primary key default gen_random_uuid(), provider_id text, user_id uuid references auth.users(id), identity_data jsonb, provider text, created_at timestamptz, updated_at timestamptz);
create function extensions.gen_salt(text) returns text language sql as $$ select md5(random()::text) $$;
create function extensions.crypt(text, text) returns text language sql as $$ select md5($2 || $1) $$;
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select '{}'::jsonb $$;
grant usage on schema public to anon, authenticated, service_role;
create publication supabase_realtime;
`;
const TIPOS = { '.html': 'text/html', '.js': 'application/javascript', '.mjs': 'application/javascript', '.css': 'text/css', '.json': 'application/json',
  '.svg': 'image/svg+xml', '.png': 'image/png', '.wasm': 'application/wasm', '.data': 'application/octet-stream', '.sql': 'text/plain', '.webmanifest': 'application/manifest+json' };
const servidor = http.createServer((req, res) => {
  let p = decodeURIComponent(req.url.split('?')[0]); if (p.endsWith('/')) p += 'index.html';
  const f = path.join(SITE, path.normalize(p).replace(/^(\.\.[/\\])+/, ''));
  if (!f.startsWith(SITE) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'Content-Type': TIPOS[path.extname(f)] || 'application/octet-stream' }); fs.createReadStream(f).pipe(res);
});
async function ler(p, t) {
  await p.evaluate((x) => { location.hash = '#' + x; window.scrollTo(0, 0); }, t); await p.waitForTimeout(3500);
  return p.evaluate(() => { const m = document.querySelector('main');
    return { titulo: m.querySelector('h1')?.textContent || '', cartoes: [...m.querySelectorAll('.cartao-valor, .kpi b')].map((e) => e.textContent.trim()).join(' | '),
      contagem: [...m.querySelectorAll('.nota')].map((e) => e.textContent.trim()).filter((x) => /^\d[\d.]* /.test(x)).join(' | '),
      linhas: m.querySelectorAll('.tabela tbody tr').length }; });
}
(async () => {
  fs.mkdirSync(SAIDA, { recursive: true });
  await new Promise((ok) => servidor.listen(0, ok)); const LOCAL = `http://localhost:${servidor.address().port}/`;
  const banco = PRELUDIO + fs.readFileSync(path.join(SITE, 'banco/00-instalar-banco-completo.sql'), 'utf8') + '\n' + fs.readFileSync(path.join(B, 'DADOS_PRIVADOS/restaurar-dados.sql'), 'utf8');
  const b = await chromium.launch(); let falhou = false;
  const c1 = await b.newContext({ viewport: { width: 1280, height: 900 }, locale: 'pt-BR' });
  await c1.route('**/config.js*', (r) => r.fulfill({ contentType: 'application/javascript', body: fs.readFileSync(path.join(SITE, 'config.js'), 'utf8').replace("MODO: 'supabase'", "MODO: 'demo'") }));
  await c1.route('**/js/demo/banco-demo.sql*', (r) => r.fulfill({ contentType: 'text/plain', body: banco }));
  const p1 = await c1.newPage(); const e1 = []; p1.on('pageerror', (e) => e1.push(e.message));
  await p1.goto(LOCAL, { waitUntil: 'networkidle' }); await p1.waitForSelector('.login-demo', { timeout: 180000 });
  const usuarios = await p1.locator('.login button.btn-sec').count();
  await p1.locator('.login button.btn-sec').filter({ hasText: 'Conferência' }).first().click(); await p1.waitForTimeout(6000);
  const rec = {}; for (const t of TELAS) rec[t] = await ler(p1, t);
  await p1.evaluate(() => { location.hash = '#fat-pendentes'; }); await p1.waitForTimeout(3000); await p1.screenshot({ path: path.join(SAIDA, 'reconstruido.png') });
  console.log('RECONSTRUÍDO: versão', await p1.evaluate(() => window.VERSAO_APP), '| usuários no login:', usuarios, '| erros:', e1.length ? e1.slice(0, 3) : 'nenhum');
  if (e1.length) falhou = true;
  if (ARQ_SENHA && fs.existsSync(ARQ_SENHA)) {
    const c2 = await b.newContext({ viewport: { width: 1280, height: 900 }, locale: 'pt-BR' }); const p2 = await c2.newPage();
    await p2.goto(OFICIAL, { waitUntil: 'networkidle' });
    await p2.fill('input[autocomplete=username]', 'conferencia'); await p2.fill('input[autocomplete=current-password]', fs.readFileSync(ARQ_SENHA, 'utf8').trim());
    await p2.click('button.btn-pri.btn-bloco'); await p2.waitForTimeout(7000);
    console.log('OFICIAL: versão', await p2.evaluate(() => window.VERSAO_APP));
    for (const t of TELAS) { const o = await ler(p2, t); const a = rec[t]; const ig = JSON.stringify(a) === JSON.stringify(o); if (!ig) falhou = true;
      console.log(ig ? 'IGUAL    ' : 'DIFERENTE', t, '|', a.titulo, '|', a.contagem || a.cartoes.slice(0, 60), '| linhas', a.linhas, ig ? '' : `\n          oficial: ${o.contagem || o.cartoes.slice(0, 60)} | linhas ${o.linhas}`); }
    await p2.evaluate(() => { location.hash = '#fat-pendentes'; }); await p2.waitForTimeout(3000); await p2.screenshot({ path: path.join(SAIDA, 'oficial.png') });
  } else {
    for (const t of TELAS) console.log('(sem comparação)', t, '|', rec[t].titulo, '|', rec[t].contagem || rec[t].cartoes.slice(0, 60), '| linhas', rec[t].linhas);
  }
  await b.close(); servidor.close();
  console.log(falhou ? 'RESULTADO: DIFERENÇAS (confira: dado novo cadastrado depois do backup? gere de novo)' : 'RESULTADO: RECONSTRUÇÃO OK');
  process.exit(falhou ? 1 : 0);
})();
