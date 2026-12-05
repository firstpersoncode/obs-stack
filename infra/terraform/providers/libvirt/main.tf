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
variable "user_data" {
  type      = string
  sensitive = true
}
variable "tags" {
  type    = map(string)
  default = {}
}

# Base image volume (downloaded once per node from image URL/path).
resource "libvirt_volume" "base" {
  name = "${var.name}-base.qcow2"
  pool = var.libvirt_pool

  create = {
    content = {
      url = var.image
    }
  }
}

# Writable overlay disk backed by the base image.
resource "libvirt_volume" "disk" {
  name     = "${var.name}.qcow2"
  pool     = var.libvirt_pool
  capacity = 20 * 1024 * 1024 * 1024

  backing_store = {
    path = libvirt_volume.base.path
    format = {
      type = "qcow2"
    }
  }

  target = {
    format = {
      type = "qcow2"
    }
  }
}

resource "libvirt_cloudinit_disk" "init" {
  name      = "${var.name}-cloudinit.iso"
  user_data = var.user_data
  meta_data = yamlencode({ instance-id = var.name, local-hostname = var.name })
}

# NOTE: dmacvicar/libvirt provider v0.9.x schema (attribute-shaped domain/devices).
# Cloud-init is attached as a CDROM disk sourced from the generated ISO.
resource "libvirt_domain" "vm" {
  name      = var.name
  type      = "kvm"
  memory    = var.memory_mb
  vcpu      = var.vcpus
  running   = true
  autostart = true

  cpu = {
    mode = "host-passthrough"
  }

  os = {
    type         = "hvm"
    type_arch    = "x86_64"
    type_machine = "q35"
  }

  devices = {
    disks = [
      {
        source = {
          volume = {
            pool   = var.libvirt_pool
            volume = libvirt_volume.disk.name
          }
        }
        target = {
          dev = "vda"
          bus = "virtio"
        }
        driver = {
          name = "qemu"
          type = "qcow2"
        }
      },
      {
        device = "cdrom"
        source = {
          file = {
            file = libvirt_cloudinit_disk.init.path
          }
        }
        target = {
          dev = "sda"
          bus = "sata"
        }
        driver = {
          name = "qemu"
          type = "raw"
        }
      }
    ]

    interfaces = [
      {
        type  = "network"
        model = { type = "virtio" }
        source = {
          network = {
            network = var.libvirt_network
          }
        }
      }
    ]

    consoles = [
      {
        type        = "pty"
        target_port = 0
        target_type = "serial"
      }
    ]

    graphics = [
      {
        vnc = {
          auto_port = true
          listen    = "127.0.0.1"
        }
      }
    ]
  }
}

output "instance_id" { value = libvirt_domain.vm.id }
# IP discovery depends on DHCP lease visibility/qemu-guest-agent; not guaranteed.
output "public_ip" { value = "" }
output "private_ip" { value = "" }
output "hostname" { value = var.name }
output "role" { value = var.role }
