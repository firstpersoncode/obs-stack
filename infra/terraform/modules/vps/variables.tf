# Provider-agnostic VPS module interface (contract).
# Provider implementations under infra/terraform/providers/<name>/ MUST accept
# these variables and return these outputs. This keeps dev/prod swappable via
# tfvars only.

variable "name" {
  description = "Node name/hostname."
  type        = string
}

variable "role" {
  description = "Swarm role: manager or worker."
  type        = string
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
  description = "Provider-specific size."
  type        = string
}

variable "image" {
  description = "Base OS image (provider-specific meaning)."
  type        = string
  default     = ""
}

variable "ssh_public_key" {
  description = "SSH public key for the deploy user."
  type        = string
}

variable "ssh_allowed_cidr" {
  description = "CIDR allowed to SSH."
  type        = string
  default     = "0.0.0.0/0"
}

variable "vpc_cidr" {
  description = "CIDR for Swarm intra-cluster traffic."
  type        = string
  default     = "10.0.0.0/16"
}

variable "user_data" {
  description = "Rendered cloud-init user-data."
  type        = string
  sensitive   = true
}

variable "tags" {
  description = "Common tags/labels."
  type        = map(string)
  default     = {}
}
