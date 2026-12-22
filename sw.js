// Service worker: deixa o app instalável e abre rápido.
// A CADA MUDANÇA DE TELA, AUMENTE O NÚMERO DA VERSÃO ABAIXO (ex.: v0.1.1).
const VERSAO = 'estoque-pss-v2.48.1';
// DESEMPENHO (v2.36): na instalação de cada versão, cada aparelho guarda SÓ O NÚCLEO (o que abre o login e o
// Início). Antes baixava tudo (~700 KB por versão, inclusive PDF/Excel no tablet do padeiro). As telas e as
// bibliotecas de PDF/Excel são guardadas quando a pessoa usa, ou adiantadas pelo app no tempo ocioso, e só as
// telas que ela pode abrir (precarregar, em app.js).
const ARQUIVOS = ['./', 'index.html', 'versao.js', 'config.js', 'manifest.json', 'css/app.css', 'js/tema.js',
  'js/app.js', 'js/api.js', 'js/calc.js', 'js/icones.js', 'js/marca.js', 'js/preferencias.js', 'js/producao-util.js', 'js/resumos.js',
  'js/telas/inicio.js', 'js/misturas.js', 'js/ui.js', 'js/util.js', 'js/vendor/preact-htm.js', 'js/vendor/supabase.js',
  'icons/icon-192.png', 'icons/favicon.svg', 'icons/favicon-32.png', 'icons/logo-pss.png', 'icons/logo-palamoni.png', 'icons/logo-palamoni-vertical.png', 'icons/marca-pss.png'];
// O modo demonstração (banco no navegador, ~16 MB) não fica no cache do app: só baixa se alguém abrir a demonstração.
const FORA_DO_CACHE = ['/js/vendor/pglite/', '/js/demo/'];

self.addEventListener('install', (e) => {
  // baixa a versão nova inteira direto do servidor (sem pegar cópia velha do navegador)
  e.waitUntil(caches.open(VERSAO).then((c) => c.addAll(ARQUIVOS.map((u) => new Request(u, { cache: 'reload' })))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== VERSAO).map((k) => caches.delete(k)))).then(() => self.clients.claim()));
});
// Página, versão e configuração: rede primeiro (para perceber versão nova); sem internet, usa o cache.
// Demais arquivos do app (js, css, ícones): já vêm guardados na instalação desta versão, então abrem direto do
// aparelho (rápido mesmo no celular fraco); o que não estiver guardado vai à rede e fica guardado.
// Dados (Supabase) nunca passam pelo cache.
const SEMPRE_REDE = ['/', '/index.html', '/versao.js', '/config.js', '/manifest.json'];
self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.origin !== self.location.origin) return;
  if (FORA_DO_CACHE.some((p) => url.pathname.includes(p))) return;
  const guardar = (r) => { if (r && r.ok) { const copia = r.clone(); caches.open(VERSAO).then((c) => c.put(e.request, copia)); } return r; };
  const caminho = url.pathname.replace(/^.*\/pss-estoque/, '') || '/';
  if (e.request.mode === 'navigate' || SEMPRE_REDE.includes(caminho)) {
    e.respondWith(fetch(e.request).then(guardar).catch(() => caches.match(e.request, { ignoreSearch: true })));
    return;
  }
  // fora do núcleo: busca na 1ª vez conferindo com o site (no-cache: nunca mistura arquivo de versão velha) e guarda
  e.respondWith(caches.match(e.request, { ignoreSearch: true }).then((c) => c || fetch(new Request(e.request, { cache: 'no-cache' })).then(guardar)));
});
