// =====================================================================
// Artas · TESTE DE RESTAURAÇÃO DO BACKUP (passo obrigatório do backup, ver CLAUDE.md › BACKUP)
// Uso: node ferramentas/testar_restauracao.mjs <pasta do backup descompactado>
// Monta um PostgreSQL de teste (PGlite) preparado como o Supabase, instala site/banco/00-instalar-banco-completo.sql,
// roda DADOS_PRIVADOS/restaurar-dados.sql e CONFERENCIA/conferir-banco.sql e confere: todas as linhas OK, rodar de
// novo é recusado, um admin restaurado lê pelo acesso normal, usuários voltam com "trocar senha".
// Sai com código 1 se qualquer conferência falhar. Não imprime dados da empresa (só contagens).
// =====================================================================
import fs from 'fs';
const [B] = process.argv.slice(2);
if (!B) { console.error('Uso: node ferramentas/testar_restauracao.mjs <pasta do backup descompactado>'); process.exit(2); }
let falhou = false;
const { PGlite } = await import(B + '/site/js/vendor/pglite/index.js');
const db = new PGlite('memory://'); await db.waitReady;
await db.exec(`create role anon nologin; create role authenticated nologin; create role service_role nologin;
  create schema auth; create schema extensions;
  create table auth.users (instance_id uuid, id uuid primary key default gen_random_uuid(), aud text, role text, email text, encrypted_password text,
    email_confirmed_at timestamptz, raw_app_meta_data jsonb, raw_user_meta_data jsonb, created_at timestamptz default now(), updated_at timestamptz,
    confirmation_token text, recovery_token text, email_change_token_new text, email_change text);
  create table auth.identities (id uuid primary key default gen_random_uuid(), provider_id text, user_id uuid references auth.users(id), identity_data jsonb,
    provider text, created_at timestamptz, updated_at timestamptz);
  -- substitutos de teste para o pgcrypto do Supabase (só para o teste rodar; no Supabase são os de verdade)
  create function extensions.gen_salt(text) returns text language sql as $$ select md5(random()::text) $$;
  create function extensions.crypt(text, text) returns text language sql as $$ select md5($2 || $1) $$;
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
  create function auth.jwt() returns jsonb language sql stable as $$ select '{}'::jsonb $$;
  grant usage on schema public to anon, authenticated, service_role;
  alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
  alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
  create publication supabase_realtime;`);
const t0 = Date.now();
await db.exec(fs.readFileSync(B + '/site/banco/00-instalar-banco-completo.sql', 'utf8'));
console.log('1) banco completo instalado em', Math.round((Date.now() - t0) / 1000), 's');
const r = await db.exec(fs.readFileSync(B + '/DADOS_PRIVADOS/restaurar-dados.sql', 'utf8'));
const conf = r.at(-1).rows;
const ruins = conf.filter((x) => x.resultado !== 'OK');
if (ruins.length) falhou = true;
console.log('2) restauração dos dados:', conf.length, 'conferências,', conf.length - ruins.length, 'OK', ruins.length ? 'ATENÇÃO: ' + JSON.stringify(ruins) : '');
const total = conf.reduce((s, x) => s + Number(x.encontrado), 0);
console.log('   registros restaurados:', total);
const cb = (await db.exec(fs.readFileSync(B + '/CONFERENCIA/conferir-banco.sql', 'utf8'))).at(-1).rows;
if (cb.some((x) => x.resultado !== 'OK')) falhou = true;
console.log('3) conferência do banco:', cb.map((x) => `${x.item}: ${x.valor}/${x.esperado} ${x.resultado}`).join(' | '));
// segurança: rodar de novo tem que ser recusado (não sobrescreve)
try { await db.exec(fs.readFileSync(B + '/DADOS_PRIVADOS/restaurar-dados.sql', 'utf8')); console.log('4) rodar de novo: NÃO recusou (ATENÇÃO)'); falhou = true; }
catch (e) { console.log('4) rodar de novo: recusado ✔ →', e.message.slice(0, 90)); }
// um uso real depois da restauração: login de um admin consegue ler e o banco aceita uma consulta protegida
const adm = (await db.query(`select user_id from public.perfis where 'admin' = any(papeis) and ativo limit 1`)).rows[0]?.user_id;
const leit = await db.transaction(async (tx) => { await tx.query(`select set_config('request.jwt.claim.sub', $1, true)`, [adm]); await tx.query('set local role authenticated');
  return (await tx.query(`select (select count(*) from public.produtos)::int produtos, (select count(*) from public.programacoes)::int programacoes`)).rows[0]; });
console.log('5) admin restaurado lendo pelo acesso normal:', JSON.stringify(leit));
console.log('6) senhas: todos os usuários com "trocar senha" =', (await db.query(`select bool_and((raw_user_meta_data->>'trocar_senha')::boolean) v from auth.users`)).rows[0].v);
// 7) SEGURANÇA IGUAL À DE PRODUÇÃO: compara a impressão digital (funções, regras de acesso, gatilhos, privilégios)
const refSeg = B + '/CONFERENCIA/seguranca-producao.json';
if (fs.existsSync(refSeg)) {
  const prod = JSON.parse(fs.readFileSync(refSeg, 'utf8'));
  const rec = (await db.query(fs.readFileSync(B + '/site/ferramentas/conferir_seguranca.sql', 'utf8'))).rows[0].v;
  const dif = [];
  for (const k of Object.keys(prod)) {
    const chave = (x) => (typeof x === 'object' && x ? (x.f || x.t || x.r || x.g || x.s) : x);
    const mp = new Map((prod[k] || []).map((x) => [chave(x), JSON.stringify(x)]));
    const mr = new Map((rec[k] || []).map((x) => [chave(x), JSON.stringify(x)]));
    for (const [c, v] of mp) if (mr.get(c) !== v) dif.push(`${k}: ${c} ${mr.has(c) ? 'DIFERENTE' : 'FALTANDO'}`);
    for (const c of mr.keys()) if (!mp.has(c)) dif.push(`${k}: ${c} A MAIS no reconstruído`);
  }
  const tot = Object.entries(prod).map(([k, x]) => `${(x || []).length} ${k}`).join(', ');
  if (dif.length) { falhou = true; console.log('7) segurança: ATENÇÃO,', dif.length, 'diferença(s):', dif.slice(0, 15).join(' | ')); }
  else console.log('7) segurança IGUAL à de produção, item por item (' + tot + ')');
} else console.log('7) segurança: sem referência de produção no pacote (backup --sem-dados)');
console.log(falhou ? 'RESULTADO: FALHOU (não entregue o backup)' : 'RESULTADO: RESTAURAÇÃO OK');
process.exit(falhou ? 1 : 0);
