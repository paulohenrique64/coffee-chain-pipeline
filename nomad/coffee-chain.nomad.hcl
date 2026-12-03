# Job Nomad do coffee-chain (backend): auth-ms, blockchain-ms, gateway e os dois PostgreSQL.
#
# - Descoberta de serviços nativa do Nomad (provider = "nomad"), sem Consul:
#   cada grupo registra um serviço e os outros descobrem endereço/porta via template nomadService.
# - Segredos (chaves JWT e senha do banco) ficam em Nomad Variables (nomad/jobs/coffee-chain),
#   lidos via template nomadVar. Nada sensível está neste arquivo.
# - update + auto_revert: se a nova versão não ficar saudável, o Nomad volta para a anterior.
#
# Uso: ver nomad/README.md e scripts/deploy-nomad.sh

variable "registry" {
  type    = string
  default = "ghcr.io/paulohenrique64/coffee-chain-pipeline"
}

variable "versao" {
  description = "Tag imutável da imagem (ex.: 1.0.0 ou sha-<commit>)"
  type        = string
  default     = "1.0.0"
}

job "coffee-chain" {
  datacenters = ["*"]
  type        = "service"

  update {
    max_parallel      = 1
    min_healthy_time  = "10s"
    healthy_deadline  = "5m"
    progress_deadline = "10m"
    auto_revert       = true
  }

  # ---------------------------------------------------------------- bancos
  group "auth-postgres" {
    shutdown_delay = "5s"

    network {
      port "db" { to = 5432 }
    }

    service {
      name     = "auth-postgres"
      port     = "db"
      provider = "nomad"
      check {
        type     = "tcp"
        interval = "5s"
        timeout  = "2s"
      }
    }

    ephemeral_disk {
      sticky = true
      size   = 500
    }

    task "postgres" {
      driver = "docker"
      config {
        image   = "postgres:17-alpine"
        ports   = ["db"]
        volumes = ["../alloc/data/pgdata:/var/lib/postgresql/data"]
      }
      env {
        POSTGRES_DB   = "users"
        POSTGRES_USER = "postgres"
      }
      template {
        destination = "secrets/db.env"
        env         = true
        data        = <<-EOT
          {{ with nomadVar "nomad/jobs/coffee-chain" }}POSTGRES_PASSWORD={{ .POSTGRES_PASSWORD }}{{ end }}
        EOT
      }
      resources {
        cpu    = 200
        memory = 256
      }
    }
  }

  group "blockchain-postgres" {
    shutdown_delay = "5s"

    network {
      port "db" { to = 5432 }
    }

    service {
      name     = "blockchain-postgres"
      port     = "db"
      provider = "nomad"
      check {
        type     = "tcp"
        interval = "5s"
        timeout  = "2s"
      }
    }

    ephemeral_disk {
      sticky = true
      size   = 500
    }

    task "postgres" {
      driver = "docker"
      config {
        image   = "postgres:17-alpine"
        ports   = ["db"]
        volumes = ["../alloc/data/pgdata:/var/lib/postgresql/data"]
      }
      env {
        POSTGRES_DB   = "blockchain"
        POSTGRES_USER = "postgres"
      }
      template {
        destination = "secrets/db.env"
        env         = true
        data        = <<-EOT
          {{ with nomadVar "nomad/jobs/coffee-chain" }}POSTGRES_PASSWORD={{ .POSTGRES_PASSWORD }}{{ end }}
        EOT
      }
      resources {
        cpu    = 200
        memory = 256
      }
    }
  }

  # ---------------------------------------------------------------- auth-ms
  group "auth-ms" {
    count = 1
    # dá tempo de o serviço sair do service discovery antes de parar o container
    shutdown_delay = "5s"

    network {
      port "http" { to = 3333 }
    }

    service {
      name     = "auth-ms"
      port     = "http"
      provider = "nomad"
      check {
        type     = "http"
        path     = "/auth/public-key"
        interval = "10s"
        timeout  = "3s"
      }
    }

    # o container sai se o banco ainda não aceita conexões (prisma migrate deploy): tenta de novo
    restart {
      attempts = 10
      interval = "5m"
      delay    = "10s"
      mode     = "delay"
    }

    task "auth-ms" {
      driver = "docker"
      config {
        image = "${var.registry}/auth-ms:${var.versao}"
        ports = ["http"]
      }
      env {
        API_PORT = "3333"
      }
      template {
        destination = "secrets/auth.env"
        env         = true
        change_mode = "restart"
        data        = <<-EOT
          {{ with nomadVar "nomad/jobs/coffee-chain" }}{{ $pw := .POSTGRES_PASSWORD }}
          JWT_PRIVATE_KEY={{ .JWT_PRIVATE_KEY }}
          JWT_PUBLIC_KEY={{ .JWT_PUBLIC_KEY }}
          {{ range nomadService "auth-postgres" }}DATABASE_URL=postgresql://postgres:{{ $pw }}@{{ .Address }}:{{ .Port }}/users?schema=public{{ end }}
          {{ end }}
        EOT
      }
      resources {
        cpu    = 300
        memory = 512
      }
    }
  }

  # ---------------------------------------------------------------- blockchain-ms
  # 1 instância: a cadeia fica em memória e é persistida em /app/data (disco sticky da alocação)
  group "blockchain-ms" {
    count = 1
    # dá tempo de o serviço sair do service discovery antes de parar o container
    shutdown_delay = "5s"

    network {
      port "http" { to = 5001 }
    }

    service {
      name     = "blockchain-ms"
      port     = "http"
      provider = "nomad"
      check {
        type     = "http"
        path     = "/health"
        interval = "10s"
        timeout  = "3s"
      }
    }

    ephemeral_disk {
      sticky = true
      size   = 300
    }

    task "blockchain-ms" {
      driver = "docker"
      config {
        image   = "${var.registry}/blockchain-ms:${var.versao}"
        ports   = ["http"]
        volumes = ["../alloc/data:/app/data"]
      }
      env {
        DB_NAME = "blockchain"
        DB_USER = "postgres"
      }
      template {
        destination = "secrets/blockchain.env"
        env         = true
        change_mode = "restart"
        data        = <<-EOT
          {{ range nomadService "auth-ms" }}AUTH_API_URL=http://{{ .Address }}:{{ .Port }}{{ end }}
          {{ range nomadService "blockchain-postgres" }}DB_HOST={{ .Address }}
          DB_PORT={{ .Port }}{{ end }}
          {{ with nomadVar "nomad/jobs/coffee-chain" }}DB_PASSWORD={{ .POSTGRES_PASSWORD }}{{ end }}
        EOT
      }
      resources {
        cpu    = 200
        memory = 256
      }
    }
  }

  # ---------------------------------------------------------------- gateway
  group "gateway" {
    count = 1
    # dá tempo de o serviço sair do service discovery antes de parar o container
    shutdown_delay = "5s"

    network {
      # porta fixa: é a entrada pública da API (http://<nó>:5002/api)
      port "http" {
        static = 5002
        to     = 5002
      }
    }

    service {
      name     = "gateway"
      port     = "http"
      provider = "nomad"
      check {
        type     = "http"
        path     = "/api/health"
        interval = "10s"
        timeout  = "3s"
      }
    }

    task "gateway" {
      driver = "docker"
      config {
        image = "${var.registry}/gateway:${var.versao}"
        ports = ["http"]
      }
      env {
        API_GATEWAY_HOST = "0.0.0.0"
        API_GATEWAY_PORT = "5002"
      }
      template {
        destination = "local/gateway.env"
        env         = true
        change_mode = "restart"
        data        = <<-EOT
          {{ range nomadService "auth-ms" }}AUTH_API_URL=http://{{ .Address }}:{{ .Port }}{{ end }}
          {{ range nomadService "blockchain-ms" }}BLOCKCHAIN_API_URL=http://{{ .Address }}:{{ .Port }}{{ end }}
        EOT
      }
      resources {
        cpu    = 200
        memory = 256
      }
    }
  }
}
