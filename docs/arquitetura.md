# Arquitetura da parte web/nuvem

```mermaid
flowchart LR
  subgraph Maquete
    FPGA[Basys 3<br/>MEF central + 4 zonas] <-- GPIO 3,3 V --> ESP[ESP32]
  end
  ESP -- MQTT/TLS 8883<br/>QoS 1 --> HMQ[(HiveMQ Cloud)]
  HMQ -- evento/estado/resposta/conexao --> BR[Ponte Node<br/>bridge/]
  BR -- comando (QoS 1, sem retain) --> HMQ
  BR -- service_role --> SB[(Supabase<br/>Postgres + Auth + Realtime)]
  BR -- e-mail / Telegram / WhatsApp --> USR((Usuário))
  WEB[Painel React<br/>web/] -- login + leitura (RLS) + Realtime --> SB
  WEB -- POST /api/comandos<br/>JWT do Supabase --> BR
  WEB -- /api/agente --> BR
  BR -- tool calling --> LLM[Ollama local<br/>ou Azure OpenAI]
```

## Quem faz o quê

| Bloco | Responsabilidade | Onde roda |
|---|---|---|
| FPGA | Decide. Alarme local funciona sem rede. | Maquete |
| ESP32 | Ponte GPIO ↔ MQTT, fila local, valida `cmd_id`/validade, watchdog. | Maquete |
| HiveMQ Cloud | Broker MQTT com TLS e usuário/senha. | Nuvem (plano free) |
| Ponte (`bridge/`) | Único cliente "de servidor" do broker. Grava eventos com deduplicação, mantém estado atual, dispara alertas, **autoriza e emite comandos**, calcula estatísticas e roda o agente. | PC do grupo (dev) ou Azure |
| Supabase | Histórico, incidentes, estado atual, comandos, usuários (Auth), Realtime para o painel. | Nuvem (plano free) |
| Painel (`web/`) | Interface mobile-first. Só lê o banco e envia **intenções** para a ponte. | Azure Static Web Apps (free) |
| Agente LLM | Interpreta texto/voz, chama `consultar_eventos` e `calcular_estatisticas`, e no máximo **propõe** arme/desarme. | Ollama no PC ou Azure OpenAI |

## Decisões que precisam ser defendidas na arguição

1. **O painel não fala MQTT.** Assim a senha do broker nunca vai para o navegador, e todo
   comando passa por um ponto que autentica o usuário (JWT do Supabase), aplica regras e
   registra quem pediu. Isso atende "separe os acessos do dispositivo e do usuário".
2. **A LLM não tem poder de decisão.** Ela só devolve uma proposta (`propor_comando`). A
   execução exige o usuário confirmar no painel, e o desarme exige reautenticação. A ponte
   valida, gera `cmd_id` e validade. A ESP valida de novo. O FPGA tem a palavra final.
3. **Idempotência em todas as pontas.**
   - Evento: `event_id` único no banco (`ON CONFLICT DO NOTHING`).
   - Incidente: evidência e confirmação do 2º sensor compartilham `incident_id`, então a
     contagem de disparos não dobra.
   - Comando: `client_req_id` no pedido do painel (duplo clique não gera 2 comandos) e
     `cmd_id` na ESP (comando repetido devolve o resultado já conhecido).
4. **Comando com validade curta e sem retain.** Depois de queda de Wi-Fi ou reset da ESP,
   nada antigo é executado.
5. **Dado recente × antigo.** Toda informação no painel mostra a idade (`há 12 s`). Passou
   de 60 s sem atualização, o cartão fica cinza com o aviso "dado antigo".
6. **Rede indisponível aparece.** LWT do MQTT (`offline`) + timeout de heartbeat (90 s) na ponte.

## Fluxo de um comando

```mermaid
sequenceDiagram
  participant U as Painel
  participant B as Ponte
  participant DB as Supabase
  participant M as HiveMQ
  participant E as ESP32
  participant F as FPGA
  U->>B: POST /api/comandos {acao, client_req_id} + JWT
  B->>B: valida JWT, regras, reautenticação (desarme)
  B->>DB: insert comandos (PENDENTE, expira_em = agora+15s)
  B->>M: publish comando (QoS 1)
  M->>E: comando
  E->>E: cmd_id novo? dentro da validade?
  E->>F: ARM_REQ / DISARM_REQ
  F-->>E: CMD_ACK + estado
  E->>M: resposta {CONFIRMADO|RECUSADO}
  M->>B: resposta
  B->>DB: update comandos.status
  DB-->>U: Realtime: confirmado / recusado
  Note over B,DB: Sem resposta até expira_em+5s → SEM_CONFIRMACAO
```

## Hospedagem e limites (registrar no relatório)

| Serviço | Plano | Limite relevante |
|---|---|---|
| HiveMQ Cloud Serverless | Free | 100 conexões, 10 GB/mês de tráfego |
| Supabase | Free | 500 MB de banco, projeto pausa após 7 dias sem uso |
| Azure Static Web Apps | Free | 100 GB/mês de banda |
| Ponte | PC do grupo (custo zero) ou Azure App Service B1 (~US$ 13/mês do crédito) | O plano F1 do App Service não tem *Always On* e derruba a conexão MQTT; por isso B1 ou uma VM B1s (750 h/mês grátis no Azure for Students) |

Confira os números nas páginas dos serviços antes de entregar: planos mudam.
