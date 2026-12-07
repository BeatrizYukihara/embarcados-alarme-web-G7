#!/bin/bash
# atualiza ponte e painel na vm
# uso: ./deploy/atualizar.sh [commit]   (sem commit usa a main)
set -e
cd "$(dirname "$0")/.."

# se o node veio do nvm, ssh sem terminal nao carrega o PATH
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"

# no deploy pelo github o commit chega pelo ssh (chave com command= no authorized_keys)
alvo="${1:-${SSH_ORIGINAL_COMMAND:-origin/main}}"
if [ "$alvo" != origin/main ] && ! [[ "$alvo" =~ ^[0-9a-f]{40}$ ]]; then
  echo "commit invalido: $alvo"
  exit 1
fi

exec 9>/tmp/g7-deploy.lock
flock -n 9 || { echo "ja tem um deploy rodando"; exit 1; }

git fetch -q origin main
if [ "$alvo" != origin/main ] && ! git merge-base --is-ancestor "$alvo" origin/main; then
  echo "commit nao esta na main: $alvo"
  exit 1
fi
git reset -q --hard "$alvo"

# builda o painel antes de mexer na ponte, se falhar nada muda no ar
cd web
npm ci --no-audit --no-fund
npm run build
cd ..

cd bridge
npm ci --omit=dev --no-audit --no-fund
pm2 restart ponte
cd ..

sudo rm -rf /var/www/g7-painel/*
sudo cp -r web/dist/* /var/www/g7-painel/

echo "ok: $(git log -1 --format='%h %s')"
