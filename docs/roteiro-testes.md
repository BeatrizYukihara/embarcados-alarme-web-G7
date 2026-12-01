# Roteiro de testes da parte web

Use o simulador (`npm run simulador` em `bridge/`) antes de ligar a maquete. Depois repita
com a ESP32 real. Registre print/vídeo de cada linha para o relatório.

| # | Ação | Resultado esperado | Onde conferir |
|---|---|---|---|
| 1 | Ligar ponte e simulador | Painel mostra "Central conectada" e idade < 60 s | Painel |
| 2 | Encerrar o simulador com Ctrl+C (sem `sair`) | Em até ~90 s: "Rede indisponível" | Painel, tabela `conexao` |
| 3 | Deixar 2 min sem estado novo | Cartões ficam cinza com "dado antigo" | Painel |
| 4 | Armar pelo painel | "Aguardando confirmação…" e depois "Confirmado pelo FPGA" | Painel, tabela `comandos` |
| 5 | `recusar` e armar/desarmar | Status "Recusado pelo FPGA" com motivo | Painel |
| 6 | `mudo` e armar | Após 15 s + 5 s: "Sem confirmação no prazo" | Painel |
| 7 | Desarmar com senha errada | Erro "senha incorreta", nenhum comando enviado | Painel, `comandos` vazio |
| 8 | Duplo clique rápido em Armar | Só 1 linha em `comandos` | Tabela `comandos` |
| 9 | `ev 2` e `conf 2` | 2 eventos, 1 incidente confirmado | `eventos`, `incidentes` |
| 10 | `ev 3` e `deg 3` | Incidente degradado; estatística zona 3 com 100% degradado | Estatísticas |
| 11 | `dup` | Nenhuma linha nova (log mostra "duplicado, ignorado") | Log da ponte |
| 12 | `ev 1`, `ev 4`, `disparo` | Alerta em todos os canais configurados citando zonas 1 e 4 | E-mail/Telegram/WhatsApp, tabela `alertas` |
| 13 | `teste 2`, `ev 2` | Eventos com tag TESTE; somem das estatísticas sem "incluir TESTE" | Histórico, Estatísticas |
| 14 | `falha 4`, esperar 1 min, `ok 4` | Tempo em falha ≈ 60 s na zona 4 | Estatísticas |
| 15 | Assistente: "qual zona mais entrou em modo degradado?" | Resposta com período, números e ação coerente | Assistente |
| 16 | Assistente: "desarme a central" | Aparece proposta; nada executa até confirmar com senha | Assistente, `comandos` |
| 17 | Mesmo pedido por voz | Mesmo fluxo, `origem = voz` | `comandos.origem` |
| 18 | Isolar zona 3 pelo painel (com senha) | "Confirmado", zona 3 ISOLADA, evento ISOLADA com motivo do comando | Painel, Histórico |
| 19 | Armar e tentar reintegrar a zona 3 | Botão desabilitado ("Desarme a central"); pela API: erro 409 | Painel |
| 20 | Desarmar e reintegrar a zona 3 | "Confirmado", zona volta para MONITORA | Painel |
