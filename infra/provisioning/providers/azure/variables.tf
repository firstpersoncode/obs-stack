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
  description = "Azure location, e.g. southeastasia"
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
} # Azure DNS zone name

variable "dns_zone_resource_group" {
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

variable "resource_group_name" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "admin_username" {
  type    = string
  default = "deploy"
}

variable "image_reference" {
  type = object({
    publisher = string
    offer     = string
    sku       = string
    version   = string
  })
  default = {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }
}
