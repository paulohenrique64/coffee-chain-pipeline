<div align="center">
  <img src="/frontend/assets/logo.png" alt="CoffeeChain Logo" width="200"/>
</div>

# coffee-chain-pipeline

![CI/CD](https://github.com/paulohenrique64/coffee-chain-pipeline/actions/workflows/ci-cd.yml/badge.svg)

Trabalho final de **DevOps (GCC270 — UFLA)**: pipeline CI/CD (teste → build → deploy), manifestos
Kubernetes e job Nomad para uma aplicação em microsserviços.

## Sobre a base

A aplicação usada como base é o [**coffee-chain**](https://github.com/isaccunha/coffee-chain), um sistema
de rastreabilidade de safras de café com blockchain, desenvolvido por alunos da UFLA, do qual fui
contribuidor ([@paulohenrique64](https://github.com/paulohenrique64)). Nele, inspetores registram safras e
compradores consultam o histórico e a procedência.

Este repositório parte desse código e acrescenta a parte de DevOps: testes automatizados, imagens
endurecidas, pipeline de CI/CD, publicação no GHCR e deploy em Kubernetes e Nomad.

<div align="center">
  <img src="/frontend/assets/gif-coffee-chain.gif" alt="CoffeeChain Demo" width="500"/>
</div>

## O que foi adicionado

Versão atual em [`VERSION`](VERSION).

| Item | Onde |
|---|---|
| Pipeline CI/CD | [`.github/workflows/ci-cd.yml`](.github/workflows/ci-cd.yml) |
| Manifestos Kubernetes | [`k8s/`](k8s/) |
| Job Nomad | [`nomad/coffee-chain.nomad.hcl`](nomad/coffee-chain.nomad.hcl) |
| Scripts (chaves, deploy, smoke test) | [`scripts/`](scripts/) |
| Imagens publicadas | `ghcr.io/paulohenrique64/coffee-chain-pipeline/{auth-ms,gateway,blockchain-ms,frontend}` |

## Arquitetura

```mermaid
flowchart LR
    browser(["Navegador"]) -->|":80"| proxy["Proxy reverso<br/>Traefik / Ingress"]
    proxy -->|"/"| fe["frontend<br/>React + nginx"]
    proxy -->|"/api"| gw["gateway<br/>Flask"]
    gw -->|login / register| auth["auth-ms<br/>NestJS"]
    gw -->|safras| bc["blockchain-ms<br/>Flask"]
    gw & bc -.->|chave pública| auth
    auth --> pga[("PostgreSQL<br/>usuários")]
    bc --> pgb[("PostgreSQL<br/>logs")]
    bc --> vol[("Volume<br/>ledger")]
```

| Serviço | Stack | Papel |
|---|---|---|
| `frontend` | React 18 + TypeScript + Vite, servido por nginx | Interface web |
| `gateway` | Flask + Pydantic + Gunicorn | Entrada única da API (`/api`), valida entrada e token |
| `auth-ms` | NestJS + Prisma + PostgreSQL | Cadastro, login e emissão de JWT RS256 (único com a chave privada) |
| `blockchain-ms` | Flask + Gunicorn + SQLAlchemy | Registra safras, minera blocos (lote mínimo de 2), aplica os papéis e grava logs de auditoria |

Gateway e blockchain-ms validam o JWT localmente com a chave pública do auth-ms. Papéis:
`INSPECTOR` cria safras e valida a cadeia; `BUYER` só consulta.

## Como rodar

**Pré-requisitos:** Docker 24+ e Compose v2, `openssl`, `python3`. Para Kubernetes: `kind` 0.20+ e
`kubectl` 1.28+. Para Nomad: `nomad` 1.9+.

### Docker Compose

```bash
./scripts/gerar-chaves.sh      # gera o par RS256 do JWT em .env (ignorado pelo git)
docker compose up -d --build
./scripts/smoke-test.sh        # login, cria e consulta uma safra via http://localhost/api
```

Frontend em <http://localhost>. Usuários de exemplo: `janedoe@example.com` (INSPECTOR) e
`johndoe@example.com` (BUYER), senha `pass123`.

Para parar: `docker compose down` (libera a porta 80 usada também pelo kind).

### Kubernetes (kind)

```bash
kind create cluster --config k8s/kind-config.yaml
./scripts/deploy-k8s.sh        # ingress-nginx + Secret + kubectl apply -k + rollout status
./scripts/smoke-test.sh http://localhost/api
```

As imagens são públicas no GHCR, não é preciso login. Para remover: `kind delete cluster --name coffee-chain`.

### Nomad

```bash
ip route get 1.1.1.1           # mostra a interface (dev) e o IP (src) da máquina
sudo nomad agent -dev -bind=0.0.0.0 -network-interface=<interface> &
./scripts/deploy-nomad.sh      # Nomad Variables + nomad job run
./scripts/smoke-test.sh http://<ip>:5002/api
```

Para remover: `nomad job stop -purge coffee-chain` e encerre o agente.

Os scripts de deploy usam a tag do `VERSION` por padrão; passe outra como argumento (ex.: `sha-abc1234`).

### Testes

```bash
(cd gateway    && pip install -r requirements-dev.txt && python -m pytest)
(cd blockchain && pip install -r requirements-dev.txt && python -m pytest)
(cd auth-ms    && npm ci --legacy-peer-deps && npx jest)
```

## Pipeline CI/CD

```mermaid
flowchart LR
    tp["test-python<br/>pytest"] --> build
    ta["test-auth<br/>Jest"] --> build
    build["build<br/>4 imagens"] -->|push| ghcr[("GHCR")]
    build --> k8s["deploy-k8s<br/>kind + smoke test"]
    build --> nomad["deploy-nomad<br/>nomad -dev + smoke test"]
```

| Job | O que faz |
|---|---|
| `test-python`, `test-auth` | pytest (gateway, blockchain) e Jest (auth-ms) |
| `build` | Build das 4 imagens com cache do GHA; publica no GHCR com as tags `VERSION` e `sha-<commit>` |
| `deploy-k8s` | Cria um cluster kind no runner, aplica `k8s/` com a tag `sha-<commit>` e roda o smoke test |
| `deploy-nomad` | Sobe `nomad agent -dev` no runner, roda o job e faz o smoke test no gateway |

- Pull request roda teste e build sem publicar. Push na `main` roda tudo. Execuções em
  [Actions](https://github.com/paulohenrique64/coffee-chain-pipeline/actions/workflows/ci-cd.yml).
- Os deploys são **efêmeros**: acontecem dentro do runner do GitHub Actions para validar a entrega e
  somem ao fim do job. Não há ambiente público; o que fica são as imagens no GHCR.
- Nenhum segredo é versionado: chaves JWT e senha do banco são geradas no job e viram Secret (K8s) ou
  Nomad Variable.
- Imagens multi-stage, com dependências pelo lockfile e usuário sem privilégios.

## Deploy

**Kubernetes ([`k8s/`](k8s/)):** Postgres em StatefulSets com PVC; auth-ms com initContainer que espera
o banco; blockchain-ms com 1 réplica e estratégia `Recreate` (ledger em PVC); gateway com 2 réplicas e
probes de readiness/liveness; Ingress roteando `/api` → gateway e `/` → frontend. Tudo com
`requests`/`limits`, aplicado via Kustomize.

**Nomad ([`nomad/`](nomad/)):** um job com 5 grupos (2 Postgres, auth-ms, blockchain-ms, gateway), service
discovery nativo, segredos em Nomad Variables, health checks e `update` com `auto_revert`. O frontend
fica de fora; a API é exposta em `:5002/api`.

## API

Todas as rotas ficam sob `/api` no gateway.

```bash
GET  /api/health
GET  /api/health/dependencies

POST /api/auth/login
POST /api/auth/register
GET  /api/auth/verify

POST /api/safra                  # INSPECTOR
GET  /api/safra/<id>             # INSPECTOR, BUYER
GET  /api/safra/<id>/history     # INSPECTOR, BUYER
GET  /api/safra/validate         # INSPECTOR
GET  /api/safra/logs/creation    # INSPECTOR, BUYER
GET  /api/safra/logs/access      # INSPECTOR, BUYER
GET  /api/safra/user/stats       # INSPECTOR, BUYER
```
