# Single-node obs-stack manager (example).
# Pick one provider module. This example uses Hetzner (cheapest for MVP).
# For AWS/Azure/GCP/DO, swap the module source and provider-specific vars.

terraform {
  required_version = ">= 1.5.0"
}

variable "hcloud_token" {
  type      = string
  sensitive = true
  default   = ""
}

provider "hcloud" {
  token = var.hcloud_token
}

module "manager" {
  source = "../../providers/hetzner"

  name             = "obs-stack-mgr-1"
  role             = "manager"
  region           = "fsn1" # Hetzner location
  instance_type    = "cx22" # 2 vCPU / 4 GB (MVP)
  ssh_public_key   = file(pathexpand("~/.ssh/id_ed25519.pub"))
  ssh_allowed_cidr = "203.0.113.10/32" # REPLACE with your admin IP/CIDR

  secret_manager = {
    provider = "none" # DEV ONLY. Use vault/aws/azure/gcp for production.
    path     = "obs-stack/dev"
  }

  tags = {
    client = "example"
    env    = "dev"
  }
}

output "manager_public_ip" { value = module.manager.public_ip }
output "manager_hostname" { value = module.manager.hostname }
output "next_steps" {
  value = "ssh deploy@${module.manager.public_ip} then: docker node ls && docker ps"
}
