terraform {
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = ">= 2.34.0"
    }
  }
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

# digitalocean-specific
variable "vpc_uuid" {
  type    = string
  default = ""
}

locals {
  do_tags = distinct(concat(["obs-stack", var.role, "managed-by-terraform"], [for k, v in var.tags : "${k}:${v}"]))
}

resource "digitalocean_ssh_key" "this" {
  name       = "${var.name}-deploy"
  public_key = var.ssh_public_key
}

resource "digitalocean_droplet" "this" {
  name       = var.name
  image      = var.image != "" ? var.image : "ubuntu-24-04-x64"
  size       = var.instance_type
  region     = var.region
  vpc_uuid   = var.vpc_uuid != "" ? var.vpc_uuid : null
  ssh_keys   = [digitalocean_ssh_key.this.fingerprint]
  tags       = local.do_tags
  user_data  = var.user_data
  monitoring = true

  lifecycle {
    ignore_changes = [user_data]
  }
}

resource "digitalocean_firewall" "this" {
  name        = "${var.name}-fw"
  droplet_ids = [digitalocean_droplet.this.id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = [var.ssh_allowed_cidr]
  }

  dynamic "inbound_rule" {
    for_each = var.role == "manager" ? [1] : []
    content {
      protocol         = "tcp"
      port_range       = "80"
      source_addresses = ["0.0.0.0/0", "::/0"]
    }
  }
  dynamic "inbound_rule" {
    for_each = var.role == "manager" ? [1] : []
    content {
      protocol         = "tcp"
      port_range       = "443"
      source_addresses = ["0.0.0.0/0", "::/0"]
    }
  }

  inbound_rule {
    protocol         = "tcp"
    port_range       = "2377"
    source_addresses = [var.vpc_cidr]
  }
  inbound_rule {
    protocol         = "tcp"
    port_range       = "7946"
    source_addresses = [var.vpc_cidr]
  }
  inbound_rule {
    protocol         = "udp"
    port_range       = "7946"
    source_addresses = [var.vpc_cidr]
  }
  inbound_rule {
    protocol         = "udp"
    port_range       = "4789"
    source_addresses = [var.vpc_cidr]
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

output "instance_id" { value = tostring(digitalocean_droplet.this.id) }
output "public_ip" { value = digitalocean_droplet.this.ipv4_address }
output "private_ip" { value = coalesce(digitalocean_droplet.this.ipv4_address_private, digitalocean_droplet.this.ipv4_address) }
output "hostname" { value = digitalocean_droplet.this.name }
output "role" { value = var.role }
