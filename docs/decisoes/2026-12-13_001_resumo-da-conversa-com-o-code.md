# Decisão 001 · Resumo da conversa do dono com o Code (13/12/2026)

Para o chat do Claude (claude.ai): o que o Code propôs, o que o dono decidiu e o que falta antes de implementar.
Texto completo da decisão: [2026-12-13_pesagem-maceiras.md](2026-12-13_pesagem-maceiras.md).

## Situação
- **Nada foi implementado no sistema ainda.** Só a documentação foi atualizada (ANDAMENTO, arquivo da decisão).
- Proposta técnica entregue e discutida. Motivos da perda da massa **aprovados pelo dono (13/12)**.
- **Falta só o OK final do dono**, que ele vai dar depois de conversar com o chat.

## O que o Code encontrou no sistema atual
- **Transferência automática:** ao pesar, a caixinha "Enviar para as masseiras" vem marcada e a mistura vai sozinha
  para Produção Maceiras (tablet da pesagem, Programação e pesagem e base avulsa).
- **A mistura não tem "lote":** no estoque é só um número por local. Hoje o sistema não sabe "pesado em DD/MM",
  "Sem programação" ou "devolvida com problema". Essa é a peça nova mais importante.
- **No tablet da masseira já existem** "Devolver à pesagem" e "Registrar perda" (simples, sem lote, motivo opcional
  na devolução).
- **Em produção (13/12, só consulta):** bases só nas masseiras (98, 108 e 119, dos testes do dono), 3 transferências
  enviadas, nada parado na Pesagem.

## Proposta técnica (resumo)
**Banco (atualização v2.42):**
- **Tabela `misturas_lotes`:** cada grupo de baldes guarda:
  - receita e quantidade;
  - programação, ou vazio = "Sem programação";
  - data de produção;
  - data e hora da pesagem;
  - origem (pesada, do estoque ou devolvida);
  - marcas "com problema" e "troca de ingrediente";
  - custo original;
  - situação.

  O lote se divide quando só parte é usada ou enviada.
- **Envio agendado sem rotina agendada:** a transferência ganha `liberar_em`. O tablet só mostra o envio a partir das
  00:00 da data, e o banco recusa receber antes.
- **Tabela `producao_diario`:** Diário da produção. Só aceita inclusão (um gatilho recusa alterar ou apagar) e é
  gravada só pelas funções do banco, com os 18 eventos da decisão.
- **Funções novas:**
  - `enviar_mistura`;
  - `usar_mistura`;
  - `remarcar_mistura`;
  - `devolver_mistura`;
  - `receber_devolucao`;
  - `descartar_mistura`;
  - `perder_massa` (nova, ver item 3 abaixo).
- **Funções que mudam:**
  - `registrar_producao` (sem envio automático; cria o lote);
  - `cancelar_programacao` (lotes viram "Sem programação");
  - `salvar_programacao`;
  - `iniciar_batelada`;
  - `finalizar_dia` (mostra as sobras).
- **Alertas** calculados ao abrir a tela (sem rotina agendada), no sininho e em avisos compactos.
- **Ligar em produção:** as bases que já estão nas masseiras ficam como estão; as transferências já enviadas valem
  como liberadas; nada é apagado.

**Telas:**
- **Pesagem:** 3 abas (A pesar / Na pesagem / Feito hoje) com faixas coloridas por data.
- **Pop-ups grandes:** Usar, Devolver, Descartar e Perder a massa.
- **Programação:** "Programar produção para: Hoje / Amanhã / Escolher data".
- **Masseira:** Recebido / Produzido / Sobrando e o botão "Devolver".
- **Detalhe da programação:** linha do tempo pelo Diário.
- **Paleta:** cores novas `--amarelo` nos dois temas. No tema claro, o amarelo do texto fica âmbar escuro, para dar
  contraste de leitura.
- **Botões:** 56 px no tablet da produção (regra do projeto, acima dos 44 px mínimos).
- A "Programação e pesagem" usa as mesmas 3 abas do tablet (um jeito só de pesar).

**Entrega:**
- Uma versão só (banco v2.42 + app v2.42.0).
- Testada antes no modo demonstração: ataque de segurança e prints em tablet e celular, nos temas claro e escuro.
- Depois: aplicar em produção e atualizar CHANGELOG e ANDAMENTO.

## Decisões do dono nesta conversa (13/12)
1. **Atrasados** (aba A pesar): **só informativo**, sem botão Pesar, com a frase "para recuperar, aumente a
   programação de hoje". Mantida a regra v2.38 "dia que passou, passou".
2. **Remarcar ou antecipar:** o balde **sai da programação antiga** e entra na programação da mesma receita na nova
   data. Motivo do dono: se mantiver os 10 de amanhã e antecipar para hoje, produz 2 vezes. Se não houver programação
   na nova data, o sistema pede para programar antes.
3. **Duas perdas diferentes:**
   - **Perda do BALDE** (mistura ainda não batida) = **descarte só na PESAGEM** (item 8 da decisão). Balde que chegou
     na masseira, não foi batido e deu problema volta por "Devolver" (motivo "Massa com problema"), e a pesagem
     descarta.
   - **Perda da MASSA** (balde já batido na masseira com farinha, fermento, água e gelo; virou o próximo PI) =
     **perda NA MASSEIRA**. Hoje não existe: a única saída é "cancelar a batelada", que devolve farinha e fermento ao
     estoque, o que está errado.
   - **Proposta do Code para a perda da massa:**
     - Botão "Perdi esta massa" na batelada que está batendo ou que acabou de terminar.
     - Pop-up vermelho no padrão do descarte, com motivo obrigatório em botões.
     - Perda com o custo da batelada inteira (balde + farinha + fermento). Nada volta ao estoque.
     - Aviso à engenharia e registro no Diário.
     - Perda de só uma parte = rendimento menor ao finalizar.
   - Sai do tablet da masseira o "Registrar perda" atual (ele baixa o balde, que agora é descartado só na pesagem).
4. **Envio parcial: opção A (aprovada).** O pop-up de Enviar já vem com todos os baldes do card e tem − / +. Se a
   operadora mandar menos (ex.: 6 de 10), o card fica com os 4 restantes esperando outro Enviar.

## O que falta antes de implementar
- [x] **Motivos da perda da massa: APROVADOS pelo dono (13/12)**:
  - "Passou do ponto / fermentou demais"
  - "Temperatura errada"
  - "Máquina deu problema"
  - "Caiu ou contaminou"
  - "Outro motivo (escrever)", com texto obrigatório
- [ ] **OK final do dono para começar** (ele vai ver este resumo com o chat antes).

## O que o Code vai fazer depois do OK (nesta ordem)
1. Banco v2.42 no banco de demonstração: lotes, Diário, envio agendado, funções novas e trocadas, alertas, ataque de
   segurança.
2. Telas: Pesagem em abas, pop-ups, programação por data, masseira (sobrando, devolver, perder a massa), linha do
   tempo, paleta.
3. Testes no modo demonstração, com prints em tablet (800 px) e celular (390 px), claro e escuro. Fluxos testados:
   - pesar hoje e amanhã;
   - enviar na hora e agendado;
   - receber só na data;
   - usar baldes sem programação;
   - cancelar, remarcar e antecipar;
   - devolver e receber a devolução, com divergência;
   - descartar o balde e perder a massa;
   - finalizar o dia.
4. Aplicar o banco em produção (com conferência) e publicar o site.
5. Atualizar CHANGELOG, ANDAMENTO e a lista de decisões (001 → 🟢 IMPLEMENTADO v2.42).

## Fora desta versão (como na decisão)
- Etiqueta impressa "PRODUÇÃO DD/MM".
- Botão "próximo dia útil" com calendário de feriados.
- Telas dos relatórios do Diário da produção.
- Decisão 002 (revisão visual geral): só depois de a 001 estar publicada.
