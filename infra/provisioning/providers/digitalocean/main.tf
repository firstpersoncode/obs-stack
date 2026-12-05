locals {
  hostname = var.name
  do_tags  = distinct(concat(["obs-stack", var.role, "managed-by-terraform"], [for k, v in var.tags : "${k}:${v}"]))
}

resource "digitalocean_ssh_key" "this" {
  name       = "${var.name}-deploy"
  public_key = var.ssh_public_key
}

module "cloudinit" {
  source         = "../../modules/cloudinit"
  role           = var.role
  hostname       = local.hostname
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  # advertise_ip left empty: manager cloud-init auto-detects primary IP.
  # For VPC-private advertise, set via a wrapper that knows the private IP.
  private_ip     = ""
  manager_ip     = var.swarm_manager_ip
  secret_manager = var.secret_manager
}

resource "digitalocean_droplet" "this" {
  name       = var.name
  image      = var.image
  size       = var.instance_type
  region     = var.region
  vpc_uuid   = var.vpc_uuid
  ssh_keys   = [digitalocean_ssh_key.this.fingerprint]
  tags       = local.do_tags
  user_data  = module.cloudinit.user_data
  monitoring = true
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

# Optional DNS (DO DNS). Creates A record when domain+dns_zone are provided.
resource "digitalocean_record" "a" {
  count  = (var.domain != "" && var.dns_zone != "") ? 1 : 0
  domain = var.dns_zone
  type   = "A"
  name   = trimsuffix(var.domain, ".${var.dns_zone}")
  value  = digitalocean_droplet.this.ipv4_address
  ttl    = 300
}
