# Alarme perimétrico G7: parte web e nuvem

Projeto Final de Sistemas Embarcados (Engenharia, Mackenzie, Prof. Newton Licciardi).
Este repositório tem tudo o que roda **fora da maquete**: o contrato MQTT com a ESP32, a ponte
que grava o histórico e envia comandos, o banco (Supabase), o painel mobile e o agente LLM.

> A central (FPGA) decide sozinha. Tudo aqui é supervisão: se a internet, a nuvem ou o agente
> caírem, o alarme local continua funcionando.

![Painel no celular](docs/painel_mobile.png)

## Arquitetura em uma linha

`ESP32 --MQTT/TLS--> HiveMQ Cloud <--> ponte Node --> Supabase <-- painel React`

Detalhes, diagramas e decisões de projeto em [docs/arquitetura.md](docs/arquitetura.md).
Tópicos e formato das mensagens em [docs/mqtt.md](docs/mqtt.md) (é o que o firmware da ESP32 precisa seguir).

## Estrutura

```
docs/                 arquitetura, contrato MQTT, roteiro de testes
supabase/
  migrations/         tabelas, trigger de incidentes, RLS, funções de estatística
  seed.sql            cadastro dos membros do grupo
  tests/              testes SQL (rodam no CI)
bridge/               ponte Node (sempre ligada)
  src/                MQTT, gravação, comandos, alertas, API HTTP, agente
  tools/              simulador da ESP32
  test/               testes unitários
web/                  painel React + Vite (mobile-first)
.github/workflows/    CI: testes da ponte, build do painel, testes do banco
```

## Como rodar (passo a passo)

Pré-requisitos: Node 20+, conta no HiveMQ Cloud e no Supabase (ambos grátis).

### 1. HiveMQ Cloud

1. No cluster, em **Access Management**, crie dois usuários: `esp32-g7` (para a ESP32) e
   `bridge-g7` (para a ponte). Senhas diferentes.
2. Anote a URL do cluster (`xxxx.s1.eu.hivemq.cloud`, porta 8883).

### 2. Supabase

1. Crie um projeto. Em **SQL Editor**, rode na ordem os arquivos de `supabase/migrations/`.
2. Em **Authentication > Providers > Email**, desative "Allow new users to sign up"
   (só o grupo entra).
3. Em **Authentication > Users**, crie um usuário para cada integrante.
4. Edite os e-mails em `supabase/seed.sql` e rode no SQL Editor.
5. Em **Project Settings > API**, copie `URL`, `anon key` e `service_role key`.

### 3. Ponte

```bash
cd bridge
cp .env.example .env      # preencha HiveMQ, Supabase e os canais de alerta
npm install
npm start
```

Deve aparecer `[mqtt] conectado` e `[api] ouvindo em http://localhost:8080`.

### 4. Painel

```bash
cd web
cp .env.example .env.local   # URL e anon key do Supabase, URL da ponte
npm install
npm run dev
```

Abra `http://localhost:5173`. Para testar no celular na mesma rede Wi-Fi, use o endereço
"Network" que o Vite mostra (e coloque esse endereço em `CORS_ORIGINS` no `.env` da ponte).

### 5. Testar sem a maquete

Com a ponte e o painel rodando, abra outro terminal:

```bash
cd bridge
npm run simulador
```

O simulador se conecta como a ESP32 e aceita comandos digitados:
`ev 2` (evidência na zona 2), `conf 2` (2º sensor confirma), `deg 3` (Tcorr expirou),
`disparo`, `falha 4`, `ok 4`, `iso 1`, `reint 1`, `teste 2`, `recusar`, `mudo`, `dup`.
Arme e desarme pelo painel e veja a resposta chegar.

### 6. Agente LLM (opcional no começo)

- **Ollama local:** instale o [Ollama](https://ollama.com), rode `ollama pull llama3.1:8b` e
  deixe `LLM_PROVIDER=ollama` no `.env`.
- **Azure OpenAI:** crie um deployment no crédito do Azure for Students e preencha as
  variáveis `AZURE_OPENAI_*` com `LLM_PROVIDER=azure`.

Pergunte na aba **Assistente**, por texto ou pelo microfone (Chrome).

## Testes

```bash
cd bridge && npm test          # validação de mensagens e texto do alerta
cd web && npm run build        # o painel compila
```

Os testes SQL (`supabase/tests/`) rodam no GitHub Actions num Postgres 16 e verificam
deduplicação, incidente único, estatísticas e RLS.

## Publicação (Azure for Students)

| Parte | Onde | Como |
|---|---|---|
| Painel | Azure Static Web Apps (Free) | Criar recurso ligado a este repositório. App location `web`, output `dist`. Colocar as variáveis `VITE_*` como secrets do workflow que o Azure gera. |
| Ponte | PC do grupo, VM B1s ou App Service B1 | Precisa ficar ligada o tempo todo (conexão MQTT). O App Service F1 não serve porque desliga por inatividade. |

## Segurança

- Nenhuma senha ou chave no repositório. Só `.env.example` com campos vazios.
- MQTT só com TLS (porta 8883) e certificado validado; usuários separados para ESP32 e ponte.
- O navegador nunca recebe a senha do broker nem a `service_role` do Supabase.
- Leitura do banco protegida por RLS (só membros cadastrados).
- Todo comando passa pela ponte, que confere o login, exige senha no desarme, gera `cmd_id`
  e validade curta (15 s). A ESP32 confere de novo e o FPGA confirma.

## Onde cada requisito do enunciado está

| Requisito | Onde |
|---|---|
| MQTT com TLS e autenticação, QoS 1 | `docs/mqtt.md`, `bridge/src/mqtt.js` |
| `event_id`, deduplicação, fila local | `docs/mqtt.md`, `eventos.event_id unique`, `bridge/src/eventos.js` |
| Comando com estado-alvo, validade, `cmd_id`, resposta do FPGA | `bridge/src/comandos.js`, tabela `comandos` |
| Pedido repetido devolve o resultado conhecido | `client_req_id` (ponte) e `cmd_id` (ESP32, ver `docs/mqtt.md`) |
| Histórico com event_id, incident_id, sequência, horários, zona, tipo, estado, degradação, motivo, TESTE | tabela `eventos` |
| Confirmação do 2º sensor atualiza o mesmo incidente | trigger `evento_atualiza_incidente` |
| Alerta em mais de um canal com as zonas violadas | `bridge/src/alertas.js` (e-mail, Telegram, WhatsApp) |
| Painel: arme/desarme, 4 zonas, conexão, última atualização, isolamento, manutenção, dado recente × antigo | `web/src/pages/Painel.jsx` |
| Rede indisponível no painel | LWT + heartbeat, `web/src/components/Conexao.jsx` |
| Estatísticas calculadas pelo backend (`consultar_eventos`, `calcular_estatisticas`) | `supabase/migrations/..._estatisticas.sql` |
| Agente que consulta e só propõe; backend valida | `bridge/src/agente.js`, `web/src/pages/Assistente.jsx` |
| Texto e voz na mesma aplicação autenticada | `Assistente.jsx` (Web Speech API) → `/api/agente` |

## Grupo G7

| Integrante | Responsabilidade |
|---|---|
| _preencher_ | _preencher_ |
