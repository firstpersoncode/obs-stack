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

variable "ami_id" {
  type        = string
  default     = ""
  description = "Optional AMI override. If empty, latest Ubuntu 24.04 LTS is used."
}

variable "subnet_id" {
  type        = string
  description = "Subnet to place the instance in."
}

variable "vpc_id" {
  type        = string
  description = "VPC id (for security group)."
}

variable "instance_profile_name" {
  type        = string
  default     = ""
  description = "IAM instance profile name with permission to read/write the configured secret path."
}

variable "associate_public_ip" {
  type    = bool
  default = true
}
