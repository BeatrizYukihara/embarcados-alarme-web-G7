# Contrato MQTT

Tópicos e mensagens entre a ESP32 e a ponte (`bridge/`). O firmware e a ponte seguem este arquivo.

## Conexão

- Broker: EMQX Cloud Serverless, porta 8883 (TLS)
- CA: DigiCert Global Root G2 (validar o certificado, nada de `setInsecure()`)
- Usuários separados: `esp32-g7` (ESP) e `bridge-g7` (ponte). Senhas só no `.env` da ponte e no `secrets.h` do firmware
- QoS 1 em tudo. A ponte usa `clean: false` e client id fixo para receber o que chegou enquanto estava fora

## Tópicos

Prefixo `g7/central1` (`MQTT_PREFIX` no `.env`).

| tópico | sentido | retain | conteúdo |
|---|---|---|---|
| `evento` | ESP → ponte | não | um evento da central ou de uma zona |
| `estado` | ESP → ponte | sim | estado da central e das 4 zonas |
| `conexao` | ESP → ponte | sim | `online`/`offline` (LWT) e heartbeat |
| `comando` | ponte → ESP | **não** | pedido já autorizado pela ponte |
| `resposta` | ESP → ponte | não | resultado do comando, confirmado pelo FPGA |

Comando nunca vai com retain: se fosse retido, a ESP receberia de novo depois de um reset e executaria um comando antigo.

## evento

```json
{
  "event_id": "c1-000183",
  "incident_id": "c1-inc-0042",
  "seq": 183,
  "ts": "2026-12-01T22:40:11.250Z",
  "zona": 2,
  "tipo": "AL_NORMAL",
  "estado": "CONFIRMA",
  "degradado": false,
  "motivo": "RU=11 dentro de Tcorr",
  "teste": false
}
```

- `event_id`: único. Reenvio usa o mesmo id e a ponte ignora duplicado (`on conflict do nothing`)
- `incident_id`: junta a primeira evidência e a confirmação da mesma ocorrência
- `seq`: contador da ESP, salvo na NVS para não repetir depois de reset
- `ts`: ISO 8601 UTC, ou `null` se o NTP ainda não sincronizou
- `zona`: 0 = central, 1 a 4 = zonas
- `zonas`: só no `DISPARO`, lista das zonas violadas (vai no alerta)

| tipo | origem | quando |
|---|---|---|
| `EVIDENCIA` | zona | primeira evidência (RU = 01 ou 10), abre incidente |
| `AL_NORMAL` | zona | RU = 11 dentro de Tcorr |
| `AL_DEG` | zona | Tcorr expirou sem confirmar, ou F = 1 |
| `FALHA` / `FALHA_FIM` | zona | início e fim de falha de sensor |
| `ISOLADA` / `REINTEGRADA` | zona | EN = 0 / zona voltou |
| `MANUTENCAO` | zona | falha ou teste pendente |
| `TESTE_INICIO` / `TESTE_FIM` | zona | modo TESTE |
| `ARMADA` / `DESARMADA` | central | mudança de estado |
| `DISPARO` | central | atraso esgotou e a sirene ligou, gera alerta |

## estado

Publicado a cada mudança e a cada 30 s.

```json
{
  "ts": "2026-12-01T22:40:11.250Z",
  "seq": 183,
  "central": { "estado": "ARMADA", "atraso_s": 30, "display": "A", "sirene": false, "modo_degradado": false },
  "zonas": [
    { "zona": 1, "estado": "VIGIA", "al": false, "deg": false, "isolada": false, "manutencao": false, "teste": false },
    { "zona": 2, "estado": "CONFIRMA", "al": true, "deg": false, "isolada": false, "manutencao": false, "teste": false },
    { "zona": 3, "estado": "ISOLADA", "al": false, "deg": false, "isolada": true, "manutencao": false, "teste": false },
    { "zona": 4, "estado": "VIGIA", "al": false, "deg": false, "isolada": false, "manutencao": false, "teste": false }
  ]
}
```

`central.estado`: `DESARMADA`, `ARMANDO`, `ARMADA`, `ATRASO`, `DISPARO`. `display`: `A`, `d` ou `U`.

## conexao

- Ao conectar: `{"status":"online","ts":...,"rssi":-61,"fila":0}` com retain
- LWT: `{"status":"offline"}` com retain
- Heartbeat: a mesma mensagem `online` a cada 30 s
- Sem heartbeat por 90 s a ponte marca `sem_sinal` e o painel mostra a central sem contato

## comando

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

- `acao`: `ARMAR`, `ISOLAR` ou `REINTEGRAR` (com `zona` 1 a 4). `DESARMAR` existe no formato, mas a ponte recusa: o desarme é só pelo botão na casa
- `expira_em`: validade de 15 s
- A ponte só publica depois de checar login, permissão e estado atual (ex.: reintegrar só com a central desarmada)

O que a ESP faz ao receber:

1. `cmd_id` já visto (guarda os últimos 16): republica a resposta antiga e não aciona o FPGA
2. `expira_em` já passou: responde `EXPIRADO`
3. sem hora do NTP: responde `RECUSADO`, motivo `sem_relogio`
4. senão: faz o pedido ao FPGA, espera o `CMD_ACK` e responde com o estado lido

## resposta

```json
{
  "cmd_id": "6f1c2a8e-3b0e-4d61-9a54-1c4c1e0b7f22",
  "resultado": "CONFIRMADO",
  "estado_central": "ARMADA",
  "motivo": "CMD_ACK recebido",
  "ts": "2026-12-01T22:41:01.120Z"
}
```

`resultado`: `CONFIRMADO`, `RECUSADO` ou `EXPIRADO`. Sem resposta até `expira_em` + 5 s, a ponte marca `SEM_CONFIRMACAO`.

## Fila local

A ESP guarda os eventos sem PUBACK numa fila circular e reenvia ao reconectar com o mesmo `event_id`. Comando não entra na fila: se perder, vira `SEM_CONFIRMACAO` e o usuário pede de novo.
