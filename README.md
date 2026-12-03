<div align="center">
  <img src="/frontend/assets/logo.png" alt="CoffeeChain Logo" width="200"/>
</div>

# coffee-chain

Repositório para o ground-breaking, job-getter, interviewer-impresser "coffee-chain", a solução de alunos da UFLA para a rastreabilidade embutida em plantio de café no Brasil.

<div align="center">
  <img src="/frontend/assets/gif-coffee-chain.gif" alt="CoffeeChain Demo" width="500"/>
</div>

---

![CI/CD](https://github.com/paulohenrique64/coffee-chain-pipeline/actions/workflows/ci-cd.yml/badge.svg)

> Trabalho final de **DevOps (GCC270 — UFLA)**: microsserviços com pipeline CI/CD (teste → build → deploy),
> manifestos Kubernetes e job Nomad. Versão atual: ver [`VERSION`](VERSION).

| Item | Onde |
|---|---|
| Pipeline CI/CD | [`.github/workflows/ci-cd.yml`](.github/workflows/ci-cd.yml) |
| Manifestos Kubernetes | [`k8s/`](k8s/) |
| Job Nomad | [`nomad/coffee-chain.nomad.hcl`](nomad/coffee-chain.nomad.hcl) |
| Scripts (chaves, deploy, smoke test) | [`scripts/`](scripts/) |
| Imagens publicadas | `ghcr.io/paulohenrique64/coffee-chain-pipeline/{auth-ms,gateway,blockchain-ms,frontend}` |

## Como rodar

### Pré-requisitos

- Docker 24+ e Docker Compose v2
- `openssl` e `python3` (usados pelos scripts)
- Para Kubernetes: `kind` 0.20+ e `kubectl` 1.28+ · Para Nomad: `nomad` 1.9+

### 1. Docker Compose (desenvolvimento)

```bash
./scripts/gerar-chaves.sh      # gera o par RS256 do JWT em .env (ignorado pelo git)
docker compose up -d --build
./scripts/smoke-test.sh        # login, cria e consulta uma safra via http://localhost/api
```

Frontend em <http://localhost>. Usuários de exemplo (seed): `janedoe@example.com` (INSPECTOR) e
`johndoe@example.com` (BUYER), senha `pass123`.

### 2. Kubernetes (kind)

```bash
kind create cluster --config k8s/kind-config.yaml
./scripts/deploy-k8s.sh        # ingress-nginx + Secret + kubectl apply -k + rollout status (tag = VERSION)
./scripts/smoke-test.sh http://localhost/api
```

As imagens vêm do GHCR. Se os pacotes estiverem privados, exporte `GHCR_USER` e `GHCR_TOKEN`
(token com `read:packages`) antes do deploy para criar o `imagePullSecret`.

### 3. Nomad

```bash
sudo nomad agent -dev -bind=0.0.0.0 -network-interface=<sua-interface> &   # ex.: eth0
./scripts/deploy-nomad.sh      # Nomad Variables + nomad job run (tag = VERSION)
./scripts/smoke-test.sh http://<ip-da-interface>:5002/api
```

## Pipeline CI/CD

```mermaid
flowchart LR
    tp["test-python<br/>pytest: gateway, blockchain"] --> build
    ta["test-auth<br/>Jest: auth-ms"] --> build
    build["build (matrix)<br/>4 imagens"] -->|push| ghcr[("GHCR<br/>tags sha-commit e VERSION")]
    build --> k8s["deploy-k8s<br/>kind + smoke test"]
    build --> nomad["deploy-nomad<br/>nomad -dev + smoke test"]
    ghcr -.->|pull| k8s
    ghcr -.->|pull| nomad
```

| Etapa | Job | O que faz |
|---|---|---|
| Teste | `test-python`, `test-auth` | pytest (gateway, blockchain) e Jest (auth-ms), nas mesmas versões de Python/Node das imagens |
| Build | `build` (matrix) | `docker/build-push-action` com cache do GHA; publica no GHCR com a tag do `VERSION` e a tag imutável `sha-<commit>` |
| Deploy | `deploy-k8s` | sobe um cluster kind no runner, aplica `k8s/` com a tag `sha-<commit>`, espera os rollouts e roda o smoke test pelo Ingress |
| Deploy | `deploy-nomad` | sobe `nomad agent -dev` no runner, grava segredos em Nomad Variables, `nomad job run` e smoke test no gateway |

- **Pull request:** roda teste e build (sem publicar). **Push na `main`:** teste → build/push → deploy.
- **Deploy efêmero:** os dois deploys acontecem dentro do runner do GitHub Actions (cluster kind e agente
  Nomad em modo dev criados no próprio job) e servem para validar a entrega de ponta a ponta. Não há
  ambiente público: o runner é descartado ao fim do job. O que persiste são as imagens no GHCR, que
  podem ser implantadas em qualquer cluster com os mesmos manifestos e scripts.
- **Segredos:** nenhum segredo versionado. As chaves JWT e a senha do banco são geradas no próprio job
  (`scripts/gerar-chaves.sh`) e entram como Secret (K8s) ou Nomad Variable. O GHCR usa o `GITHUB_TOKEN`.
- **Build once, deploy many:** os dois deploys usam exatamente a imagem `sha-<commit>` publicada no build.
- **Imagens:** Dockerfiles multi-stage (o estágio final leva só o artefato: `dist`/venv/bundle estático),
  dependências instaladas pelo lockfile (`npm ci`), versões suportadas (Node 22, Python 3.11) e usuário
  sem privilégios (UID numérico; no K8s, `securityContext.runAsNonRoot: true`). O frontend roda em
  `nginx-unprivileged` na porta 8080.

## Deploy

### Kubernetes (`k8s/`)

| Arquivo | Objetos |
|---|---|
| `namespace.yaml`, `configmap.yaml` | Namespace `coffee-chain` e configuração não sensível (`envFrom`) |
| `postgres-auth.yaml`, `postgres-blockchain.yaml` | StatefulSet + Service headless, `volumeClaimTemplates`, probes `pg_isready` |
| `auth-ms.yaml` | Deployment (initContainer espera o banco, startup/readiness/liveness), Service |
| `blockchain-ms.yaml` | Deployment com 1 réplica e `Recreate` (estado em disco), PVC, Service |
| `gateway.yaml` | Deployment com 2 réplicas, readiness em `/api/health/dependencies`, liveness em `/api/health` |
| `frontend.yaml`, `ingress.yaml` | nginx com o React; Ingress `/api` → gateway e `/` → frontend |
| `kustomization.yaml` | junta tudo e define a tag das imagens |

Todos os containers têm `requests`/`limits`. O Secret real (`coffee-chain-secrets`) é criado pelo script; `secret.example.yaml` mostra só o formato.

```mermaid
flowchart LR
    user(["Navegador"]) --> ing["Ingress (ingress-nginx)"]
    subgraph ns["namespace coffee-chain"]
        ing -->|"/"| fe["frontend<br/>Deployment x1"]
        ing -->|"/api"| gw["gateway<br/>Deployment x2"]
        gw --> auth["auth-ms<br/>Deployment x1"]
        gw --> bc["blockchain-ms<br/>Deployment x1 (Recreate)"]
        bc -->|chave pública| auth
        auth --> pga[("auth-postgres<br/>StatefulSet + PVC")]
        bc --> pgb[("blockchain-postgres<br/>StatefulSet + PVC")]
        bc --> pvc[("PVC<br/>ledger")]
        cm[/"ConfigMap + Secret"/] -.-> gw & auth & bc
    end
```

### Nomad (`nomad/coffee-chain.nomad.hcl`)

Um job `service` com 5 grupos (2 PostgreSQL, auth-ms, blockchain-ms, gateway), driver `docker`, descoberta de
serviços nativa (`provider = "nomad"` + `nomadService` nos templates), health checks HTTP/TCP, segredos em
Nomad Variables (`nomadVar`), `update` com `auto_revert`, `restart` com retentativas e `resources` em todas as tasks.
A tag da imagem entra por `-var versao=...`. O frontend fica de fora do Nomad (a API do job é exposta em `:5002/api`).

```mermaid
flowchart LR
    client(["Cliente HTTP"]) -->|":5002/api"| gw
    subgraph job["job coffee-chain (driver docker)"]
        gw["group gateway"] --> auth["group auth-ms"]
        gw --> bc["group blockchain-ms"]
        bc -->|chave pública| auth
        auth --> pga[("group auth-postgres")]
        bc --> pgb[("group blockchain-postgres")]
    end
    vars[/"Nomad Variables<br/>nomad/jobs/coffee-chain"/] -.->|nomadVar| job
    disc[/"Service discovery<br/>provider = nomad"/] -.->|nomadService| job
```

---

## Features

- **Autenticação JWT (RS256)**: login com tokens assinados pelo auth-ms
- **Gateway API**: ponto único de entrada da API, com validação de entrada centralizada
- **Blockchain**: registro imutável de safras, com mineração automática
- **Rastreamento completo**: histórico e logs de criação/acesso das safras
- **Controle por papéis**: `INSPECTOR` registra safras, `BUYER` consulta
- **Interface web**: frontend em React + TypeScript
- **Microsserviços**: cada serviço com sua imagem, banco e deploy independentes

---

## Problema e Motivação

A rastreabilidade de safras é um desafio recorrente na cadeia do agronegócio. Inspetores precisam registrar certificações e informações das lavouras de forma confiável, enquanto compradores dependem desses dados para validar a qualidade e a procedência do produto.

Hoje, esse processo costuma ser fragmentado, sujeito a erros humanos, difícil de auditar e vulnerável a alterações. Isso gera insegurança, risco de fraude e perda de competitividade internacional — especialmente em mercados onde a rastreabilidade é exigência legal ou comercial.

O projeto **CoffeeChain** resolve essa dor oferecendo:

- Registro imutável das informações da safra via blockchain
- Consulta simplificada por compradores e inspetores
- Indicação clara se os dados ainda estão pendentes ou já minerados
- Validação de tokens em cada microsserviço, sem chamar o auth-ms a cada requisição

---

## Relevância do Problema

O mercado internacional exige cada vez mais transparência, certificações e rastreabilidade do café. Segundo o [CBI](https://www.cbi.eu/market-information/coffee/certified-coffee/market-potential), cafés certificados são justamente os que apresentam maior potencial de crescimento, pois consumidores europeus e norte-americanos pagam mais por produtos com origem comprovada.

Porém, um artigo da [Perfect Daily Grind](https://perfectdailygrind.com/2025/09/how-coffee-certifications-help-producers-higher-prices) apresenta que o processo atual de certificação é caro, complexo e burocrático, excluindo grande parte dos pequenos produtores que não conseguem arcar com auditorias e documentação extensiva. Já um artigo da [TraceX](https://tracextech.com/coffee-traceability-value-chain) evidencia que a rastreabilidade digital ainda é limitada por ferramentas fragmentadas e alto custo tecnológico, dificultando que produtores atendam exigências como as da EUDR.

Ou seja: existe demanda global por café rastreável e certificado, mas faltam soluções simples, acessíveis e confiáveis para registrar e comprovar a origem da produção. Nosso projeto atua exatamente nessa lacuna.

---

## API Gateway

O Gateway (Flask + Gunicorn) é a única entrada da API, servida sob o prefixo `/api`:

- Validação de entrada com Pydantic
- Verificação do JWT (RS256) com a chave pública do auth-ms
- Tratamento centralizado de erros, com códigos de erro descritivos
- Repasse do token aos microsserviços, que aplicam as regras de papel

### Endpoints

```bash
# Health check
GET  /api/health
GET  /api/health/dependencies

# Autenticação (repassadas ao auth-ms)
POST /api/auth/login
POST /api/auth/register
GET  /api/auth/verify

# Safra (repassadas ao blockchain-ms)
POST /api/safra                  # INSPECTOR
GET  /api/safra/<id>             # INSPECTOR, BUYER
GET  /api/safra/<id>/history     # INSPECTOR, BUYER
GET  /api/safra/validate         # INSPECTOR — valida a integridade da cadeia
GET  /api/safra/logs/creation    # INSPECTOR, BUYER
GET  /api/safra/logs/access      # INSPECTOR, BUYER
GET  /api/safra/user/stats      # INSPECTOR, BUYER
```

---

## Stack Tecnológico

### Frontend
- React 18 + TypeScript, build com Vite
- React Router e Context API (autenticação e modo de uso)
- Axios para chamadas à API
- Servido por nginx (`nginx-unprivileged`)

### Backend
- **Gateway**: Flask + Pydantic + Gunicorn
- **Auth (auth-ms)**: NestJS + Prisma + PostgreSQL, JWT RS256
- **Blockchain (blockchain-ms)**: Flask + Gunicorn, blockchain própria com prova de trabalho persistida em volume; logs de criação/acesso em PostgreSQL (SQLAlchemy)

### Infraestrutura
- Docker Compose + Traefik (desenvolvimento)
- Kubernetes (kind) com ingress-nginx e Kustomize
- Nomad (driver docker, service discovery nativo)
- GitHub Actions + GHCR

---

## Arquitetura e Agentes

O sistema envolve dois agentes principais:

### • Usuário
Representado pelos papéis:
- **Inspector**: registra safras, certificações e dados técnicos.
- **Buyer**: consulta safras e valida informações.

Ambos acessam o sistema via frontend e gateway.

### • Blockchain (agente autônomo)
Responsável por:
- armazenar dados de forma imutável,
- minerar um bloco automaticamente quando há safras pendentes suficientes (lote mínimo de 2),
- fornecer histórico completo da safra.

A interação entre componentes ocorre por meio dos microsserviços:
- **gateway** — entrada única e roteamento
- **auth-ms** — cadastro, autenticação e emissão de tokens
- **blockchain-ms** — registro das safras, mineração e logs de auditoria
- **frontend** — interface do usuário

---

# Diagramas e modelos

## Visão inicial (Pré-Modelagem)

```mermaid
flowchart LR
    fe["Interface Web<br/>Frontend"] <--> gw
    subgraph net["Rede única compartilhada"]
        gw["API Gateway<br/>Autenticação JWT<br/>Roteamento central<br/>Rate limiting<br/>Load balancing"] <--> bcms["Microsserviço API<br/>comunicação com a blockchain"]
        bcms <--> chain[("Blockchain<br/>dados da safra")]
    end
```

#### Arquitetura Inicial e Suas Vulnerabilidades

Na arquitetura inicial do sistema, todos os microsserviços compartilhavam uma única rede interna, com a API Gateway sendo responsável tanto pela autenticação quanto pela autorização dos usuários. A API Gateway gerava os tokens JWT, incluindo as roles no payload, e validava os tokens nas requisições subsequentes. Embora simples, essa abordagem apresentava diversas vulnerabilidades, principalmente no que diz respeito à segurança das chaves de autenticação e à centralização do processo. A API Gateway, sendo a única responsável pela autenticação, representava um ponto único de falha, e a própria transmissão do token por toda a rede interna poderia ser interceptada, caso não fosse devidamente protegida. Além disso, o fato de os microsserviços compartilharem a mesma rede interna sem um isolamento adequado expunha o sistema a riscos de escalonamento lateral, caso um serviço fosse comprometido. Por fim, a falta de uma separação entre autenticação e autorização tornava difícil gerenciar de forma eficiente os acessos em uma arquitetura distribuída.

## DFD

```mermaid
flowchart LR
    subgraph um["User's Machine"]
        E1["E1 User"]
        P1(("P1 Browser Client"))
    end
    subgraph dn["Docker Network"]
        P2(("P2 API Gateway"))
        P3(("P3 Auth MS"))
        P4(("P4 Blockchain MS"))
        subgraph db["Databases"]
            D1[("D1 Users DB")]
            D2[("D2 Blockchain")]
            D3[("D3 Blockchain Logs")]
        end
    end
    E1 -->|Request| P1
    P1 -->|Response| E1
    P1 -->|HTTP Access Request| P2
    P2 -->|HTTP Response| P1
    P2 -->|Authentication Credentials| P3
    P3 -->|Authorization Response| P2
    P2 -->|Harvest Request| P4
    P4 -->|Harvest Response| P2
    P2 & P4 -->|Public Key Request| P3
    P3 -->|User Request| D1
    P4 -->|Harvest Request| D2
    P4 -->|Log Request| D3
```

| ID | Tipo            | Nome / Descrição | Fluxo de Dados Associado | Trust Boundary |
|----|-----------------|------------------|--------------------------|----------------|
| E1 | External Entity | User             | Request → Browser Client; Response ← Browser Client; | Localização: User’s Machine; Fluxos atravessam: nenhum; |
| P1 | Processo        | Browser Client   | Request ← User; Response → User; HTTP Access Request → API Gateway; HTTP Response ← API Gateway; | Localização: User’s Machine; Fluxos atravessam: User’s Machine → Internet; |
| P2 | Processo        | API Gateway      | HTTP Access Request ← Browser; HTTP Response → Browser; Authentication Credentials → Auth MS; Authorization Response ← Auth MS; Public Key Request → Auth MS; Harvest Request → Blockchain MS; Harvest Response ← Blockchain MS; | Localização: Docker Network; Fluxos atravessam: Internet → Docker Network; |
| P3 | Processo        | Auth MS          | Authentication Credentials ← API Gateway; Authorization Response → API Gateway; Public Key Response → API Gateway / Blockchain MS; User Request → Users DB; User Response ← Users DB; | Localização: Docker Network; Fluxos atravessam: Docker Network → Databases; |
| P4 | Processo        | Blockchain MS    | Harvest Request ← API Gateway; Harvest Response → API Gateway; Public Key Request → Auth MS; Harvest Request → Blockchain; Log Request → Blockchain Logs; | Localização: Docker Network; Fluxos atravessam: Docker Network → Databases; |
| D1 | Data Store      | Users Database   | User Request ← Auth MS; User Response → Auth MS; | Localização: Databases; Fluxos atravessam: nenhum (processo que acessa está na boundary anterior); |
| D2 | Data Store      | Blockchain       | Harvest Request ← Blockchain MS; Harvest Response → Blockchain MS; | Localização: Databases; Fluxos atravessam: nenhum; |
| D3 | Data Store      | Blockchain Logs  | Log Request ← Blockchain MS; Log Response → Blockchain MS; | Localização: Databases; Fluxos atravessam: nenhum; |

## Modelagem de Ameaças

| ID  | Categoria STRIDE           | DFD                         | Descrição                                                                                    | Causa                                                 | Prob. | Impacto    | Risco   | Mitigação                                                                     |
|-----|----------------------------|-----------------------------|----------------------------------------------------------------------------------------------|-------------------------------------------------------|-------|------------|---------|-------------------------------------------------------------------------------|
| T1  | S – Spoofing               | E1 (User) → P1              | Atacante se passa por usuário legítimo usando credenciais roubadas ou brute force            | Falta de MFA; senhas fracas; vazamento de credenciais | Média | Alto       | Alto    | Implementar MFA; limitar tentativas; usar senha forte; salvar hash da senha;  |
| T2  | T – Tampering              | P1 ↔ P2                     | Manipulação de dados HTTP (ex.: alterar campos de requisição)                                | Falta de TLS ou má configuração de HTTPS              | Baixa | Alto       | Médio   | TLS obrigatório;                                                              |
| T3  | T – Tampering              | P2 ↔ P3 (Auth MS)           | Alteração maliciosa das requisições de autenticação                                          | Gateway sem validação adequada de payload             | Média | Alto       | Alto    | JSON schema validation;                                                       |
| T4  | R – Repudiation            | Todos os fluxos via P2      | Usuário ou serviço nega ter realizado operação (ex.: login, harvest)                         | Falta de logs ou logs incompletos                     | Média | Alto       | Alto    | Auditoria centralizada; logs; timestamps;                                     |
| T5  | I – Information Disclosure | P3 ↔ D1 (Users DB)          | Vazamento de dados sensíveis de usuários                                                     | Banco sem criptografia; falha de controle de acesso   | Baixa | Muito Alto | Alto    | Criptografia em repouso; acesso restrito;                                     |
| T6  | D – Denial of Service      | P1 → P2 (API Gateway)       | DDoS satura o gateway e impede usuários legítimos                                            | Ausência de rate limit                                | Alta  | Alto       | Crítico | Rate limiting; proteção DDoS;                                                 |
| T7  | E – Elevation of Privilege | P2 ↔ P3 (Auth MS)           | Usuário comum acessa funções de admin via manipulação de token                               | Falha ou inexistência de validação do claim “role”    | Média | Alto       | Alto    | Validação de claims em cada microsserviço;                                    |
| T8  | D – Denial of Service      | P1 → P2 (Gateway)           | Se o gateway falhar, toda a plataforma fica indisponível (single point of failure)           | Gateway como único ponto de entrada                   | Média | Muito Alto | Alto    | Replicação; failover; autoscaling; health-checks                              |
| T9  | I – Information Disclosure | P4 ↔ D2/D3 (Blockchain)     | Ledger e logs podem conter dados sensíveis ou identificadores pessoais permanentes (não apagáveis) | Audit trail imutável contendo PII               | Média | Muito Alto | Alto    | Minimizar PII; hashing; segregação de logs                                    |
| T10 | S – Spoofing               | P2 ↔ P3/P4                  | Microsserviço aceita token expirado ou assinado com chave antiga                             | Clock skew; falta de sync de JWKS                     | Média | Alto       | Alto    | Cache expira rápido; sync de chaves; verificar exp/iat                        |
| T11 | E – Elevation of Privilege | P2 ↔ P3/P4                  | Serviços validam tokens, mas interpretam claims de forma inconsistente                       | Implementações divergentes entre MS                   | Média | Alto       | Alto    | Biblioteca padrão; contrato formal de claims                                  |
| T12 | I – Information Disclosure | P2 ↔ P3 (Auth MS)           | Vazamento da chave privada de assinatura permite criação de tokens falsos                    | Gestão inadequada de chaves                           | Baixa | Muito Alto | Alto    | Rotação de chaves; vault; segregação de permissões                            |
| T13 | T – Tampering              | P2                          | Manipulação do token para trocar o campo “role” se assinatura não for conferida corretamente | Verificação incompleta da assinatura JWT              | Baixa | Alto       | Médio   | Validação estrita de assinatura; bloqueio de tokens sem algoritmo             |

## Visão Final (Pós-Modelagem)

Arquitetura no Docker Compose (os mesmos serviços rodam no Kubernetes e no Nomad, ver [Deploy](#deploy)):

```mermaid
flowchart LR
    browser(["Navegador do usuário"]) -->|":80"| traefik
    subgraph pub["rede public"]
        traefik["Traefik<br/>proxy reverso"]
    end
    subgraph int["rede internal"]
        traefik -->|"/"| fe["frontend<br/>nginx + React"]
        traefik -->|"/api"| gw["API Gateway<br/>Flask"]
        gw -->|login / register / verify| auth["auth-ms<br/>NestJS<br/>chave privada RS256"]
        gw -->|safras| bc["blockchain-ms<br/>Flask"]
        gw & bc -.->|"GET /auth/public-key"| auth
        auth --> pga[("PostgreSQL<br/>users")]
        bc --> pgb[("PostgreSQL<br/>logs da blockchain")]
        bc --> vol[("Volume<br/>ledger da blockchain")]
    end
```

#### Arquitetura Pós-Modelagem e Solução dos Problemas

Após a modelagem de ameaças, a arquitetura foi revista. A principal mudança foi a introdução de um microsserviço dedicado exclusivamente à autenticação (auth-ms), que assina os tokens JWT com RSA (RS256). O auth-ms é o único detentor da chave privada; o gateway e o blockchain-ms obtêm apenas a chave pública (endpoint `/auth/public-key`, mantida em cache na memória) e validam os tokens localmente. Assim, nenhum outro serviço consegue emitir tokens, e um vazamento fora do auth-ms não compromete a assinatura.

Na rede, só o Traefik fica exposto: ele é o único serviço na rede `public` e publica a porta 80. Frontend, gateway, microsserviços e bancos ficam na rede `internal`, sem portas publicadas (exceto o PostgreSQL da blockchain, mapeado na porta 5433 para depuração local). A autorização por papel é aplicada no próprio blockchain-ms, de acordo com a role presente no payload do token.

---

## Mitigações e Medidas de Segurança

O CoffeeChain implementa diversas estratégias para garantir segurança, disponibilidade e confiabilidade:

- **Gateway centralizado**
  Único ponto de entrada da API, atrás do proxy reverso; valida o formato das requisições (Pydantic) e o token antes de repassá-las.

- **Auditoria da blockchain**
  Cada criação e cada consulta de safra é registrada (quem, quando e qual safra) em logs no PostgreSQL, e o ledger pode ter a integridade verificada (`/api/safra/validate`).

- **Validação de token em cada serviço**
  Gateway e blockchain-ms validam o JWT localmente com a chave pública do auth-ms. Depois que a chave está em cache, a validação não depende do auth-ms estar no ar.

- **Validação de papéis (roles)**
  O blockchain-ms confere a role de cada requisição:
  - *buyer* só consulta
  - *inspector* cria safras e valida a cadeia

- **Disponibilidade no deploy**
  No Kubernetes, o gateway roda com 2 réplicas e probes de readiness/liveness; no Nomad, health checks e `auto_revert` desfazem uma versão que não fica saudável.

Essas medidas reduzem riscos de uso inadequado, falhas de autenticação e alterações indevidas nos dados.

---

## Autoria

<div align="center">
  <img src="docs/authors.png" alt="authors" usemap="#workmap" width="800" data-disable-hover-zoom data-image-zoom-disabled>
  <!-- none of this map works, as github has made a full-size invisible, clickable layer over any images you upload :( -->
</div>

<map name="workmap">
  <area shape="rect" coords="45,75,155,105" alt="isac" href="https://github.com/isaccunha">
  <area shape="rect" coords="200,65,340,95" alt="paulo" href="https://github.com/paulohenrique64">
  <area shape="rect" coords="360,30,530,60" alt="otavio" href="https://github.com/otaviosbampato">
  <area shape="rect" coords="610,65,770,95" alt="gabriel" href="https://github.com/gabrielzinCoelho">
</map>
<br/>

[Gabriel Coelho Costa](https://github.com/gabrielzinCoelho)<br>[Isac Gonçalves Cunha](https://github.com/isaccunha)<br>[Otávio Sbampato](https://github.com/otaviosbampato)<br>[Paulo Henrique Ribeiro Alves](https://github.com/paulohenrique64)