# Contrato MQTT (ESP32 ↔ HiveMQ Cloud ↔ ponte)

Este documento é a referência única de tópicos e mensagens. O firmware da ESP32 e a
ponte (`bridge/`) precisam seguir exatamente o que está aqui.

## Conexão

| Item | Valor |
|---|---|
| Broker | HiveMQ Cloud (cluster do grupo) |
| Porta | 8883 (MQTT sobre TLS). O painel não fala MQTT direto. |
| Certificado | Validar o certificado do servidor (CA ISRG Root X1 / Let's Encrypt). Nunca `setInsecure()`. |
| Autenticação | Usuário e senha por cliente. **Credenciais separadas** para a ESP32 e para a ponte. |
| QoS | 1 em tudo que é evento, comando e resposta. |
| Clean session | `false` na ponte (para receber o que chegou enquanto ela reiniciava). |

Credenciais sugeridas no HiveMQ Cloud (Access Management):

| Usuário | Quem usa | Permissão sugerida |
|---|---|---|
| `esp32-g7` | ESP32 | publica `g7/central1/evento`, `estado`, `resposta`, `conexao`; assina `g7/central1/comando` |
| `bridge-g7` | ponte Node | assina `g7/central1/#`; publica `g7/central1/comando` |

As senhas ficam só no `.env` da ponte e no `secrets.h` do firmware (ambos no `.gitignore`).

## Tópicos

Prefixo: `g7/central1` (configurável por `MQTT_PREFIX`).

| Tópico | Sentido | QoS | Retain | Conteúdo |
|---|---|---|---|---|
| `g7/central1/evento` | ESP → nuvem | 1 | não | Um evento da central ou de uma zona |
| `g7/central1/estado` | ESP → nuvem | 1 | **sim** | Retrato completo (central + 4 zonas) |
| `g7/central1/conexao` | ESP → nuvem | 1 | **sim** | `online` / `offline` (LWT) e heartbeat |
| `g7/central1/comando` | ponte → ESP | 1 | **não** | Pedido autorizado de arme/desarme |
| `g7/central1/resposta` | ESP → nuvem | 1 | não | Resultado do comando informado pelo FPGA |

> Comandos **nunca** são publicados com retain. Um comando retido seria entregue de novo
> depois de um reset da ESP, que é exatamente o "comando antigo" que o enunciado proíbe.

## Mensagens (JSON, UTF-8)

Horários em ISO 8601 UTC. Se a ESP ainda não sincronizou o NTP, mande `ts` como `null`
e preencha `uptime_ms`; a ponte grava o horário de recebimento de qualquer forma.

### evento

```json
{
  "event_id": "c1-000183",
  "incident_id": "c1-inc-0042",
  "seq": 183,
  "ts": "2026-12-01T22:40:11.250Z",
  "uptime_ms": 5123456,
  "zona": 2,
  "tipo": "AL_NORMAL",
  "estado": "CONFIRMA",
  "degradado": false,
  "motivo": "RU=11 dentro de Tcorr",
  "teste": false
}
```

| Campo | Tipo | Regra |
|---|---|---|
| `event_id` | string | Único por evento. Reenvio do mesmo evento usa o mesmo `event_id` (a ponte deduplica). Sugestão: `c1-` + `seq` com 6 dígitos. |
| `incident_id` | string ou null | Agrupa a evidência inicial e a confirmação do 2º sensor. Mesma ocorrência = mesmo `incident_id`. |
| `seq` | inteiro | Contador monotônico da ESP (persistido em NVS para não repetir após reset). |
| `zona` | 0 a 4 | 0 = central, 1 a 4 = zonas. |
| `tipo` | enum | Ver tabela abaixo. |
| `estado` | string | Estado da MEF que gerou o evento (ex.: `VIGIA`, `CONFIRMA`, `AL_DEG`, `ISOLADA`, `ARMADA`). |
| `degradado` | bool | `true` se a zona/central está em modo degradado neste evento. |
| `motivo` | string | Texto curto (ex.: `Tcorr expirou sem RU=11`, `F=1 sensor 2`). |
| `teste` | bool | `true` quando gerado em modo TESTE (injeção de falha). |
| `zonas` | int[] | Só no `DISPARO`: zonas violadas que levaram ao disparo (vai no alerta). |

Tipos de evento (`tipo`):

| Tipo | Origem | Significado |
|---|---|---|
| `EVIDENCIA` | zona | Primeira evidência válida (RU = 01 ou 10), AL subiu. Abre incidente. |
| `AL_NORMAL` | zona | RU = 11 dentro de Tcorr. Confirma o mesmo incidente. |
| `AL_DEG` | zona | Tcorr expirou sem confirmação, ou F = 1. Atualiza o mesmo incidente como degradado. |
| `FALHA` | zona | F = 1 / sensor em falha. Início do tempo de falha. |
| `FALHA_FIM` | zona | Falha reconhecida e teste válido. Fim do tempo de falha. |
| `ISOLADA` / `REINTEGRADA` | zona | Zona isolada (EN = 0) / voltou. |
| `MANUTENCAO` | zona | Aviso de manutenção (falha ou teste pendente). |
| `ARMADA` / `DESARMADA` | central | Mudança de estado da central. |
| `DISPARO` | central | Atraso (0 a 120 s) esgotou e a sirene foi acionada. Leva `zonas` e o `incident_id` da primeira zona. **Gera alerta.** |
| `TESTE_INICIO` / `TESTE_FIM` | zona | Entrada e saída do modo TESTE. |

### estado (retido)

Publicado a cada mudança e a cada 30 s. O painel usa `ts` para mostrar se o dado é recente.

```json
{
  "ts": "2026-12-01T22:40:11.250Z",
  "seq": 183,
  "central": { "estado": "ARMADA", "atraso_s": 30, "display": "A", "sirene": false },
  "zonas": [
    { "zona": 1, "estado": "VIGIA",   "al": false, "deg": false, "isolada": false, "manutencao": false, "teste": false },
    { "zona": 2, "estado": "CONFIRMA","al": true,  "deg": false, "isolada": false, "manutencao": false, "teste": false },
    { "zona": 3, "estado": "ISOLADA", "al": false, "deg": true,  "isolada": true,  "manutencao": false, "teste": false },
    { "zona": 4, "estado": "VIGIA",   "al": false, "deg": false, "isolada": false, "manutencao": true,  "teste": false }
  ]
}
```

`central.estado`: `DESARMADA`, `ARMANDO`, `ARMADA`, `ATRASO`, `DISPARO`.
`central.display`: o que o display de 7 segmentos mostra (`A`, `d`, `U`).

### conexao (retido, com LWT)

- Ao conectar, a ESP publica `{"status":"online","ts":...,"rssi":-61,"fila":0}` com retain.
- O LWT configurado no `connect()` é `{"status":"offline"}` com retain.
- Heartbeat: a mesma mensagem `online` é republicada a cada 30 s com `rssi` e o tamanho da fila local.

Se a ponte não recebe heartbeat por 90 s, marca a ligação como `sem_sinal` no banco, e o painel mostra rede indisponível.

### comando (ponte → ESP)

```json
{
  "cmd_id": "6f1c2a8e-3b0e-4d61-9a54-1c4c1e0b7f22",
  "acao": "ARMAR",
  "alvo": "ARMADA",
  "emitido_em": "2026-12-01T22:41:00.000Z",
  "expira_em": "2026-12-01T22:41:15.000Z",
  "origem": "painel"
}
```

| Campo | Regra |
|---|---|
| `cmd_id` | UUID gerado pela ponte. |
| `acao` | `ARMAR`, `DESARMAR`, `ISOLAR` ou `REINTEGRAR`. |
| `alvo` | Estado-alvo esperado: `ARMADA`/`DESARMADA` (central) ou `ISOLADA`/`MONITORA` (zona). |
| `zona` | Só em `ISOLAR`/`REINTEGRAR`: zona 1 a 4. |
| `expira_em` | Validade curta (padrão 15 s). |
| `origem` | `painel`, `voz` ou `agente`. Só informativo: a ponte já autorizou. |

O que a ESP32 **deve** fazer ao receber:

1. Se `cmd_id` já foi processado (guardar os últimos ~16 em RAM/NVS), **republicar a resposta conhecida** e não acionar o FPGA de novo.
2. Se `expira_em` já passou (relógio via NTP), responder `EXPIRADO` sem acionar o FPGA.
3. Se não tem hora válida (NTP não sincronizou), responder `RECUSADO` com motivo `sem_relogio`.
4. Caso contrário, acionar `ARM_REQ` / `DISARM_REQ` (ou `ISO_REQ` com a zona, ver abaixo), esperar `CMD_ACK` do FPGA e ler o estado efetivo.

### Isolar e reintegrar zona pelo app

Exemplo: `{"cmd_id":"...","acao":"ISOLAR","alvo":"ISOLADA","zona":3,"emitido_em":"...","expira_em":"...","origem":"painel"}`

- No FPGA, o enable de cada zona combina a chave local e o pedido remoto:
  `EN_Z = SW_Z AND NOT ISO_REMOTO_Z`. A chave da Basys continua isolando mesmo sem rede.
- A ESP32 pede pelo GPIO `ISO_REQ` com a zona e o sentido (isolar/reintegrar) no barramento `DADOS`;
  o FPGA responde com `CMD_ACK` + resultado, como no arme.
- Reintegrar só é aceito com a central **desarmada** (transição ISOLADA → MONITORA da MEF da zona).
  Com a central armada, o FPGA responde `RECUSADO`.
- Na nuvem, `ISOLAR` exige a senha do usuário (reduz a cobertura, igual ao desarme).

### resposta (ESP → ponte)

```json
{
  "cmd_id": "6f1c2a8e-3b0e-4d61-9a54-1c4c1e0b7f22",
  "resultado": "CONFIRMADO",
  "estado_central": "ARMADA",
  "motivo": "CMD_ACK recebido",
  "ts": "2026-12-01T22:41:01.120Z"
}
```

`resultado`: `CONFIRMADO`, `RECUSADO` (FPGA recusou, ex.: zona em alarme), `EXPIRADO`.
Se nenhuma resposta chegar até `expira_em` + 5 s, a ponte marca `SEM_CONFIRMACAO`.

## Fila local e reenvio

- A ESP guarda eventos não confirmados (PUBACK) numa fila circular (ex.: 64 eventos) e reenvia ao reconectar, **com o mesmo `event_id`**.
- A ponte grava com `ON CONFLICT (event_id) DO NOTHING`, então reenvio nunca duplica histórico nem contagem de disparos.
- Comandos não entram na fila da ESP: comando perdido vira `SEM_CONFIRMACAO` e o usuário pede de novo.
