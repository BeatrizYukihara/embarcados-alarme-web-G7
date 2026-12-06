#!/bin/bash
# atualiza ponte e painel na vm com o que esta na main
set -e
cd "$(dirname "$0")/.."

git fetch origin
git reset --hard origin/main

cd bridge
npm ci --omit=dev
pm2 restart ponte
cd ..

cd web
npm ci
npm run build
sudo rm -rf /var/www/g7-painel/*
sudo cp -r dist/* /var/www/g7-painel/
cd ..

echo "ok: $(git log -1 --format='%h %s')"
