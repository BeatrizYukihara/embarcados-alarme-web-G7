# Firmware da ESP32

A ESP32 é a ponte entre a central no FPGA (Basys 3) e a nuvem. Ela **não decide nada do
alarme**: lê o estado que o FPGA manda, publica eventos e estado por MQTT e repassa ao FPGA
os pedidos que a ponte já autorizou. Se a ESP travar, reiniciar ou ficar sem Wi-Fi, a central
continua funcionando sozinha.

Segue o contrato MQTT usado pela ponte (`bridge/`) e pelo simulador (`bridge/tools/simulador-esp32.js`).

## Estrutura

```
firmware/
├── platformio.ini
├── include/
│   ├── config.h            pinos, políticas, tempos
│   ├── secrets.example.h   modelo de credenciais (copiar para secrets.h, que não vai pro git)
│   └── ca_cert.h           CA raiz do broker (DigiCert Global Root G2, pública)
├── lib/nucleo/             lógica sem Arduino, testada no PC
│   ├── quadro.*            formato do quadro FPGA -> ESP
│   ├── eventos.*           quadro anterior x novo -> eventos do contrato
│   ├── comandos.*          validade, cmd_id, políticas, ISO 8601
│   └── fila.h              fila de eventos esperando PUBACK
├── src/
│   ├── main.cpp            tarefas + console serial
│   ├── fpga_if.cpp         UART com o FPGA, heartbeat
│   ├── rede.cpp            Wi-Fi, NTP, MQTT/TLS, fila
│   ├── comandos_tarefa.cpp tratamento de comandos
│   └── persistencia.cpp    seq/incidente em NVS, motivo do reset
├── fpga/                   versão GPIO (antiga)
├── fpga_uart/              VHDL, testbench, Tcl e XDC da interface UART
└── test/host/              testes do núcleo (g++)
```

## Como compilar

1. Instale o PlatformIO (extensão do VS Code ou `pip install platformio`).
2. `cp include/secrets.example.h include/secrets.h` e preencha Wi-Fi e o usuário **do dispositivo** no EMQX (`esp32-g7`).
3. `pio run -t upload` e depois `pio device monitor`.

Testes da lógica no PC (não precisa de ESP32): `make -C test/host`.

## Ligação ESP32 ↔ Basys 3

Os dois lados são 3,3 V, ligação direta (330 Ω em série é opcional). **GND comum obrigatório.**

| Sinal | Sentido | Basys 3 | ESP32 | Função |
|---|---|---|---|---|
| UART_TX | FPGA → ESP | JXADC9 (M1) | GPIO16 (RX2) | quadros de estado, resposta, NACK |
| UART_RX | ESP → FPGA | JXADC8 (M3) | GPIO17 (TX2) | pedidos |
| MODO_DEGRADADO | FPGA → ESP | JC10 (R18) | GPIO26 | alguma zona degradada ou isolada |
| HEARTBEAT | ESP → FPGA | JXADC10 (N1) | GPIO4 | alterna a cada 250 ms |
| ESP_RESET | FPGA → EN | JA8 (K2) | EN | via transistor NPN |

## Protocolo UART

115200 8N1. Quadro: `A5 | tipo | tam | dados | chk`, com chk = XOR de tipo, tam e dados.

| Tipo | Sentido | Dados |
|---|---|---|
| 0x01 ESTADO | FPGA → ESP | 8 bytes: b0 sirene(7) + central(2..0); b1..b4 zona: teste(3) + `ESTADO(2:0)`; b5 DEG_Z(7..4) + F_Z(3..0); b6 EN_Z(7..4) + origem(2..0); b7 atraso em s |
| 0x02 RESPOSTA | FPGA → ESP | id, aceito (0/1), motivo (0 ok, 1 central não desarmada, 2 desarme remoto bloqueado, 3 inválido, 4 sem heartbeat) |
| 0x03 NACK | FPGA → ESP | 1 checksum ou quadro cortado, 2 formato |
| 0x10 PEDIDO | ESP → FPGA | id (1..255), ação (1 armar, 2 desarmar, 3 isolar, 4 reintegrar, 5 reconhecer DEG), zona |

O FPGA manda ESTADO a cada mudança e a cada 250 ms. A ESP repete o pedido com o mesmo id até
3 vezes (100 ms de espera, ou na hora se vier NACK). O FPGA guarda o último id e não executa
duas vezes: só devolve a resposta guardada. Quem aceita ou recusa é o `controle_central` no FPGA.

VHDL, testbenches, Tcl do Block Design e XDC em `fpga_uart/`. A versão GPIO antiga continua em `fpga/`.

## MQTT

| Requisito | Como o firmware atende |
|---|---|
| TLS com validação | esp-mqtt sobre TLS na porta 8883 com `cert_pem` = DigiCert Global Root G2 (CA do EMQX Serverless). Nada de modo inseguro. |
| Autenticação separada | usuário próprio do dispositivo (`esp32-g7`), diferente do da ponte. Credenciais só em `secrets.h` (fora do git). |
| QoS 1 | evento, estado, conexão e resposta publicados com QoS 1; assinatura de `comando` com QoS 1. |
| `event_id` | `c1-` + `seq` com 6 dígitos. O `seq` é guardado na NVS em blocos de 50: depois de um reset pode pular números, mas nunca repete. |
| `incident_id` | `c1-inc-NNNN`: a evidência inicial e a confirmação (ou AL_DEG) da mesma zona usam o mesmo; o DISPARO leva o da primeira zona. |
| Fila local | 64 eventos em RAM. Só sai da fila com PUBACK. Sem PUBACK em 10 s, ou se a conexão cair, reenvia **o mesmo JSON** (a ponte deduplica pelo `event_id`). Se encher, descarta o mais antigo e conta em `perdidos`. |
| Rede indisponível no painel | LWT `{"status":"offline"}` retido + heartbeat `online` a cada 30 s com `rssi`, `fila`, `fpga`, `reset` e `recuperacao_ms`. |
| Comando com validade | ver abaixo. |

### Tratamento de um comando

1. `cmd_id` já visto (últimos 16): republica a resposta guardada e **não** aciona o FPGA.
2. Sem NTP: `RECUSADO`, motivo `sem_relogio`.
3. `expira_em` vencido: `EXPIRADO`.
4. Política: `DESARMAR` é recusado (desarme é só pelo botão físico, decisão do professor).
   `ISOLAR`/`REINTEGRAR` podem ser desligados em `config.h`.
5. FPGA sem quadro há mais de 3 s: `RECUSADO`.
6. Aciona o FPGA e responde `CONFIRMADO` ou `RECUSADO` conforme a resposta da UART, com o estado efetivo.

Para não executar comando antigo depois de reset ou queda de Wi-Fi: a ponte nunca publica
comando com *retain*, a ESP conecta com **sessão limpa** (o broker não guarda o que chegou
enquanto ela estava fora) e qualquer coisa que chegue atrasada esbarra no `expira_em`.

### Políticas em `config.h`

| Flag | Padrão | Efeito |
|---|---|---|
| `PERMITIR_DESARME_REMOTO` | `0` | Com 1, aceita DESARMAR da nuvem (só para o rascunho de desarme por voz). |
| `PERMITIR_ISOLAR_REMOTO` | `1` | Com 0, recusa ISOLAR/REINTEGRAR. As chaves da Basys continuam valendo. |

## Watchdog e recuperação

- **Task Watchdog** (5 s, reinicia): as tarefas `fpga`, `rede` e `comandos` estão inscritas e só
  alimentam o watchdog ao fim de uma volta completa (quadro lido ou prazo de espera cumprido,
  rede atendida, fila de comandos verificada). Nenhuma espera dentro delas passa de 2 s.
- **Interrupt Watchdog**: já vem ligado no core do Arduino-ESP32 (300 ms).
- **Supervisão externa**: o HEARTBEAT só alterna se a tarefa `fpga` estiver rodando. Se ela travar,
  o heartbeat para e o FPGA consegue resetar a ESP pelo EN.
- **Motivo do reset**: lido com `esp_reset_reason()` e publicado em `conexao.reset`
  (`TASK_WDT`, `EXT_EN`, `POWERON`...), junto com a contagem de boots.
- **Sem Wi-Fi**: reconexão com espera progressiva 1, 2, 4... até 60 s (Wi-Fi e MQTT).
  Isso não é travamento, então não reinicia.

### Roteiro de teste do watchdog

1. Com tudo conectado, abra o monitor serial e confira `status`.
2. Digite `travar fpga` (ou `travar rede`, `travar cmd`). A tarefa para sem alimentar o watchdog.
3. Em ~5 s a ESP reinicia. No boot aparece `reset: TASK_WDT | travamento forçado em: fpga`.
4. Na nuvem, a mensagem `conexao` traz `reset: "TASK_WDT"`, `travamento_forcado: "fpga"` e
   `recuperacao_ms` (do travamento até o MQTT voltar). Anote esse número no relatório.
5. Confira que a central **não mudou de estado** (ela é do FPGA) e que nenhum comando antigo foi
   executado (a `resposta` só aparece para comandos novos).
6. Com o lado VHDL pronto, repita com `travar fpga` e observe o FPGA detectar a falta de heartbeat.

## Limitações conhecidas

- O primeiro quadro depois do boot só vira referência: transições que aconteceram com a ESP
  desligada aparecem no `estado` retido, mas não viram evento (senão o histórico duplicaria).
- Uma mudança que dure menos que o intervalo mínimo entre quadros (10 ms) pode não ser vista.
  Se a zona pular direto para AL_*, a ESP registra a EVIDENCIA junto com a confirmação no mesmo incidente.
- O estado da central (ARMANDO/ATRASO) é deduzido no `controle_central` a partir do `stemp` da Zona_Geral.
