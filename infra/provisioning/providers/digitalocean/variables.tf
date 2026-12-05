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
  type = string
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
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "image" {
  type    = string
  default = "ubuntu-24-04-x64"
}

variable "vpc_uuid" {
  type        = string
  default     = null
  description = "Existing DO VPC UUID. If null, droplet uses region default VPC."
}
