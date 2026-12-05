# Swarm cluster example (1 manager + N workers) — Hetzner.
# Manager initializes Swarm and stores join token in the configured secret backend.
# Workers fetch the token at boot (via instance identity) and join automatically.
#
# IMPORTANT: workers depend on manager. The manager's cloud-init must have
# stored the join token before workers can fetch it. The worker cloud-init
# retries for ~10 minutes.

terraform {
  required_version = ">= 1.5.0"
}

variable "hcloud_token" {
  type      = string
  sensitive = true
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/id_ed25519.pub"
}

variable "admin_cidr" {
  type = string
}

variable "worker_count" {
  type    = number
  default = 1
}

provider "hcloud" {
  token = var.hcloud_token
}

locals {
  secret_manager = {
    provider   = "vault" # recommended for DO/Hetzner prod; see README
    path       = "obs-stack/prod"
    vault_addr = "https://vault.example.com"
  }
  tags = { client = "example", env = "prod" }
}

module "manager" {
  source           = "../../providers/hetzner"
  name             = "obs-stack-mgr-1"
  role             = "manager"
  region           = "fsn1"
  instance_type    = "cx32" # 4 vCPU / 8 GB
  ssh_public_key   = file(pathexpand(var.ssh_public_key_path))
  ssh_allowed_cidr = var.admin_cidr
  secret_manager   = local.secret_manager
  tags             = local.tags
}

module "worker" {
  count            = var.worker_count
  source           = "../../providers/hetzner"
  name             = "obs-stack-wkr-${count.index + 1}"
  role             = "worker"
  region           = "fsn1"
  instance_type    = "cx22"
  ssh_public_key   = file(pathexpand(var.ssh_public_key_path))
  ssh_allowed_cidr = var.admin_cidr
  secret_manager   = local.secret_manager
  swarm_manager_ip = module.manager.private_ip
  tags             = local.tags

  depends_on = [module.manager]
}

output "manager_public_ip" {
  value = module.manager.public_ip
}

output "worker_public_ips" {
  value = [for w in module.worker : w.public_ip]
}

output "verify" {
  value = "ssh deploy@${module.manager.public_ip} 'docker node ls'"
}
