data_dir = "/tmp/nomad-ci"

client {
  enabled = true

  options = {
    "fingerprint.denylist" = "env_aws,env_gce,env_azure,env_digitalocean"
  }
}
