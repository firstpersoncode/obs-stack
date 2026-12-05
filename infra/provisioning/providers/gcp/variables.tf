variable "name" {
  type = string
}

variable "role" {
  type    = string
  default = "manager"
  validation {
    condition     = contains(["manager", "worker"], var.role)
    error_message = "role must be manager or worker"
  }
}

variable "region" {
  type        = string
  description = "GCP zone, e.g. asia-southeast1-a"
}

variable "instance_type" {
  type = string
}

variable "ssh_public_key" {
  type = string
}

variable "ssh_allowed_cidr" {
  type = string
}

variable "swarm_manager_ip" {
  type    = string
  default = ""
}

variable "secret_manager" {
  type = any
}

variable "domain" {
  type    = string
  default = ""
}

variable "dns_zone" {
  type    = string
  default = ""
} # Cloud DNS managed zone name

variable "dns_project" {
  type    = string
  default = ""
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "project" {
  type = string
}

variable "network" {
  type    = string
  default = "default"
}

variable "subnetwork" {
  type    = string
  default = ""
}

variable "image" {
  type    = string
  default = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
}

variable "service_account_email" {
  type        = string
  default     = ""
  description = "SA with Secret Manager access. Empty uses default compute SA."
}
