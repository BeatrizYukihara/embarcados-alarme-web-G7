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
│   ├── fpga_if.cpp         handshake GPIO, heartbeat
│   ├── rede.cpp            Wi-Fi, NTP, MQTT/TLS, fila
│   ├── comandos_tarefa.cpp tratamento de comandos
│   └── persistencia.cpp    seq/incidente em NVS, motivo do reset
├── fpga/                   VHDL do lado da Basys 3, testbench, XDC e Tcl do BD
└── test/host/              testes do núcleo (g++)
```

## Como compilar

1. Instale o PlatformIO (extensão do VS Code ou `pip install platformio`).
2. `cp include/secrets.example.h include/secrets.h` e preencha Wi-Fi e o usuário **do dispositivo** no EMQX (`esp32-g7`).
3. `pio run -t upload` e depois `pio device monitor`.

Testes da lógica no PC (não precisa de ESP32): `make -C test/host`.

## Ligação ESP32 ↔ Basys 3

Os dois lados são 3,3 V, então a ligação é direta (um resistor de 220 Ω em série em cada fio
é opcional e protege contra curto). **GND comum obrigatório.** Um conector por sentido facilita
identificar os cabos na maquete.

Os sensores do Projeto_SE ocupam JC1, JC7, JXADC1, JXADC7 e JB1, então a ESP usa o resto de
JC e JXADC e completa no Pmod JA (sensores em JA4 e JA10 ficam onde estão).

| Sinal | Sentido | Basys 3 | ESP32 | Função |
|---|---|---|---|---|
| DADOS[0] | FPGA → ESP | JA1 (J1) | GPIO36 | nibble do quadro |
| DADOS[1] | FPGA → ESP | JC2 (M18) | GPIO39 | |
| DADOS[2] | FPGA → ESP | JC3 (N17) | GPIO32 | |
| DADOS[3] | FPGA → ESP | JC4 (P18) | GPIO33 | |
| REQ | FPGA → ESP | JA2 (L2) | GPIO34 | nibble pronto |
| CMD_ACK | FPGA → ESP | JC8 (M19) | GPIO35 | FPGA processou o pedido |
| CMD_RES | FPGA → ESP | JC9 (P17) | GPIO25 | 1 aceito / 0 recusado |
| MODO_DEGRADADO | FPGA → ESP | JC10 (R18) | GPIO26 | alguma zona degradada ou isolada |
| ACK | ESP → FPGA | JA3 (J2) | GPIO23 | nibble lido |
| ARM_REQ | ESP → FPGA | JXADC2 (L3) | GPIO22 | pedido de arme |
| DISARM_REQ | ESP → FPGA | JXADC3 (M2) | GPIO21 | ligado, mas desligado no firmware |
| ISO_REQ | ESP → FPGA | JXADC4 (N2) | GPIO19 | pedido de isolar/reintegrar |
| ISO_ZONA[0] | ESP → FPGA | JA7 (H1) | GPIO18 | zona − 1 |
| ISO_ZONA[1] | ESP → FPGA | JXADC8 (M3) | GPIO17 | |
| ISO_SENTIDO | ESP → FPGA | JXADC9 (M1) | GPIO16 | 1 isolar / 0 reintegrar |
| HEARTBEAT | ESP → FPGA | JXADC10 (N1) | GPIO4 | alterna a cada 250 ms |
| ESP_RESET | FPGA → EN | JA8 (K2) | EN | via transistor NPN |

Escolhas que dá para defender:
- Entradas da ESP nos GPIO 34–39 (só entrada) e 32/33/25/26. REQ fica no 34 porque 36/39
  têm uma errata de interrupção falsa com Wi-Fi ligado; neles só lemos nível.
- Saídas da ESP fogem dos pinos de *strapping* (0, 2, 5, 12, 15) e do GPIO14, que solta PWM no
  boot. Assim nenhum pedido falso sai durante o reset.
- No FPGA, as entradas vindas da ESP têm **PULLDOWN** no XDC e passam por sincronizador de 2 FFs.
  Com a ESP em reset, os pinos flutuam e precisam valer 0.
- Reset: `JA8 → 1 kΩ → base do NPN`, emissor no GND, coletor no EN da ESP, e 10 kΩ da base ao GND.
  O FPGA nunca liga 3,3 V direto no EN, só puxa para o GND.

## Protocolo GPIO

### Quadro FPGA → ESP (DADOS + REQ/ACK)

Handshake de 4 fases por nibble: o FPGA coloca o nibble e sobe REQ, a ESP lê e sobe ACK, o FPGA
baixa REQ e a ESP baixa ACK. Um quadro tem 10 nibbles:

| Nibble | Conteúdo |
|---|---|
| n0 | bit3 = sirene, bits 2..0 = central (0 DESARMADA, 1 ARMANDO, 2 ARMADA, 3 ATRASO, 4 DISPARO) |
| n1..n4 | zona 1..4: bit3 = EM_TESTE, bits 2..0 = `ESTADO(2:0)` da MEF_ZONA |
| n5 | F_Z[3:0] (falha/manutenção, bit0 = zona 1) |
| n6 | origem da última mudança da central (0 ?, 1 comando da ESP, 2 botão local, 3 chave da placa, 4 temporização) |
| n7, n8 | atraso configurado em segundos (nibble alto, nibble baixo) |
| n9 | checksum = XOR de n0..n8 |

O FPGA manda um quadro **a cada mudança e pelo menos 1 vez por segundo**. Com isso a ESP relê
o estado sozinha depois de um reset, e a falta de quadros por 3 s vira o diagnóstico
`fpga: "sem_quadro"` na mensagem `conexao`. Os dois lados têm timeout no meio do quadro, e o
checksum descarta quadro corrompido ou pego pela metade.

O campo n6 é o que permite publicar `DESARMADA` com motivo **"botão local"** quando o desarme
foi feito pelo botão físico da casa.

### Pedido ESP → FPGA (ARM_REQ / DISARM_REQ / ISO_REQ + CMD_ACK)

1. A ESP ajusta ISO_ZONA/ISO_SENTIDO (se for isolamento) e sobe o REQ do pedido.
2. O FPGA decide, coloca CMD_RES (1 aceito / 0 recusado) e sobe CMD_ACK.
3. A ESP lê CMD_RES e baixa o REQ.
4. O FPGA baixa CMD_ACK.

O estado efetivo vem no quadro seguinte e vai na `resposta`. Sem CMD_ACK em 2 s, a ESP baixa o
REQ e responde `RECUSADO` (motivo "FPGA nao confirmou").

### Lado VHDL (implementado em `fpga/`, ver `fpga/README.md`)

- Transmissor de quadros: uma MEF que monta os 10 nibbles e faz o handshake, com timeout de
  alguns ms esperando ACK (se a ESP sumir, aborta e recomeça).
- Receptor de pedidos: aceita ARM_REQ/DISARM_REQ/ISO_REQ só na **borda de subida** (sincronizada),
  responde com CMD_RES/CMD_ACK e espera o REQ baixar. Pedido que já estava em 1 no reset do FPGA
  é ignorado até voltar a 0.
- `EN_Z = SW_Z AND NOT ISO_REMOTO_Z`: a chave da Basys sempre isola, mesmo sem rede.
  Isolar e reintegrar pelo app só com a central desarmada (a nuvem não enfraquece o alarme armado).
- Supervisão da ESP: sem borda no HEARTBEAT por 2 s, pulsa `ESP_RESET` por 100 ms, espera 5 s
  de boot e tenta de novo, **no máximo 3 vezes**. Depois disso para e acende um LED de "ESP
  indisponível". Nada disso mexe no estado da central.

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
6. Aciona o FPGA e responde `CONFIRMADO` ou `RECUSADO` conforme CMD_RES, com o estado efetivo.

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
- Uma mudança que dure menos que um quadro (~1 ms) pode não ser vista. Os tempos das MEFs são
  de centenas de ms para cima, e se a zona pular direto para AL_*, a ESP registra a EVIDENCIA
  junto com a confirmação no mesmo incidente.
- A codificação da central (n0) e da origem (n6) precisa bater com a VHDL da MEF central.
