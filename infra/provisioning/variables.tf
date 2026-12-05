# Root-level variables (shared contract). Provider-specific modules under
# providers/<name>/ expose the same contract. Use examples/* as entrypoints.

variable "name" {
  description = "Deployment / node name prefix."
  type        = string
}

variable "role" {
  description = "Node role: manager or worker."
  type        = string
  default     = "manager"
  validation {
    condition     = contains(["manager", "worker"], var.role)
    error_message = "role must be manager or worker."
  }
}

variable "region" {
  description = "Provider region/zone/location."
  type        = string
}

variable "instance_type" {
  description = "Provider-specific instance size (see README sizing table)."
  type        = string
}

variable "ssh_public_key" {
  description = "SSH public key injected into the node."
  type        = string
}

variable "ssh_allowed_cidr" {
  description = "CIDR allowed to reach SSH (admin IP / bastion)."
  type        = string
  default     = "0.0.0.0/0"
}

variable "swarm_manager_ip" {
  description = "Manager private/public IP for worker join (required when role=worker)."
  type        = string
  default     = ""
}

variable "secret_manager" {
  description = <<-EOT
    Secret backend configuration. No secret values are passed here; only
    non-sensitive config the node uses to store/fetch the Swarm join token
    via instance identity.
    Fields:
      provider   = "aws" | "azure" | "gcp" | "vault" | "none"
      path       = base secret path, e.g. "obs-stack/prod"
      aws_region = (aws) region for secretsmanager CLI
      vault_addr = (vault) Vault address
      gcp_project= (gcp) project id
      azure_vault_name = (azure) Key Vault name
  EOT
  type        = any
  default = {
    provider = "none"
    path     = "obs-stack/default"
  }
}

variable "domain" {
  description = "FQDN for DNS A record (manager only). Empty disables DNS."
  type        = string
  default     = ""
}

variable "dns_zone" {
  description = "DNS zone managed by Terraform (provider-specific meaning)."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Common resource tags/labels."
  type        = map(string)
  default     = {}
}

variable "vpc_cidr" {
  description = "CIDR for Swarm intra-cluster firewall rules."
  type        = string
  default     = "10.0.0.0/16"
}
