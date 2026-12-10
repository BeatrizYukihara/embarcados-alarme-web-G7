# Alarme perimétrico G7 - web

Parte de nuvem do projeto final de Sistemas Embarcados (Mackenzie): ponte MQTT, banco e painel.
O hardware (VHDL, IPs, firmware da ESP32 e maquete) fica em [embarcados-alarme-hardware-G7](https://github.com/BeatrizYukihara/embarcados-alarme-hardware-G7).

```mermaid
flowchart LR
  F[Basys 3<br>central] <-- UART --> E[ESP32]
  E <-- MQTT/TLS QoS 1 --> B[EMQX Cloud]
  B <--> P[ponte Node<br>VM Azure]
  P --> S[(Supabase<br>histórico)]
  P --> A[alertas<br>e-mail / WhatsApp]
  W[painel React] -- login --> S
  W -- comandos /api --> P
  L[agente LLM] -. só propõe .-> P
```

O painel não fala MQTT: os comandos vão para a ponte, que confere login, senha e validade (15 s) antes de publicar. O FPGA confirma ou recusa cada comando, e desarme pelo app é sempre recusado.

## Pastas

- `bridge/` - ponte: assina os tópicos MQTT, grava no Supabase, manda os alertas (e-mail e WhatsApp) e recebe os comandos do painel em `/api`
- `web/` - painel (React + Vite)
- `supabase/` - migrations, funções e testes do banco
- `docs/mqtt.md` - tópicos e mensagens entre a ESP32 e a ponte
- `deploy/` - config da VM na Azure (Caddy, pm2 e script de atualização)

## Painel

<p>
<img src="docs/painel/02_painel_armada.png" width="230">
<img src="docs/painel/03_painel_alarme_disparado.png" width="230">
<img src="docs/painel/05_historico_eventos.png" width="230">
</p>

Outras telas (login, zona degradada, estatísticas e assistente) em `docs/painel/`.

## Rodar local

```bash
cd bridge
cp .env.example .env    # colocar usuario/senha do broker, chaves do supabase e senha do e-mail
npm install
npm start

cd ../web
cp .env.example .env.local    # url e chave anon do supabase
npm install
npm run dev
```

Não rodar a ponte local junto com a da VM, as duas usam o mesmo client id no broker.

## Deploy

Ponte e painel rodam numa VM Ubuntu na Azure. O Caddy serve o painel em `/` e passa `/api` para a ponte, que roda no pm2.
Painel: https://172-183-64-92.sslip.io

Primeira vez na VM (Node 20, pm2 e Caddy já instalados):

```bash
git clone https://github.com/BeatrizYukihara/embarcados-alarme-web-G7.git
cd embarcados-alarme-web-G7
cp bridge/.env.example bridge/.env    # mesmas chaves do .env da ponte
sudo cp deploy/Caddyfile /etc/caddy/Caddyfile && sudo systemctl reload caddy
sudo mkdir -p /var/www/g7-painel
pm2 start deploy/ecosystem.config.cjs && pm2 save
./deploy/atualizar.sh
```

Para atualizar depois: `./deploy/atualizar.sh`.

Deploy pelo GitHub Actions (`.github/workflows/deploy.yml`): depois do CI passar na main, roda o `atualizar.sh` na VM por ssh. Só é automático com a variável `DEPLOY_AUTOMATICO=true` no repo; sem ela, rodar manual em Actions > Deploy > Run workflow. Precisa dos secrets `VM_SSH_KEY` e `VM_KNOWN_HOSTS`, e a chave pública na VM com `command="/home/embarcados_g7/embarcados-alarme-web-G7/deploy/atualizar.sh",restrict` no `authorized_keys`.

O banco é criado aplicando os arquivos de `supabase/migrations` em ordem no SQL Editor do Supabase.
