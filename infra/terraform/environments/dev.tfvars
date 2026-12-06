# DEV environment — local VMs via libvirt/KVM.
# Usage:
#   terraform -chdir=infra/terraform init
#   terraform -chdir=infra/terraform apply -var-file=environments/dev.tfvars
#
# Prereqs: libvirt + qemu/KVM installed, default network/pool available.
#   Ubuntu/Debian: sudo apt install qemu-kvm libvirt-daemon-system
#   macOS (Homebrew): brew install libvirt qemu && brew services start libvirt

cloud_provider = "libvirt"
environment    = "dev"
name_prefix    = "obs-stack"

# Manager plus one worker — Redash runs on the worker; the manager runs the core runtime.
manager_count = 1
# Redash is pinned to worker nodes; provide at least one worker.
worker_count = 1

region                = "local"
manager_instance_type = "local-4c-4g"
worker_instance_type  = "local-2c-4g"

# Local VM sizing (libvirt)
libvirt_uri               = "qemu:///system"
libvirt_pool              = "default"
libvirt_network           = "default"
libvirt_base_image        = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
libvirt_manager_memory_mb = 4096
libvirt_manager_vcpus     = 2
libvirt_worker_memory_mb  = 4096
libvirt_worker_vcpus      = 2

# REPLACE with your SSH public key path/content before apply.
ssh_public_key   = "ssh-ed25519 REPLACE_WITH_YOUR_PUBLIC_KEY"
ssh_allowed_cidr = "0.0.0.0/0"
vpc_cidr         = "192.168.122.0/24" # default libvirt network; adjust if using custom network

# Dev: local secret storage (no external secret manager). NOT for production.
secret_manager = {
  provider = "none"
  path     = "obs-stack/dev"
}

# Bootstrap: set to your obs-stack git repo so the manager clones & deploys the stack.
# Leave empty to provision Swarm only (manual deploy).
obs_repo_url   = ""
obs_repo_ref   = "main"
obs_stack_name = "obs-stack"

tags = {
  client = "dev-local"
  env    = "dev"
}
