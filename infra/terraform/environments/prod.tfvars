# PROD environment — cloud VPS (default: Hetzner, cheapest).
# Usage:
#   terraform -chdir=infra/terraform init
#   terraform -chdir=infra/terraform apply -var-file=environments/prod.tfvars
#
# Switch provider by changing cloud_provider + the provider-specific block below.
# The cloud-init, Swarm bootstrap, and stack are IDENTICAL to dev.

cloud_provider = "hetzner" # hetzner | aws | azure
environment    = "prod"
name_prefix    = "obs-stack"

manager_count = 1
# Redash is pinned to worker nodes; provide at least one worker.
worker_count = 1

region                = "fsn1" # Hetzner location (nbg1/fsn1/hel1/ash/hil/sin)
manager_instance_type = "cx32" # 4 vCPU / 8 GB (recommended manager)
worker_instance_type  = "cx22" # 2 vCPU / 4 GB

# REPLACE before apply.
ssh_public_key   = "ssh-ed25519 REPLACE_WITH_YOUR_PUBLIC_KEY"
ssh_allowed_cidr = "203.0.113.10/32" # REPLACE: your admin IP/CIDR
vpc_cidr         = "10.0.0.0/16"

# Hetzner (set when cloud_provider="hetzner")
# export TF_VAR_hcloud_token=... (preferred) or set here (DO NOT COMMIT REAL TOKEN)
hcloud_token = ""
hcloud_image = "ubuntu-24.04"

# AWS (set when cloud_provider="aws")
aws_vpc_id                = ""
aws_subnet_id             = ""
aws_ami_id                = "" # empty = latest Ubuntu 24.04
aws_instance_profile_name = "" # IAM role for Secrets Manager access

# Azure (set when cloud_provider="azure")
azure_resource_group_name     = ""
azure_subnet_id               = ""
azure_dns_zone_resource_group = ""

# Secret manager (RECOMMENDED for prod). No secret values here.
# Hetzner/DO have no native instance-identity secret API; use Vault.
# AWS: { provider="aws", path="obs-stack/prod", aws_region="ap-southeast-1" }
# Azure: { provider="azure", path="obs-stack/prod", azure_vault_name="myvault" }
secret_manager = {
  provider = "none" # CHANGE to vault/aws/azure for real prod
  path     = "obs-stack/prod"
}

# Bootstrap: obs-stack repo to clone on manager.
obs_repo_url   = "https://github.com/YOUR_ORG/obs-stack.git" # REPLACE
obs_repo_ref   = "main"
obs_stack_name = "obs-stack"

# Optional DNS (provider-specific)
domain   = ""
dns_zone = ""

tags = {
  client = "prod"
  env    = "prod"
}
