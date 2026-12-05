# Provider configuration. Unused providers are configured with inert defaults so
# a single root can serve all environments (only selected modules are instantiated).
# Real credentials come from env vars / tfvars for the active provider.
#
# NOTE: AzureRM v4 validates/authenticates at plan time. When planning non-Azure
# environments, either set dummy ARM_* env vars (ARM_SUBSCRIPTION_ID/TENANT_ID/
# CLIENT_ID/CLIENT_SECRET) or plan with -target for the selected provider modules.
# For real Azure use, export ARM_* or set azure_* tfvars and cloud_provider="azure".

provider "libvirt" {
  uri = var.libvirt_uri
}

provider "hcloud" {
  # Hetzner validates token format even when no hcloud resources are planned.
  # Use a 64-char dummy placeholder when not active.
  token = var.hcloud_token != "" ? var.hcloud_token : "0000000000000000000000000000000000000000000000000000000000000000"
}

provider "aws" {
  region = var.cloud_provider == "aws" ? var.region : "us-east-1"
  # Credentials via AWS_* env / profile / instance role. No secrets in code.

  skip_credentials_validation = var.cloud_provider != "aws"
  skip_metadata_api_check     = var.cloud_provider != "aws"
  skip_requesting_account_id  = var.cloud_provider != "aws"

  access_key = var.cloud_provider == "aws" ? null : "mock_access_key"
  secret_key = var.cloud_provider == "aws" ? null : "mock_secret_key"
}

provider "azurerm" {
  features {}

  subscription_id = var.azure_subscription_id != "" ? var.azure_subscription_id : "00000000-0000-0000-0000-000000000001"
  tenant_id       = var.azure_tenant_id != "" ? var.azure_tenant_id : null
  client_id       = var.azure_client_id != "" ? var.azure_client_id : null
  client_secret   = var.azure_client_secret != "" ? var.azure_client_secret : null

  # Use Azure CLI auth only when targeting Azure.
  use_cli  = var.cloud_provider == "azure"
  use_msi  = false
  use_oidc = false

  resource_provider_registrations = "none"
}

provider "digitalocean" {
  token = var.digitalocean_token != "" ? var.digitalocean_token : "unused-dummy-token"
}
