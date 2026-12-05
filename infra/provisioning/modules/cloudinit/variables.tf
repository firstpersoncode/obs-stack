variable "role" {
  type = string
  validation {
    condition     = contains(["manager", "worker"], var.role)
    error_message = "role must be manager or worker"
  }
}

variable "hostname" { type = string }
variable "ssh_public_key" { type = string }
variable "admin_cidr" { type = string }
variable "vpc_cidr" { type = string }
variable "private_ip" { type = string }
variable "manager_ip" { type = string }
variable "secret_manager" { type = any }
