#!/usr/bin/env bash
# Faz o deploy do coffee-chain no Nomad apontado por NOMAD_ADDR (padrão: agente local).
# Uso: ./scripts/deploy-nomad.sh [TAG]     (padrão: conteúdo do arquivo VERSION)
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="${1:-$(cat VERSION)}"
export NOMAD_ADDR="${NOMAD_ADDR:-http://127.0.0.1:4646}"

echo "==> Segredos em Nomad Variables (nomad/jobs/coffee-chain)"
[ -f .env ] || ./scripts/gerar-chaves.sh
grep -q '^POSTGRES_PASSWORD=' .env || echo "POSTGRES_PASSWORD=$(openssl rand -hex 16)" >> .env
set -a; . ./.env; set +a
nomad var put -force nomad/jobs/coffee-chain \
  JWT_PRIVATE_KEY="$JWT_PRIVATE_KEY" JWT_PUBLIC_KEY="$JWT_PUBLIC_KEY" \
  POSTGRES_PASSWORD="$POSTGRES_PASSWORD" >/dev/null

echo "==> nomad job run (tag $TAG)"
nomad job validate -var "versao=$TAG" nomad/coffee-chain.nomad.hcl
nomad job run -var "versao=$TAG" nomad/coffee-chain.nomad.hcl

nomad job status coffee-chain
nomad service list
