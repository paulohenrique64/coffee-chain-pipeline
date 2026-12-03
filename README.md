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

```
test-python (gateway, blockchain) ─┐
                                   ├─► build (4 imagens → GHCR) ─┬─► deploy-k8s   (kind + smoke test)
test-auth (auth-ms) ───────────────┘                             └─► deploy-nomad (nomad -dev + smoke test)
```

| Etapa | Job | O que faz |
|---|---|---|
| Teste | `test-python`, `test-auth` | pytest (gateway, blockchain) e Jest (auth-ms), nas mesmas versões de Python/Node das imagens |
| Build | `build` (matrix) | `docker/build-push-action` com cache do GHA; publica no GHCR com a tag do `VERSION` e a tag imutável `sha-<commit>` |
| Deploy | `deploy-k8s` | sobe um cluster kind no runner, aplica `k8s/` com a tag `sha-<commit>`, espera os rollouts e roda o smoke test pelo Ingress |
| Deploy | `deploy-nomad` | sobe `nomad agent -dev` no runner, grava segredos em Nomad Variables, `nomad job run` e smoke test no gateway |

- **Pull request:** roda teste e build (sem publicar). **Push na `main`:** teste → build/push → deploy.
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

### Nomad (`nomad/coffee-chain.nomad.hcl`)

Um job `service` com 5 grupos (2 PostgreSQL, auth-ms, blockchain-ms, gateway), driver `docker`, descoberta de
serviços nativa (`provider = "nomad"` + `nomadService` nos templates), health checks HTTP/TCP, segredos em
Nomad Variables (`nomadVar`), `update` com `auto_revert`, `restart` com retentativas e `resources` em todas as tasks.
A tag da imagem entra por `-var versao=...`. O frontend fica de fora do Nomad (a API do job é exposta em `:5002/api`).

---

## Features

- **Autenticação JWT**: Login seguro com tokens
- **Gateway API**: Ponto único de entrada com validação centralizada
- **Blockchain**: Registro imutável de safras
- **Rastreamento Completo**: Histórico de movimentações das safras
- **Interface Moderna**: Frontend com React + TypeScript
- **Microserviços**: Arquitetura escalável e modulada

---

## Problema e Motivação

A rastreabilidade de safras é um desafio recorrente na cadeia do agronegócio. Inspetores precisam registrar certificações e informações das lavouras de forma confiável, enquanto compradores dependem desses dados para validar a qualidade e a procedência do produto.

Hoje, esse processo costuma ser fragmentado, sujeito a erros humanos, difícil de auditar e vulnerável a alterações. Isso gera insegurança, risco de fraude e perda de competitividade internacional — especialmente em mercados onde a rastreabilidade é exigência legal ou comercial.

O projeto **CoffeeChain** resolve essa dor oferecendo:

- Registro imutável das informações da safra via blockchain  
- Consulta simplificada por compradores e inspetores  
- Indicação clara se os dados ainda estão pendentes ou já minerados  
- Autenticação distribuída garantindo disponibilidade dos microsserviços  

---

## Relevância do Problema

O mercado internacional exige cada vez mais transparência, certificações e rastreabilidade do café. Segundo o [CBI](https://www.cbi.eu/market-information/coffee/certified-coffee/market-potential), cafés certificados são justamente os que apresentam maior potencial de crescimento, pois consumidores europeus e norte-americanos pagam mais por produtos com origem comprovada.

Porém, um artigo da [Perfect Daily Grind](https://perfectdailygrind.com/2025/09/how-coffee-certifications-help-producers-higher-prices) apresenta que o processo atual de certificação é caro, complexo e burocrático, excluindo grande parte dos pequenos produtores que não conseguem arcar com auditorias e documentação extensiva. Já um artigo da [TraceX](https://tracextech.com/coffee-traceability-value-chain) evidencia que a rastreabilidade digital ainda é limitada por ferramentas fragmentadas e alto custo tecnológico, dificultando que produtores atendam exigências como as da EUDR.

Ou seja: existe demanda global por café rastreável e certificado, mas faltam soluções simples, acessíveis e confiáveis para registrar e comprovar a origem da produção. Nosso projeto atua exatamente nessa lacuna.

---

## API Gateway

O Gateway API em Python Flask integra todos os serviços:

- Validação rigorosa de entrada com Pydantic
- Middleware de autenticação JWT
- Tratamento centralizado de erros
- Mensagens de erro claras e descritivas

### Endpoints Principais

```bash
# Health Check
GET /health
GET /health/dependencies

# Autenticação
POST /auth/login
POST /auth/verify

# Safra (Blockchain)
POST /safra
GET /safra/<id>
GET /safra/<id>/history
GET /safra/validate
```

---

## Stack Tecnológico

### Frontend
- React 18 + TypeScript
- Vite + TailwindCSS
- Context API para estado

### Backend
- **Gateway**: Flask + Pydantic + Gunicorn
- **Auth**: NestJS + Prisma + PostgreSQL
- **Blockchain**: Python Flask (blockchain customizado)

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
- minerar blocos automaticamente quando há dados pendentes suficientes,
- fornecer histórico completo da safra.

A interação entre componentes ocorre por meio dos microsserviços:
- **gateway** — entrada única e roteamento  
- **auth-ms** — autenticação e geração de tokens  
- **blockchain** — registro das safras e mineração  
- **frontend** — interface do usuário

---

# Diagramas e modelos

## Visão inicial (Pré-Modelagem)

<div align="center">
  <img src="/docs/pre-modelagem.png" alt="pre-modelagem" width="800"/>
</div>

#### Arquitetura Inicial e Suas Vulnerabilidades

Na arquitetura inicial do sistema, todos os microserviços compartilhavam uma única rede interna, com a API Gateway sendo responsável tanto pela autenticação quanto pela autorização dos usuários. A API Gateway gerava os tokens JWT, incluindo as roles no payload, e validava os tokens nas requisições subsequentes. Embora simples, essa abordagem apresentava diversas vulnerabilidades, principalmente no que diz respeito à segurança das chaves de autenticação e à centralização do processo. A API Gateway, sendo a única responsável pela autenticação, representava um ponto único de falha, e a própria transmissão do token por toda a rede interna poderia ser interceptada, caso não fosse devidamente protegida. Além disso, o fato de os microserviços compartilharem a mesma rede interna sem um isolamento adequado expunha o sistema a riscos de escalonamento lateral, caso um serviço fosse comprometido. Por fim, a falta de uma separação entre autenticação e autorização tornava difícil gerenciar de forma eficiente os acessos em uma arquitetura distribuída.

## DFD

<div align="center">
  <img src="/docs/DFD.png" alt="DFD" width="800"/>
</div>


| ID | Tipo            | Nome / Descrição | Fluxo de Dados Associado                                                                                                                                                                                                                                                                | Trust Boundary                                                                                                |
|----|-----------------|------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|---------------------------------------------------------------------------------------------------------------|
| E1 | External Entity | User             | Request → Browser Client; Response ← Browser Client;                                                                                                                                                                                                                                    | Localização: User’s Machine; Fluxos atravessam: nenhum;                                                       |
| P1 | Processo        | Browser Client   | Request ← User; Response → User; HTTP Access Request → API Gateway; HTTP Response ← API Gateway;                                                                                                                                                                                        | Localização: User’s Machine; Fluxos atravessam: User’s Machine → Internet;                                    |
| P2 | Processo        | API Gateway      | HTTP Access Request ← Browser; HTTP Response → Browser; Authentication Credentials → Auth MS; Authorization Response ← Auth MS; Harvest Request → Blockchain MS; Harvest Response ← Blockchain MS; | Localização: Docker Network; Fluxos atravessam: Internet → Docker Network;                                    |
| P3 | Processo        | Auth MS          | Authentication Credentials ← API Gateway; Authorization Response → API Gateway; User Request → Users DB; User Response ← Users DB;                                                                                                                                                      | Localização: Docker Network; Fluxos atravessam: Docker Network → Databases;                                   |
| P4 | Processo        | Blockchain MS    | Harvest Request ← API Gateway; Harvest Response → API Gateway; Harvest Request → Blockchain DB; Harvest Response ← Blockchain DB;                                                                                                                                                       | Localização: Docker Network; Fluxos atravessam: Docker Network → Databases;                                   |
| D1 | Data Store      | Users Database   | User Request ← Auth MS; User Response → Auth MS;                                                                                                                                                                                                                                        | Localização: Databases; Fluxos atravessam: nenhum (processo que acessa está na boundary anterior);            |
| D2 | Data Store      | Blockchain       | Harvest Request ← Blockchain MS; Harvest Response → Blockchain MS;                                                                                                                                                                                                                      | Localização: Databases; Fluxos atravessam: nenhum;                                                            |

## Modelagem de Ameaças

| ID  | Categoria STRIDE           | DFD                         | Descrição                                                                                    | Causa                                                 | Prob. | Impacto    | Risco   | Mitigação                                                                     |
|-----|----------------------------|-----------------------------|----------------------------------------------------------------------------------------------|-------------------------------------------------------|-------|------------|---------|-------------------------------------------------------------------------------|
| T1  | S – Spoofing               | E1 (User) → P1              | Atacante se passa por usuário legítimo usando credenciais roubadas ou brute force            | Falta de MFA; senhas fracas; vazamento de credenciais | Média | Alto       | Alto    | Implementar MFA; limitar tentativas; usar senha forte; salvar hash da senha;  |
| T2  | T – Tampering              | P1 ↔ P2                     | Manipulação de dados HTTP (ex.: alterar campos de requisição)                                | Falta de TLS ou má configuração de HTTPS              | Baixa | Alto       | Médio   | TLS obrigatório;                                                              |
| T3  | T – Tampering              | P2 ↔ P3 (Auth MS)           | Alteração maliciosa das requisições de autenticação                                          | Gateway sem validação adequada de payload             | Média | Alto       | Alto    | JSON schema validation;                                                       |
| T4  | R – Repudiation            | Todos os fluxos via P2      | Usuário ou serviço nega ter realizado operação (ex.: login, harvest)                | Falta de logs ou logs incompletos                     | Média | Alto       | Alto    | Auditoria centralizada; logs; timestamps;                                     |
| T5  | I – Information Disclosure | P3 ↔ D1 (Users DB)          | Vazamento de dados sensíveis de usuários                                                     | Banco sem criptografia; falha de controle de acesso   | Baixa | Muito Alto | Alto    | Criptografia em repouso; acesso restrito;                                     |
| T6  | D – Denial of Service      | P1 → P2 (API Gateway)       | DDoS satura o gateway e impede usuários legítimos                                            | Ausência de rate limit                                | Alta  | Alto       | Crítico | Rate limiting; proteção DDoS;                                                 |
| T7  | E – Elevation of Privilege | P2 ↔ P3 (Auth MS)           | Usuário comum acessa funções de admin via manipulação de token                               | Falha ou inexistência de validação do claim “role”    | Média | Alto       | Alto    | Validação de claims em cada microsserviço;                                    |
| T8  | D – Denial of Service      | P1 → P2 (Gateway)           | Se o gateway falhar, toda a plataforma fica indisponível (single point of failure)           | Gateway como único ponto de entrada                   | Média | Muito Alto | Alto    | Replicação; failover; autoscaling; health-checks                              |
| T9  | I – Information Disclosure | P4 ↔ D2 (Blockchain Ledger) | Logs podem conter dados sensíveis ou identificadores pessoais permanentes (não apagáveis)    | Audit trail imutável contendo PII                     | Média | Muito Alto | Alto    | Minimizar PII; hashing; segregação de logs                                    |
| T10 | S – Spoofing               | P2 ↔ P3/P4               | Microsserviço aceita token expirado ou assinado com chave antiga                             | Clock skew; falta de sync de JWKS                     | Média | Alto       | Alto    | Cache expira rápido; sync de chaves; verificar exp/iat                        |
| T11 | E – Elevation of Privilege | P2 ↔ P3/P4               | Serviços validam tokens, mas interpretam claims de forma inconsistente                       | Implementações divergentes entre MS                   | Média | Alto       | Alto    | Biblioteca padrão; contrato formal de claims                                  |
| T12 | I – Information Disclosure | P2 ↔ P3 (Auth MS)           | Vazamento da chave privada de validação permite criação de tokens falsos                     | Gestão inadequada de chaves                           | Baixa | Muito Alto | Alto    | Rotação de chaves; vault; segregação de permissões                            |
| T13 | T – Tampering              | P2                          | Manipulação do token para trocar o campo “role” se assinatura não for conferida corretamente | Verificação incompleta da assinatura JWT              | Baixa | Alto       | Médio   | Validação estrita de assinatura; bloqueio de tokens sem algoritmo             |

## Visão Final (Pós-Modelagem)

<div align="center">
  <img src="/docs/pos-modelagem.png" alt="pos-modelagem" width="800"/>
</div>

#### Arquitetura Pós-Modelagem e Solução dos Problemas

Após a modelagem de ameaças e uma análise detalhada, a arquitetura foi significativamente aprimorada. A principal mudança foi a introdução de um microserviço dedicado exclusivamente à autenticação (Auth MS), que utiliza criptografia RSA para gerar e validar tokens JWT de forma segura. Nesse novo modelo, o Auth MS é o único detentor da chave privada, enquanto os outros microserviços possuem apenas a chave pública, o que impede que qualquer outro serviço manipule ou valide os tokens diretamente. Essa mudança solucionou problemas críticos de segurança, pois a chave privada fica restrita a um único ponto, protegendo o sistema contra vazamentos e compromissos. A arquitetura agora conta com uma rede interna privada para cada microserviço, o que isola ainda mais os serviços e dificulta ataques de escalonamento lateral. A autenticação passa a ser centralizada exclusivamente no Auth MS, enquanto os demais microserviços ficam responsáveis apenas pela validação do token, de acordo com as permissões e roles definidas no payload. Esse modelo melhora a resiliência, a segurança e a escalabilidade do sistema, minimizando os riscos apontados na modelagem de ameaças.

---

## Mitigações e Medidas de Segurança

O CoffeeChain implementa diversas estratégias para garantir segurança, disponibilidade e confiabilidade:

- **Gateway centralizado**  
  Controla entrada de requests, valida tipos de dados e protege os microsserviços através de rede privada e proxy reverso.

- **Auditoria completa do blockchain**  
  Cada operação é registrada, permitindo rastreamento de quem fez o quê, quando e com quais dados.

- **Autenticação distribuída**  
  Cada microsserviço possui capacidade de validar tokens JWT sem depender exclusivamente do auth-ms, protegendo o sistema mesmo em caso de falha do serviço de auth.

- **Validação de papéis (roles)**  
  Cada microsserviço realiza validações independentes:  
  - *buyer* só consulta  
  - *inspector* cria safras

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