// =====================================================================
// Nome + senha de 6 números de quem vai fazer a ação no tablet da produção (masseira ou balança).
// area: 'masseira' (padeiros) ou 'pesagem' (balança): só aparecem e só entram as pessoas daquele local.
// =====================================================================
import { html, useState, useApp, Modal, Vazio, useAcao } from './ui.js';

export function EntrarOperador({ aoFechar, aoEntrar, titulo, area = 'masseira' }) {
  const { dados, api } = useApp();
  const [quem, setQuem] = useState(null);
  const [pin, setPin] = useState('');
  const [ocupado, executar] = useAcao();
  const ops = dados.operadores.filter((o) => o.ativo && (o.areas || ['masseira']).includes(area)).sort((a, b) => a.nome.localeCompare(b.nome));
  async function tecla(d) {
    if (d === 'apagar') return setPin((p) => p.slice(0, -1));
    const novo = (pin + d).slice(0, 6);
    setPin(novo);
    if (novo.length === 6) {
      const r = await executar(() => api.rpc('entrar_operador_area', { p_operador: quem.id, p_pin: novo, p_area: area }));
      if (r) aoEntrar({ id: quem.id, nome: quem.nome, pin: novo }); else setPin('');
    }
  }
  return html`<${Modal} titulo=${quem ? `Senha de ${quem.nome}` : (titulo || 'Quem está trabalhando?')} aoFechar=${aoFechar} largo>
    ${!quem ? html`<div class="op-grade">${ops.map((o) => html`<button class="op-botao" onClick=${() => { setQuem(o); setPin(''); }}>
        <span class="mac-avatar grande">${o.nome.slice(0, 1)}</span><b>${o.nome}</b></button>`)}</div>
      ${!ops.length && html`<${Vazio} texto=${`Ninguém cadastrado para ${area === 'pesagem' ? 'a balança' : 'a masseira'}. O PCP cadastra em Cadastros › Masseiras e operadores.`} />`}`
    : html`<div class="pin">
        <div class="pin-pontos">${[0, 1, 2, 3, 4, 5].map((i) => html`<span class=${i < pin.length ? 'cheio' : ''}></span>`)}</div>
        <div class="pin-teclado">${['1', '2', '3', '4', '5', '6', '7', '8', '9', 'voltar', '0', 'apagar'].map((d) => d === 'voltar'
          ? html`<button class="pin-tecla sec" onClick=${() => { setQuem(null); setPin(''); }}>‹ Nomes</button>`
          : html`<button class=${'pin-tecla' + (d === 'apagar' ? ' sec' : '')} disabled=${ocupado} onClick=${() => tecla(d)}>${d === 'apagar' ? '⌫' : d}</button>`)}</div>
        ${api.modo === 'demo' && html`<p class="nota">Demonstração: a senha de todos é <b>123456</b>.</p>`}
      </div>`}
  </${Modal}>`;
}

