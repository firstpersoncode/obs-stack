terraform {
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = ">= 0.7.6"
    }
  }
}

variable "libvirt_uri" { type = string }
variable "libvirt_pool" { type = string }
variable "libvirt_network" { type = string }
variable "memory_mb" { type = number }
variable "vcpus" { type = number }

# contract vars
variable "name" { type = string }
variable "role" { type = string }
variable "region" { type = string }
variable "instance_type" { type = string }
variable "image" { type = string }
variable "ssh_public_key" { type = string }
variable "ssh_allowed_cidr" { type = string }
variable "vpc_cidr" { type = string }
variable "user_data" { type = string, sensitive = true }
variable "tags" { type = map(string), default = {} }


resource "libvirt_volume" "base" {
  name   = "${var.name}-base.qcow2"
  pool   = var.libvirt_pool
  source = var.image
  format = "qcow2"
}

resource "libvirt_volume" "disk" {
  name           = "${var.name}.qcow2"
  pool           = var.libvirt_pool
  base_volume_id = libvirt_volume.base.id
  size           = 20 * 1024 * 1024 * 1024
}

resource "libvirt_cloudinit_disk" "init" {
  name      = "${var.name}-cloudinit.iso"
  pool      = var.libvirt_pool
  user_data = var.user_data
  meta_data = yamlencode({ instance-id = var.name, local-hostname = var.name })
}

resource "libvirt_domain" "vm" {
  name   = var.name
  memory = var.memory_mb
  vcpu   = var.vcpus

  cloudinit = libvirt_cloudinit_disk.init.id

  disk {
    volume_id = libvirt_volume.disk.id
  }

  network_interface {
    network_name   = var.libvirt_network
    wait_for_lease = true
  }

  console {
    type        = "pty"
    target_port = "0"
    target_type = "serial"
  }

  cpu {
    mode = "host-passthrough"
  }
}

output "instance_id" { value = libvirt_domain.vm.id }
output "public_ip"   { value = try(libvirt_domain.vm.network_interface[0].addresses[0], "") }
output "private_ip"  { value = try(libvirt_domain.vm.network_interface[0].addresses[0], "") }
output "hostname"    { value = var.name }
output "role"        { value = var.role }
