locals {
  hostname = var.name
  labels   = merge({ role = var.role, managed_by = "terraform", stack = "obs-stack" }, { for k, v in var.tags : lower(replace(k, "/[^a-z0-9_-]/", "-")) => lower(replace(v, "/[^a-z0-9_-]/", "-")) })
}

resource "google_compute_firewall" "ssh" {
  name    = "${var.name}-ssh"
  network = var.network
  project = var.project

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
  source_ranges = [var.ssh_allowed_cidr]
  target_tags   = ["${var.name}"]
}

resource "google_compute_firewall" "public" {
  count   = var.role == "manager" ? 1 : 0
  name    = "${var.name}-public"
  network = var.network
  project = var.project

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }
  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["${var.name}"]
}

resource "google_compute_firewall" "swarm" {
  name    = "${var.name}-swarm"
  network = var.network
  project = var.project

  allow {
    protocol = "tcp"
    ports    = ["2377", "7946"]
  }
  allow {
    protocol = "udp"
    ports    = ["7946", "4789"]
  }
  source_ranges = [var.vpc_cidr]
  target_tags   = ["${var.name}"]
}

module "cloudinit" {
  source         = "../../modules/cloudinit"
  role           = var.role
  hostname       = local.hostname
  ssh_public_key = var.ssh_public_key
  admin_cidr     = var.ssh_allowed_cidr
  vpc_cidr       = var.vpc_cidr
  private_ip     = ""
  manager_ip     = var.swarm_manager_ip
  secret_manager = var.secret_manager
}

resource "google_compute_instance" "this" {
  name         = var.name
  machine_type = var.instance_type
  zone         = var.region
  project      = var.project
  tags         = ["${var.name}", "obs-stack", var.role]
  labels       = local.labels

  boot_disk {
    initialize_params {
      image = var.image
      size  = 40
      type  = "pd-balanced"
    }
  }

  network_interface {
    network    = var.network
    subnetwork = var.subnetwork != "" ? var.subnetwork : null
    access_config {} # ephemeral public IP
  }

  metadata = {
    ssh-keys  = "deploy:${var.ssh_public_key}"
    user-data = module.cloudinit.user_data
  }

  service_account {
    email  = var.service_account_email != "" ? var.service_account_email : null
    scopes = ["cloud-platform"]
  }

  lifecycle {
    ignore_changes = [metadata["user-data"]]
  }
}

resource "google_dns_record_set" "a" {
  count        = (var.domain != "" && var.dns_zone != "") ? 1 : 0
  name         = "${var.domain}."
  managed_zone = var.dns_zone
  project      = var.dns_project != "" ? var.dns_project : var.project
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_instance.this.network_interface[0].access_config[0].nat_ip]
}
