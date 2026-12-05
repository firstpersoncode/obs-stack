terraform {
  required_version = ">= 1.5.0"

  required_providers {
    hcloud = {
      source  = "hetznercloud/hcloud"
      version = ">= 1.49.0"
    }
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 3.100"
    }
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = ">= 0.7.6"
    }
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = ">= 2.34.0"
    }
  }
}
