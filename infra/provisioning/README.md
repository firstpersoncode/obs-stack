# obs-stack machine provisioning (Terraform + cloud-init)

Zero-touch provisioning of VPS instances for obs-stack. Terraform manages
infrastructure; cloud-init installs Docker and joins Docker Swarm.

Design source: Notion "Design: Zero-touch Machine Provisioning (Terraform + cloud-init)"
(Kanban `t_8f5168ea`). ADR: "obs-stack as PaaS — Product Direction and Architecture Boundary".
Implementation: Kanban `t_ab1ab05d`.

## What this delivers

- **Provider-agnostic contract** (same variables/outputs) across AWS, Azure, GCP, DigitalOcean, Hetzner.
- **Cloud-init templates** for manager and worker nodes (Docker install, UFW, Swarm init/join).
- **No secrets in cloud-init / Terraform state values** — join tokens are generated on the manager and stored/fetched via the configured secret backend using instance identity.
- **Swarm ports locked to VPC CIDR**; SSH locked to admin CIDR; only 80/443 public on managers.
- **Examples** for single-node and swarm-cluster.

## Layout

```
infra/provisioning/
  README.md
  versions.tf                  # root (convenience only)
  variables.tf                 # shared contract (reference)
  outputs.tf                   # shared contract (reference)
  main.tf                      # placeholder (instantiate a provider module directly)
  modules/
    cloudinit/                 # renders cloud-init with provider-specific secret helpers
  cloud-init/
    manager.yaml.tftpl
    worker.yaml.tftpl
  providers/
    aws/          main.tf variables.tf outputs.tf versions.tf
    azure/
    gcp/
    digitalocean/
    hetzner/
  examples/
    single-node/
    swarm-cluster/
  tests/
    render-and-validate.sh     # local render/validate/smoke (no cloud creds)
```

> Terraform cannot select a provider dynamically. Instantiate `providers/<name>` directly (recommended), or compose via a wrapper.

## Common node contract

**Inputs (all providers)**

| Name | Type | Description |
|---|---|---|
| `name` | string | Node name / hostname |
| `role` | string | `manager` or `worker` |
| `region` | string | Provider region/zone/location |
| `instance_type` | string | Provider size (see sizing) |
| `ssh_public_key` | string | SSH public key (ed25519 recommended) |
| `ssh_allowed_cidr` | string | Admin CIDR for SSH |
| `swarm_manager_ip` | string | Manager IP for worker join (workers) |
| `secret_manager` | object | Secret backend config (no secret values) |
| `domain` | string | FQDN for DNS A record (optional, manager) |
| `dns_zone` | string | DNS zone id/name (optional) |
| `tags` | map(string) | Tags/labels (`client`, `env`, `role`) |
| `vpc_cidr` | string | CIDR for Swarm intra-cluster firewall rules |

**Outputs (all providers):** `instance_id`, `public_ip`, `private_ip`, `hostname`.

Provider-specific inputs (network IDs, project/resource group, etc.) are documented in each `providers/<name>/variables.tf`.

## Secret backend (no secrets in cloud-init)

`secret_manager` config (values are names/addresses only, never secret material):

```hcl
secret_manager = {
  provider         = "aws" | "azure" | "gcp" | "vault" | "none" # none = DEV ONLY
  path             = "obs-stack/<deployment>"
  aws_region       = "..."          # aws
  azure_vault_name = "..."          # azure
  gcp_project      = "..."          # gcp
  vault_addr       = "https://..."  # vault
}
```

Boot-time behavior (uses instance identity, not baked secrets):
- **Manager**: `docker swarm init` → stores worker/manager join tokens at `${path}/swarm/*-join-token`.
- **Worker**: retries fetching `${path}/swarm/worker-join-token`, then `docker swarm join`.

Provider commands used on-instance (install/identity prerequisites):
- AWS: `aws secretsmanager {create-secret,put-secret-value,get-secret-value}` (instance profile / IAM role).
- Azure: `az keyvault secret {set,show}` (VM managed identity; Key Vault access).
- GCP: `gcloud secrets {create,versions add,versions access}` (service account).
- Vault: `vault kv {put,get}` (Vault agent / instance auth preconfigured).
- `none`: **dev/test only** — writes token to local `/etc/obs-stack/secrets/` (root-only). Not for production.

> For DO/Hetzner production, prefer Vault (self-hosted) or an external secret manager. DO/Hetzner have no native instance identity to a secret manager; see design doc §8.

## Firewall / security

- Public (manager): TCP 22 (admin CIDR only), 80, 443.
- Swarm (VPC CIDR only): TCP 2377, TCP/UDP 7946, UDP 4789.
- Workers: no 80/443 public.
- UFW on-host + provider firewall/security group (defense in depth).
- SSH: key-only, password auth disabled, root login disabled.
- No secrets in cloud-init; no plaintext secrets in Terraform state.

## Sizing & cost (monthly, on-demand, USD, approximate 2026 — verify before purchase)

| Tier | vCPU | RAM | Disk |
|---|---:|---:|---:|
| MVP single machine | 2 | 4 GB | 40 GB |
| Business single machine | 4 | 8 GB | 80 GB |
| Swarm manager | 4 | 8 GB | 80 GB |
| Swarm worker | 2-4 | 4-8 GB | 40 GB |

| Provider | Size | Type | ~$/mo |
|---|---|---|---:|
| Hetzner | 2 vCPU / 4 GB | CX22 | ~5 |
| Hetzner | 4 vCPU / 8 GB | CX32 | ~10 |
| DigitalOcean | 2 vCPU / 4 GB | s-2vcpu-4gb | ~24 |
| DigitalOcean | 4 vCPU / 8 GB | s-4vcpu-8gb | ~48 |
| AWS | 2 vCPU / 4 GB | t3.medium | ~30 |
| AWS | 4 vCPU / 8 GB | t3.large | ~60 |
| Azure | 2 vCPU / 4 GB | B2s | ~30 |
| Azure | 4 vCPU / 8 GB | B2ms | ~60 |
| GCP | 2 vCPU / 4 GB | e2-medium | ~25 |
| GCP | 4 vCPU / 8 GB | e2-standard-2 | ~50 |

Notes: verify current pricing; use reserved/savings plans for steady clients (30-60% off). Tag all resources (`client`, `env`, `role`) for cost attribution. Add billing budget alerts per client.

## Usage

### 1) Prereqs
- Terraform >= 1.5
- Provider credentials configured in your environment (never committed). Examples:
  - Hetzner: `export TF_VAR_hcloud_token=...` (or tfvars, gitignored)
  - AWS: `AWS_PROFILE` / env creds; instance profile for secret access
  - Azure: `az login` / service principal; VM managed identity for Key Vault
  - GCP: `gcloud auth application-default login`; service account for Secret Manager
  - DigitalOcean: `DIGITALOCEAN_TOKEN`
- An SSH keypair (ed25519): `ssh-keygen -t ed25519 -f ~/.ssh/obs_deploy`

### 2) Single node (Hetzner example)

```bash
cd infra/provisioning/examples/single-node
cp terraform.tfvars.example terraform.tfvars   # fill token locally, DO NOT COMMIT
terraform init
terraform plan
terraform apply
# then:
ssh deploy@$(terraform output -raw manager_public_ip) 'docker node ls && docker ps'
```

### 3) Swarm cluster (1 manager + N workers)

```bash
cd infra/provisioning/examples/swarm-cluster
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform apply -var='worker_count=2'
ssh deploy@$(terraform output -raw manager_public_ip) 'docker node ls'
```

Workers auto-join (cloud-init retries token fetch for ~10 minutes). Confirm
manager/worker nodes show in `docker node ls`.

### 4) Provider-specific apply (direct module)

```hcl
module "node" {
  source           = "./providers/aws"
  name             = "obs-stack-mgr-1"
  role             = "manager"
  region           = "ap-southeast-1"
  instance_type    = "t3.medium"
  ssh_public_key   = file("~/.ssh/id_ed25519.pub")
  ssh_allowed_cidr = "203.0.113.10/32"
  vpc_id           = "vpc-..."
  subnet_id        = "subnet-..."
  secret_manager   = { provider = "aws", path = "obs-stack/prod", aws_region = "ap-southeast-1" }
}
```

## Validation / tests (no cloud creds required)

```bash
# render + structural checks + terraform fmt/validate (offline-safe where possible)
bash infra/provisioning/tests/render-and-validate.sh
```

The test script:
- `terraform fmt -check` on the provisioning tree
- renders manager/worker cloud-init via `terraform console` (templatefile) and asserts required security properties (no password auth, no baked tokens, firewall rules present, swarm init/join present)
- runs `terraform init -backend=false && terraform validate` per provider module and examples
- runs a **local Docker Swarm join smoke test** (docker CLI) proving the init/join flow works end-to-end on this machine (no cloud resources)

> Real cloud provisioning (the "zero-touch" end-to-end) requires provider credentials and creates paid resources. Run it only with explicit approval and a confirmed target; see the design doc and AGENTS.md safety rules.

## Operational notes

- **OS**: Ubuntu 24.04 LTS (default images in modules).
- **DNS**: optional module-level DNS hooks (Route53/DO DNS/Azure DNS/GCP DNS). Ensure DNS exists before TLS issuance.
- **TLS**: out of scope here (certbot/ACME is a follow-up; obs-stack prod expects cert paths).
- **State**: use a remote encrypted backend per environment (S3+Dynamo, GCS, AzureRM, TF Cloud). Never commit state.
- **Scaling**: `terraform apply -var='worker_count=N'` (swarm-cluster example) adds workers that auto-join.
- **Destroy**: `terraform destroy` (only with explicit approval; confirm target). 

## Known limitations / follow-ups

- DO/Hetzner have no native instance-identity secret manager; production should use Vault (or a controlled alternative). `secret_manager.provider="none"` is dev-only.
- Manager advertise IP defaults to primary IP auto-detected at boot; for private-overlay multi-node on complex networks, pass an explicit advertise/private IP via a wrapper.
- Cloud-init installs Docker via `get.docker.com` (convenience). For hardened production, pin Docker packages / use a vetted image.
- TLS automation and GitOps bootstrap on the node are tracked separately.
