# Unified obs-stack infrastructure variables.
# One codebase, two variable files: environments/dev.tfvars, environments/prod.tfvars.
# Only the variable file changes between dev and prod.

variable "cloud_provider" {
  description = "Provider implementation to use: libvirt (dev local VMs), hetzner, aws, azure, digitalocean."
  type        = string
  validation {
    condition     = contains(["libvirt", "hetzner", "aws", "azure", "digitalocean"], var.cloud_provider)
    error_message = "cloud_provider must be one of: libvirt, hetzner, aws, azure, digitalocean."
  }
}

variable "environment" {
  description = "Environment name (dev/prod). Used for naming/tagging only."
  type        = string
  default     = "dev"
}

variable "name_prefix" {
  description = "Name prefix for nodes/resources."
  type        = string
  default     = "obs-stack"
}

variable "manager_count" {
  description = "Number of Swarm manager nodes (1 for MVP)."
  type        = number
  default     = 1
}

variable "worker_count" {
  description = "Number of Swarm worker nodes."
  type        = number
  default     = 0
}

variable "region" {
  description = "Provider region/location/zone."
  type        = string
}

variable "manager_instance_type" {
  description = "Instance/VM size for managers."
  type        = string
}

variable "worker_instance_type" {
  description = "Instance/VM size for workers."
  type        = string
  default     = ""
}

variable "ssh_public_key" {
  description = "SSH public key injected into nodes."
  type        = string
}

variable "ssh_allowed_cidr" {
  description = "Admin CIDR allowed to SSH."
  type        = string
  default     = "0.0.0.0/0"
}

variable "vpc_cidr" {
  description = "CIDR for intra-cluster Swarm firewall rules."
  type        = string
  default     = "10.0.0.0/16"
}

variable "domain" {
  description = "Optional FQDN for manager DNS record."
  type        = string
  default     = ""
}

variable "dns_zone" {
  description = "Optional DNS zone (provider-specific meaning)."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Common tags/labels."
  type        = map(string)
  default     = {}
}

variable "secret_manager" {
  description = "Secret backend config (no secret values). Passed to cloud-init for join-token exchange."
  type        = any
  default = {
    provider = "none"
    path     = "obs-stack/dev"
  }
}

# --- Provider-specific (only the selected provider needs these set) ---

# Hetzner
variable "hcloud_token" {
  description = "Hetzner Cloud API token (hetzner provider only)."
  type        = string
  sensitive   = true
  default     = ""
}
variable "hcloud_image" {
  description = "Hetzner image."
  type        = string
  default     = "ubuntu-24.04"
}

# AWS
variable "aws_vpc_id" {
  type    = string
  default = ""
}
variable "aws_subnet_id" {
  type    = string
  default = ""
}
variable "aws_ami_id" {
  type    = string
  default = ""
}
variable "aws_instance_profile_name" {
  description = "IAM instance profile for secret-manager access (recommended)."
  type        = string
  default     = ""
}

# Azure
variable "azure_subscription_id" {
  description = "Azure subscription ID (azure provider only)."
  type        = string
  default     = ""
}
variable "azure_tenant_id" {
  description = "Azure tenant ID (azure provider only)."
  type        = string
  default     = ""
}
variable "azure_client_id" {
  description = "Azure client ID / SP (azure provider only)."
  type        = string
  default     = ""
}
variable "azure_client_secret" {
  description = "Azure client secret (azure provider only)."
  type        = string
  sensitive   = true
  default     = ""
}
variable "azure_resource_group_name" {
  type    = string
  default = ""
}
variable "azure_subnet_id" {
  type    = string
  default = ""
}
variable "azure_dns_zone_resource_group" {
  type    = string
  default = ""
}

# DigitalOcean
variable "digitalocean_token" {
  description = "DigitalOcean API token (digitalocean provider only)."
  type        = string
  sensitive   = true
  default     = ""
}
variable "digitalocean_vpc_uuid" {
  description = "Existing DO VPC UUID (optional)."
  type        = string
  default     = ""
}
variable "digitalocean_image" {
  description = "DigitalOcean droplet image slug."
  type        = string
  default     = "ubuntu-24-04-x64"
}

# libvirt (dev local VMs)
variable "libvirt_uri" {
  description = "libvirt URI (e.g. qemu:///system or qemu+ssh://user@host/system)."
  type        = string
  default     = "qemu:///system"
}
variable "libvirt_pool" {
  description = "libvirt storage pool name."
  type        = string
  default     = "default"
}
variable "libvirt_network" {
  description = "libvirt network name."
  type        = string
  default     = "default"
}
variable "libvirt_base_image" {
  description = "Path/URL to Ubuntu 24.04 cloud image for libvirt."
  type        = string
  default     = "https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
}
variable "libvirt_manager_memory_mb" {
  type    = number
  default = 4096
}
variable "libvirt_manager_vcpus" {
  type    = number
  default = 2
}
variable "libvirt_worker_memory_mb" {
  type    = number
  default = 4096
}
variable "libvirt_worker_vcpus" {
  type    = number
  default = 2
}

# --- obs-stack bootstrap (used by manager cloud-init) ---
variable "obs_repo_url" {
  description = "Git repo URL for obs-stack (cloned on manager at boot). Empty = skip bootstrap."
  type        = string
  default     = ""
}
variable "obs_repo_ref" {
  description = "Git ref/branch to checkout for obs-stack."
  type        = string
  default     = "main"
}
variable "obs_stack_name" {
  description = "Docker Swarm stack name."
  type        = string
  default     = "obs-stack"
}
