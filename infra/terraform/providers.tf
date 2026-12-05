# Provider configuration. Unused providers are configured with inert defaults so
# a single root can serve all environments (only selected modules are instantiated).
# Real credentials come from env vars / tfvars for the active provider.

provider "libvirt" {
  uri = var.libvirt_uri
}

provider "hcloud" {
  token = var.hcloud_token != "" ? var.hcloud_token : "unused-dummy-token"
}

provider "aws" {
  region = var.region != "" ? var.region : "us-east-1"
  # Credentials via AWS_* env / profile / instance role. No secrets in code.

  skip_credentials_validation = var.cloud_provider != "aws"
  skip_metadata_api_check     = var.cloud_provider != "aws"
  skip_requesting_account_id  = var.cloud_provider != "aws"

  access_key = var.cloud_provider == "aws" ? null : "mock"
  secret_key = var.cloud_provider == "aws" ? null : "mock"
}

provider "azurerm" {
  features {}
  subscription_id = var.cloud_provider == "azure" && var.azure_subscription_id != "" ? var.azure_subscription_id : "00000000-0000-0000-0000-000000000000"
}

provider "digitalocean" {
  token = var.digitalocean_token != "" ? var.digitalocean_token : "unused-dummy-token"
}

