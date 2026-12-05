terraform {
  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = ">= 1.49.0"
    }
  }
}

variable "hcloud_token" {
  type      = string
  sensitive = true
}
variable "domain" {
  type    = string
  default = ""
}
variable "dns_zone" {
  type    = string
  default = ""
}
variable "swarm_manager_ip" {
  type    = string
  default = ""
}

# contract vars
variable "name" { type = string }
variable "role" { type = string }
variable "region" { type = string }
variable "instance_type" { type = string }
variable "image" { type = string }
variable "ssh_public_key" { type = string }
variable "ssh_allowed_cidr" { type = string }
variable "vpc_cidr" { type = string }
variable "user_data" {
  type      = string
  sensitive = true
}
variable "tags" {
  type    = map(string)
  default = {}
}

locals {
  labels = merge(var.tags, { role = var.role, name = var.name })
}

resource "hcloud_ssh_key" "this" {
  name       = "${var.name}-deploy"
  public_key = var.ssh_public_key
  labels     = local.labels
}

resource "hcloud_firewall" "this" {
  name   = "${var.name}-fw"
  labels = local.labels

  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "22"
    source_ips = [var.ssh_allowed_cidr]
  }
  dynamic "rule" {
    for_each = var.role == "manager" ? [1] : []
    content {
      direction  = "in"
      protocol   = "tcp"
      port       = "80"
      source_ips = ["0.0.0.0/0", "::/0"]
    }
  }
  dynamic "rule" {
    for_each = var.role == "manager" ? [1] : []
    content {
      direction  = "in"
      protocol   = "tcp"
      port       = "443"
      source_ips = ["0.0.0.0/0", "::/0"]
    }
  }
  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "2377"
    source_ips = [var.vpc_cidr]
  }
  rule {
    direction  = "in"
    protocol   = "tcp"
    port       = "7946"
    source_ips = [var.vpc_cidr]
  }
  rule {
    direction  = "in"
    protocol   = "udp"
    port       = "7946"
    source_ips = [var.vpc_cidr]
  }
  rule {
    direction  = "in"
    protocol   = "udp"
    port       = "4789"
    source_ips = [var.vpc_cidr]
  }
}

resource "hcloud_server" "this" {
  name         = var.name
  image        = var.image != "" ? var.image : "ubuntu-24.04"
  server_type  = var.instance_type
  location     = var.region
  ssh_keys     = [hcloud_ssh_key.this.id]
  firewall_ids = [hcloud_firewall.this.id]
  labels       = local.labels
  user_data    = var.user_data

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  lifecycle {
    ignore_changes = [user_data]
  }
}

output "instance_id" { value = hcloud_server.this.id }
output "public_ip" { value = hcloud_server.this.ipv4_address }
output "private_ip" { value = hcloud_server.this.ipv4_address }
output "hostname" { value = var.name }
output "role" { value = var.role }
