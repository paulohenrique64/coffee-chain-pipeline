#!/usr/bin/env bash
# Gera o par de chaves RS256 usado pelo auth-ms para assinar os JWT.
# Saída: arquivo .env na raiz (ignorado pelo git), lido automaticamente pelo docker compose.
#   JWT_PRIVATE_KEY / JWT_PUBLIC_KEY = PEM codificado em base64 (uma linha).
# Uso: ./scripts/gerar-chaves.sh [arquivo-destino]   (padrão: .env)
set -euo pipefail

destino="${1:-.env}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$tmp/private.pem" 2>/dev/null
openssl rsa -in "$tmp/private.pem" -pubout -out "$tmp/public.pem" 2>/dev/null

{
  echo "JWT_PRIVATE_KEY=$(base64 -w0 "$tmp/private.pem")"
  echo "JWT_PUBLIC_KEY=$(base64 -w0 "$tmp/public.pem")"
} > "$destino"

chmod 600 "$destino"
echo "Chaves geradas em $destino"
