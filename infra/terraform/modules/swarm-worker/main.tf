# Renders worker cloud-init. Identical across dev/prod/providers.

variable "hostname" {
  type = string
}
variable "ssh_public_key" {
  type = string
}
variable "admin_cidr" {
  type = string
}
variable "vpc_cidr" {
  type = string
}
variable "manager_ip" {
  type = string
}
variable "secret_manager" {
  type = any
}

locals {
  sm          = var.secret_manager
  sm_provider = try(local.sm.provider, "none")
  secret_path = try(local.sm.path, "obs-stack/default")

  secret_cli_install = {
    aws   = <<-SCRIPT
      if ! command -v aws >/dev/null 2>&1; then
        apt-get update -y && apt-get install -y unzip >/dev/null
        curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
        unzip -q /tmp/awscliv2.zip -d /tmp && /tmp/aws/install >/dev/null
        rm -rf /tmp/aws /tmp/awscliv2.zip
      fi
    SCRIPT
    azure = <<-SCRIPT
      if ! command -v az >/dev/null 2>&1; then
        curl -sL https://aka.ms/InstallAzureCLIDeb | bash >/dev/null
      fi
    SCRIPT
    gcp   = <<-SCRIPT
      if ! command -v gcloud >/dev/null 2>&1; then
        apt-get update -y && apt-get install -y apt-transport-https gnupg >/dev/null
        echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" > /etc/apt/sources.list.d/google-cloud-sdk.list
        curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg | gpg --dearmor -o /usr/share/keyrings/cloud.google.gpg
        apt-get update -y && apt-get install -y google-cloud-cli >/dev/null
      fi
    SCRIPT
    vault = <<-SCRIPT
      if ! command -v vault >/dev/null 2>&1; then
        apt-get update -y && apt-get install -y gnupg software-properties-common >/dev/null
        wget -O- https://apt.releases.hashicorp.com/gpg | gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
        echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" > /etc/apt/sources.list.d/hashicorp.list
        apt-get update -y && apt-get install -y vault >/dev/null
      fi
    SCRIPT
    none  = ""
  }

  secret_get_script = {
    aws   = <<-SCRIPT
      obs_secret_get() {
        local name="$1"
        local region="${try(local.sm.aws_region, "")}"
        local region_arg=""
        if [ -n "$region" ]; then region_arg="--region $region"; fi
        aws secretsmanager get-secret-value --secret-id "$name" --query SecretString --output text $region_arg
      }
    SCRIPT
    azure = <<-SCRIPT
      obs_secret_get() {
        local name="$1"
        local vault="${try(local.sm.azure_vault_name, "")}"
        local kv_name
        kv_name="$(echo "$name" | tr '/' '-' | tr '_' '-')"
        az login --identity --allow-no-subscriptions >/dev/null 2>&1 || true
        az keyvault secret show --vault-name "$vault" --name "$kv_name" --query value -o tsv
      }
    SCRIPT
    gcp   = <<-SCRIPT
      obs_secret_get() {
        local name="$1"
        local project="${try(local.sm.gcp_project, "")}"
        local gname
        gname="$(echo "$name" | tr '/' '-' | tr '_' '-')"
        gcloud secrets versions access latest --secret="$gname" --project="$project"
      }
    SCRIPT
    vault = <<-SCRIPT
      obs_secret_get() {
        local name="$1"
        export VAULT_ADDR="${try(local.sm.vault_addr, "")}"
        vault kv get -field=value "secret/$name"
      }
    SCRIPT
    none  = <<-SCRIPT
      obs_secret_get() {
        # DEV ONLY local read (matches none put).
        local name="$1"
        local safe
        safe="$(echo "$name" | tr '/' '_')"
        cat "/etc/obs-stack/secrets/$safe"
      }
    SCRIPT
  }

  install_script = lookup(local.secret_cli_install, local.sm_provider, "")
  get_script     = lookup(local.secret_get_script, local.sm_provider, local.secret_get_script["none"])

  user_data = templatefile("${path.module}/../../../cloud-init/worker.yaml", {
    hostname          = var.hostname
    ssh_public_key    = var.ssh_public_key
    admin_cidr        = var.admin_cidr
    vpc_cidr          = var.vpc_cidr
    manager_ip        = var.manager_ip
    secret_path       = local.secret_path
    secret_get_script = indent(6, trimspace(join("\n", compact([local.install_script, local.get_script]))))
  })
}

output "user_data" {
  value     = local.user_data
  sensitive = true
}

output "secret_path" {
  value = local.secret_path
}
