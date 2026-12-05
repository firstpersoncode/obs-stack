# GitOps CI/CD Pipeline (obs-stack)

This document describes the GitOps pipeline that validates and deploys obs-stack
configuration changes.

## Source of truth

- **Git is the source of truth** for stack configuration (`compose.yaml`,
  `deploy/**`, `gitops/**`, `Makefile`, `.env.example`).
- **The target host owns runtime secrets** in a secure env file outside the repo
  (default path convention: `/secure/obs-stack.env`, mode `0600`). Secrets are
  never committed to Git and are not copied into CI.
- CI holds only the credentials needed to **reach the host and trigger deploy**.

## Workflows

### `.github/workflows/validate.yml` — Config validation (CI gate)

**Triggers**
- `pull_request` to `main` (path-filtered)
- `push` to `main` (path-filtered)
- manual `workflow_dispatch`

**Path filters** (runs only when config may be affected):
`compose.yaml`, `deploy/**`, `gitops/**`, `Makefile`, `.env.example`,
`.github/workflows/**`

**Jobs**
1. `validate-compose`
   - `docker compose ... config --quiet` for **dev** overlay
     (`compose.yaml + deploy/dev/compose.yaml`) using `.env.example`.
   - `docker compose ... config --quiet` for **prod** overlay
     (`compose.yaml + deploy/prod/compose.yaml`) using `.env.example` plus dummy
     required prod-only values (`TLS_CERT_PATH`, `TLS_KEY_PATH`,
     `BASIC_AUTH_HTPASSWD_PATH`, `OBS_STACK_PUBLIC_HOST`) so `${VAR:?}` guards
     are satisfied during parse-only validation. No real secrets are used.
   - YAML lint (yamllint).
2. `smoke-test` (runs after validation)
   - Boots the dev stack (`docker compose -f compose.yaml -f deploy/dev/compose.yaml up -d`).
   - Waits for services to become running.
   - Probes key endpoints (Redash, Grafana, Prometheus, Loki, nginx gateway).
   - Tears down with `down -v` (ephemeral CI runner only).

**Policy:** PRs must pass validation before merge to `main`. `main` is the
production config branch.

### `.github/workflows/deploy.yml` — Deploy (CD)

**Triggers**
- `push` to `main` when tracked config paths change (this is the auto-deploy on
  merge): `compose.yaml`, `deploy/**`, `gitops/**`, `Makefile`, `.env.example`.
- manual `workflow_dispatch` with inputs:
  - `ref` — git ref/SHA/tag to deploy (default `main`; set to a known-good SHA
    for rollback).
  - `env_profile` — `prod` (default) or `dev`.

**Concurrency:** one deploy per ref group (`cancel-in-progress: false`) so a
deploy is not aborted mid-apply.

**Environment:** `production` (use GitHub Environment protection rules/approvals
as needed).

**Deploy mechanism (single-machine, default)**
1. GitHub Actions connects to the target host over SSH (key from secret).
2. On the host (in the checked-out repo path): `git fetch --all --prune` then
   `git checkout --detach <ref>`.
3. Applies config idempotently: `make up ENV=<profile> ENV_FILE=<host-env-file>`.
   The Makefile selects the correct compose overlay (`deploy/dev` or
   `deploy/prod`) and the env file lives outside the repo.
4. Runs a health check (`curl -sfk https://<OBS_STACK_PUBLIC_HOST>/health` on
   the host).

**Why SSH + host-side apply:** app/runtime secrets stay on the host. CI never
receives DB passwords, Grafana/Redash secrets, TLS private keys, or backup
credentials. CI only holds deploy SSH credentials.

## Secrets management

Configure secrets in **GitHub → Settings → Environments → `production`**
(preferred, scoped to the production environment) or as repository secrets.

| Secret | Required | Purpose | Notes |
|---|---:|---|---|
| `DEPLOY_SSH_KEY` | yes | Private SSH key used by Actions to reach the target host | Use a dedicated deploy key (least privilege). Rotate on compromise. |
| `DEPLOY_HOST` | yes | Target host address (IP/hostname) | Host that runs obs-stack. |
| `DEPLOY_USER` | yes | SSH user on target host | User must have Docker access and read access to the deploy path + env file. |
| `DEPLOY_PATH` | yes | Absolute path to obs-stack repo checkout on host | e.g. `/opt/obs-stack`. |
| `DEPLOY_ENV_FILE` | yes | Absolute path to real env file on host | e.g. `/secure/obs-stack.env` (outside repo, `0600`). Contains real app secrets. |
| `OBS_STACK_PUBLIC_HOST` | yes (for health check) | Public hostname used for post-deploy health probe | Must match TLS cert / gateway host. |

**Not stored in CI (kept on host / secret manager):**
- `APP_DB_PASSWORD`, `GRAFANA_DB_PASSWORD`, `REDASH_DB_PASSWORD`
- `REDASH_SECRET_KEY`, `REDASH_COOKIE_SECRET`, Grafana admin credentials
- TLS private key/cert paths and htpasswd file (host paths referenced by env)
- WAL-G / S3/R2 backup credentials (host env / secret manager; never in repo)
- Any client app credentials

**Swarm / multi-machine (future, t_34f72dcc):** when Swarm mode is enabled,
add Swarm manager SSH/`DOCKER_HOST` access or a Swarm deploy token as
environment secrets, and switch the deploy step to `docker stack deploy` using
`gitops/stack.yml`. Keep the same principle: CI holds deploy credentials only;
app secrets remain managed outside Git (Docker secrets / host secret manager).

## Setup checklist (one-time)

1. **Target host**
   - Clone repo to `DEPLOY_PATH` (e.g. `/opt/obs-stack`).
   - Create real env file outside repo: copy `.env.example` to `/secure/obs-stack.env`,
     fill real secrets, `chmod 600`.
   - Ensure Docker + Compose plugin installed; deploy user can run `docker`.
   - Ensure the host can pull the repo ref (deploy key / read access).
2. **GitHub**
   - Create `production` environment.
   - Add the secrets in the table above.
   - (Recommended) require PR review + passing `Validate` checks before merge to `main`.
   - (Recommended) restrict `production` environment to `main`.
3. **Verify**
   - Open a PR touching `compose.yaml` or `deploy/**` and confirm `Validate` runs.
   - Merge to `main` and confirm `Deploy` runs and host converges.
   - Run `Deploy` manually with a known-good `ref` to confirm rollback path.

## Testing the pipeline

### Config validation (local / CI-parity)
```bash
# dev overlay parse
docker compose --env-file .env.example -f compose.yaml -f deploy/dev/compose.yaml config --quiet

# prod overlay parse (supply required prod-only guards)
cp .env.example /tmp/obs-stack-ci.env
cat >> /tmp/obs-stack-ci.env <<'EOF'
TLS_CERT_PATH=/tmp/tls/fullchain.pem
TLS_KEY_PATH=/tmp/tls/privkey.pem
BASIC_AUTH_HTPASSWD_PATH=/tmp/nginx.htpasswd
OBS_STACK_PUBLIC_HOST=obs.example.com
EOF
docker compose --env-file /tmp/obs-stack-ci.env -f compose.yaml -f deploy/prod/compose.yaml config --quiet
```

### Merge-to-main triggers deploy (acceptance)
- A PR that changes a tracked config path and merges to `main` triggers
  `Deploy` (`push` to `main` with path filter). Confirm in GitHub Actions:
  `Deploy` workflow run appears for the merge commit/SHA and executes the SSH
  deploy + health check.
- Manual verification: Actions → Deploy → confirm run on merge commit.

### Rollback (acceptance)
- **Preferred:** `git revert <bad-sha>` → push/merge to `main` → Deploy redeploys
  reverted config.
- **Manual:** Actions → Deploy → Run workflow with `ref=<known-good-sha>`.
- **Emergency (host):** see `docs/rollback.md`.

Rollback test procedure (safe drill):
1. Pick current known-good SHA on main.
2. Run Deploy workflow manually with `ref=<known-good-sha>` and `env_profile=prod`.
3. Confirm health check passes and `make ps` on host shows services running.
4. Confirm no volumes were removed (`docker volume ls`).

## Notes / invariants

- `validate.yml` and `deploy.yml` are the GitOps workflows; the legacy `ci.yml`
  was superseded to avoid duplicate/conflicting pipelines.
- Deploy is **idempotent** (`make up` / `docker compose up -d` converges).
- Rollback is a config redeploy, not a data rollback. Do not run `down -v`.
- Stateful data safety and DB restore: see `docs/backup-monitoring.md`.
