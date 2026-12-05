locals {
  hostname = var.name
  labels   = merge(var.tags, { role = var.role, managed_by = "terraform", stack = "obs-stack" })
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

  # Swarm intra-cluster (from VPC CIDR)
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

module "cloudinit" {
  source         = "../../modules/cloudinit"
  role           = var.role
  hostname       = local.hostname
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  # advertise_ip empty => manager auto-detects primary IP at boot.
  # For private-network Swarm, pass the private IP via a wrapper/module.
  private_ip     = ""
  manager_ip     = var.swarm_manager_ip
  secret_manager = var.secret_manager
}

resource "hcloud_server" "this" {
  name         = var.name
  image        = var.image
  server_type  = var.instance_type
  location     = var.region
  ssh_keys     = [hcloud_ssh_key.this.id]
  firewall_ids = [hcloud_firewall.this.id]
  labels       = local.labels
  user_data    = module.cloudinit.user_data

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  lifecycle {
    ignore_changes = [user_data]
  }
}
