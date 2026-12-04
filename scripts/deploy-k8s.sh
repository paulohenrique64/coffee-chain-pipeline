#!/usr/bin/env bash
# Faz o deploy do coffee-chain no cluster apontado pelo kubectl (ex.: kind).
# Uso: ./scripts/deploy-k8s.sh [TAG]      (padrão: conteúdo do arquivo VERSION)
#   GHCR_USER / GHCR_TOKEN (opcionais): cria o imagePullSecret ghcr-cred para imagens privadas.
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="${1:-$(cat VERSION)}"
NS=coffee-chain
INGRESS_NGINX_VERSION="${INGRESS_NGINX_VERSION:-controller-v1.15.1}"

echo "==> Ingress controller (ingress-nginx $INGRESS_NGINX_VERSION)"
kubectl apply -f "https://raw.githubusercontent.com/kubernetes/ingress-nginx/${INGRESS_NGINX_VERSION}/deploy/static/provider/kind/deploy.yaml"
kubectl -n ingress-nginx wait --for=condition=ready pod \
  -l app.kubernetes.io/component=controller --timeout=120s

echo "==> Namespace e segredos (gerados localmente, nunca versionados)"
kubectl apply -f k8s/namespace.yaml
[ -f .env ] || ./scripts/gerar-chaves.sh
grep -q '^POSTGRES_PASSWORD=' .env || echo "POSTGRES_PASSWORD=$(openssl rand -hex 16)" >> .env
kubectl -n "$NS" create secret generic coffee-chain-secrets --from-env-file=.env \
  --dry-run=client -o yaml | kubectl apply -f -
if [ -n "${GHCR_TOKEN:-}" ]; then
  kubectl -n "$NS" create secret docker-registry ghcr-cred --docker-server=ghcr.io \
    --docker-username="${GHCR_USER:?defina GHCR_USER}" --docker-password="$GHCR_TOKEN" \
    --dry-run=client -o yaml | kubectl apply -f -
fi

echo "==> Admission webhook do Ingress"
timeout 120s bash -c \
  "until kubectl apply --dry-run=server -n '$NS' -f k8s/ingress.yaml >/dev/null 2>&1; do sleep 2; done"

echo "==> Aplicando manifestos com a tag $TAG"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cp k8s/*.yaml "$tmp/"
sed -i "s/newTag: .*/newTag: \"$TAG\"/" "$tmp/kustomization.yaml"
kubectl apply -k "$tmp"

echo "==> Aguardando rollouts"
kubectl -n "$NS" rollout status statefulset/auth-postgres --timeout=180s
kubectl -n "$NS" rollout status statefulset/blockchain-postgres --timeout=180s
for d in auth-ms blockchain-ms gateway frontend; do
  kubectl -n "$NS" rollout status "deploy/$d" --timeout=300s
done
kubectl -n "$NS" get pods,svc,ingress
