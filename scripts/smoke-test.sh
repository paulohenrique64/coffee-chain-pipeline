#!/usr/bin/env bash
# Smoke test de ponta a ponta contra o gateway publicado.
# Fluxo: health -> dependências -> login INSPECTOR -> cria safra -> login BUYER -> consulta a safra.
# Uso: ./scripts/smoke-test.sh [URL_BASE_DA_API]   (padrão: http://localhost/api)
set -euo pipefail

API="${1:-http://localhost/api}"
TENTATIVAS="${TENTATIVAS:-40}"

json() { python3 -c "import sys,json; d=json.load(sys.stdin); print($1)"; }

echo "==> Aguardando $API/health/dependencies"
for i in $(seq 1 "$TENTATIVAS"); do
  if curl -fsS "$API/health/dependencies" 2>/dev/null | grep -q '"blockchain":"ok"'; then
    break
  fi
  [ "$i" = "$TENTATIVAS" ] && { echo "Dependências não ficaram saudáveis"; curl -sS "$API/health/dependencies" || true; exit 1; }
  sleep 3
done
curl -fsS "$API/health/dependencies"; echo

login() {
  curl -fsS -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"email\":\"$1\",\"password\":\"pass123\"}" | json 'd["token"]'
}

echo "==> Login como INSPECTOR (usuário do seed)"
TOKEN_INSPECTOR="$(login janedoe@example.com)"

echo "==> Registrando safra"
SAFRA_ID="$(curl -fsS -X POST "$API/safra" \
  -H "Authorization: Bearer $TOKEN_INSPECTOR" -H 'Content-Type: application/json' \
  -d '{"farm_name":"Fazenda Smoke Test","location":"Lavras - MG","harvest_date":"2026-06-01",
       "coffee_variety":"Bourbon Amarelo","altitude":"950m","coffee_bags":42,
       "processing_method":"Natural","certifications":[{"name":"Orgânico"}],"notes":"pipeline"}' \
  | json 'd["data"]["data"]["id"] if "data" in d["data"] else d["data"]["id"]')"
echo "Safra criada: $SAFRA_ID"

echo "==> Login como BUYER e consulta da safra"
TOKEN_BUYER="$(login johndoe@example.com)"
curl -fsS "$API/safra/$SAFRA_ID" -H "Authorization: Bearer $TOKEN_BUYER" | grep -q "Fazenda Smoke Test"

echo "SMOKE TEST OK"
