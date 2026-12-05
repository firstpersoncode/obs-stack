# obs-stack infrastructure provisioning (Terraform + cloud-init)

Zero-touch provisioning for obs-stack Swarm nodes. **Same codebase, different
var-file** (`environments/dev.tfvars` or `environments/prod.tfvars`).

- Terraform provisions the machine(s) and renders cloud-init.
- cloud-init installs Docker, hardens SSH/UFW, initializes/joins Docker Swarm.
- No secret values are baked into cloud-init or Terraform vars; join tokens are
  generated on the manager and stored/fetched via the configured secret backend
  using instance identity.

Design: Notion "Design: Zero-touch Machine Provisioning (Terraform + cloud-init)"
(Kanban `t_8f5168ea`). ADR: "obs-stack as PaaS — Product Direction and Architecture Boundary".

## Layout

```
infra/
  cloud-init/
    manager.yaml           # cloud-init template (manager)
    worker.yaml            # cloud-init template (worker)
  terraform/
    main.tf                # root composition (selects provider by cloud_provider)
    variables.tf           # shared inputs
    outputs.tf             # managers/workers outputs
    providers.tf           # provider config (unused providers use inert defaults)
    versions.tf
    environments/
      dev.tfvars           # local libvirt/KVM dev (Swarm)
      prod.tfvars          # cloud prod (hetzner/aws/azure/digitalocean)
    modules/
      swarm-manager/       # renders manager cloud-init (secret-put helper)
      swarm-worker/        # renders worker cloud-init (secret-get helper)
      vps/                 # provider-agnostic contract (docs)
    providers/
      aws/
      azure/
      digitalocean/
      hetzner/
      libvirt/             # dev local VMs
```

## Provider contract (common)

Each provider module accepts the same core inputs: `name, role, region,
instance_type, image, ssh_public_key, ssh_allowed_cidr, vpc_cidr, user_data,
tags` and returns: `instance_id, public_ip, private_ip, hostname, role`.

`cloud_provider` selects the active provider: `libvirt | hetzner | aws | azure | digitalocean`.

## Security model

- SSH: key-only (`PasswordAuthentication no`, `PermitRootLogin no`).
- Firewall: UFW default deny; SSH only from `ssh_allowed_cidr`; 80/443 public on
  managers only; Swarm ports (2377/tcp, 7946 tcp+udp, 4789/udp) allowed only
  from `vpc_cidr`. Provider firewalls/security groups enforce the same rules.
- Secrets: **no secret values** in cloud-init/user-data. Manager stores Swarm
  join tokens at `${secret_path}/swarm/*-join-token` via instance identity;
  workers fetch the token and join. `secret_manager.provider = "none"` is
  DEV-ONLY (local root-only file) — do not use for production.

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

Notes: verify live pricing; prefer reserved/savings plans for steady workloads;
tag resources (`client`, `env`, `role`) for attribution; add billing budget alerts.

## Usage

### Prereqs
- Terraform >= 1.5
- Provider credentials via env/CLI (never committed). Examples:
  - Hetzner: `export TF_VAR_hcloud_token=...`
  - AWS: `AWS_PROFILE` / env creds (+ instance profile for secret access)
  - Azure: `az login` / service principal
  - DigitalOcean: `export DIGITALOCEAN_TOKEN=...` / `TF_VAR_digitalocean_token`
- SSH ed25519 keypair: `ssh-keygen -t ed25519 -f ~/.ssh/obs_deploy`

### Plan / apply (prod cloud)

```bash
cd infra/terraform
terraform init

# review (no changes applied)
terraform plan -var-file=environments/prod.tfvars

# apply (creates paid resources) — ONLY with explicit approval + confirmed target
terraform apply -var-file=environments/prod.tfvars
```

Before apply: confirm the target account/subscription/project/region, review the
plan (especially destroys/replaces), and ensure state backend is configured for
real environments.

### Dev (local libvirt/KVM)

```bash
terraform -chdir=infra/terraform init
terraform -chdir=infra/terraform apply -var-file=environments/dev.tfvars
```

Requires libvirt/qemu installed and the configured URI/pool/network available.

### Swarm auto-join

Set `manager_count=1` and `worker_count>=1`. Workers receive the manager private
IP and retry fetching the join token for ~10 minutes, then `docker swarm join`.
Verify:

```bash
ssh deploy@$(terraform -chdir=infra/terraform output -raw manager_public_ip) 'docker node ls'
```

### Destroy (consequential)

```bash
terraform -chdir=infra/terraform destroy -var-file=environments/prod.tfvars
```

Only with explicit approval; confirm target and data/backups first.

## Validation (no cloud creds, no paid resources)

```bash
terraform fmt -check -recursive infra/terraform

# provider modules (offline schema validation)
for p in aws azure digitalocean hetzner; do
  terraform -chdir=infra/terraform/providers/$p init -backend=false -input=false
  terraform -chdir=infra/terraform/providers/$p validate
done

# cloud-init structural checks (manual): confirm no secrets baked in, SSH hardened,
# UFW rules present, manager inits swarm + stores token, worker joins swarm.
```

Real cloud end-to-end provisioning requires provider credentials and creates paid
resources; run only with explicit approval and a confirmed target.
