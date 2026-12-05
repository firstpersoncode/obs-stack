locals {
  sm          = var.secret_manager
  sm_provider = try(local.sm.provider, "none")
  secret_path = try(local.sm.path, "obs-stack/default")

  # CLI install helpers (run at boot via cloud-init runcmd context; scripts also
  # guard with command -v). Kept minimal for zero-touch.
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

  # Secret helper scripts run on the instance at boot using INSTANCE IDENTITY.
  # No secret values are baked into cloud-init.
  secret_put_script = {
    aws   = <<-SCRIPT
      obs_secret_put() {
        local name="$1" value="$2"
        local region="${try(local.sm.aws_region, "")}"
        local region_arg=""
        if [ -n "$region" ]; then region_arg="--region $region"; fi
        # create is idempotent-safe: ignore "already exists"
        aws secretsmanager create-secret --name "$name" $region_arg >/dev/null 2>&1 || true
        aws secretsmanager put-secret-value --secret-id "$name" --secret-string "$value" $region_arg >/dev/null
      }
    SCRIPT
    azure = <<-SCRIPT
      obs_secret_put() {
        local name="$1" value="$2"
        local vault="${try(local.sm.azure_vault_name, "")}"
        # Key Vault secret names cannot contain '/'; map path segments to '--'
        local kv_name
        kv_name="$(echo "$name" | tr '/' '-' | tr '_' '-')"
        az login --identity --allow-no-subscriptions >/dev/null 2>&1 || true
        az keyvault secret set --vault-name "$vault" --name "$kv_name" --value "$value" >/dev/null
      }
    SCRIPT
    gcp   = <<-SCRIPT
      obs_secret_put() {
        local name="$1" value="$2"
        local project="${try(local.sm.gcp_project, "")}"
        local gname
        gname="$(echo "$name" | tr '/' '-' | tr '_' '-')"
        gcloud secrets create "$gname" --project="$project" --replication-policy=automatic >/dev/null 2>&1 || true
        printf '%s' "$value" | gcloud secrets versions add "$gname" --project="$project" --data-file=- >/dev/null
      }
    SCRIPT
    vault = <<-SCRIPT
      obs_secret_put() {
        local name="$1" value="$2"
        export VAULT_ADDR="${try(local.sm.vault_addr, "")}"
        # Assumes Vault agent/instance auth already logged in and VAULT_TOKEN is available.
        vault kv put "secret/$name" value="$value" >/dev/null
      }
    SCRIPT
    none  = <<-SCRIPT
      obs_secret_put() {
        # NO-OP / DEV ONLY: stores token on local disk (root-readable) so the
        # node can still function without a secret backend. NOT for production.
        local name="$1" value="$2"
        local safe
        safe="$(echo "$name" | tr '/' '_')"
        umask 077
        mkdir -p /etc/obs-stack/secrets
        printf '%s' "$value" > "/etc/obs-stack/secrets/$safe"
      }
    SCRIPT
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
  put_script     = lookup(local.secret_put_script, local.sm_provider, local.secret_put_script["none"])
  get_script     = lookup(local.secret_get_script, local.sm_provider, local.secret_get_script["none"])

  template_path = "${path.module}/../../cloud-init/${var.role}.yaml.tftpl"

  user_data = templatefile(local.template_path, {
    hostname          = var.hostname
    ssh_public_key    = var.ssh_public_key
    admin_cidr        = var.admin_cidr
    vpc_cidr          = var.vpc_cidr
    advertise_ip      = var.private_ip
    manager_ip        = var.manager_ip
    secret_path       = local.secret_path
    secret_put_script = indent(6, trimspace(join("\n", compact([local.install_script, local.put_script]))))
    secret_get_script = indent(6, trimspace(join("\n", compact([local.install_script, local.get_script]))))
  })
}
