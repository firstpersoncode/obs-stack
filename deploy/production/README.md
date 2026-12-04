# Phase A Hardening — Production Profile (obs-stack)

This directory contains the **production configuration profile** for obs-stack Phase A hardening. It is a profile, not a blanket “production-ready” claim: a deployment is only Phase-A-complete when the per-instance checklist in [`PHASE_A_CHECKLIST.md`](./PHASE_A_CHECKLIST.md) is fully verified and recorded.

## Scope (Phase A)

- **Network exposure review:** loopback-only bindings by default; no accidental `0.0.0.0` publishes; public access only via TLS gateway.
- **Authentication on all services:** Grafana/Redash/CloudBeaver native auth enabled and hardened; Nginx basic auth as defense-in-depth; admin/service tokens least-privilege.
- **Secret rotation:** no placeholders in committed files; secrets generated, stored in an approved secret manager, rotated on schedule/incident; procedure documented.
- **Endpoint protection:** Prometheus/Loki/Alloy **not publicly exposed**. Prometheus UI/API only via private admin path if explicitly approved.

## Files

| File | Purpose |
|---|---|
| `.env.prod.example` | Production env template. **Placeholders only** — safe to commit. Copy/inject as real runtime env outside Git. |
| `nginx/nginx.prod.conf` | Public TLS gateway profile: HTTPS required, UI routes auth-protected, Prometheus/Loki/Alloy blocked (404). |
| `nginx/nginx.internal-admin.conf` | Optional private-admin listener for Prometheus (TLS + basic auth + IP allowlist). **Never public.** |
| `compose.production.yaml` | Compose override profile for hardened production posture (removes direct host ports, adds TLS gateway mounts). |
| `SECRET_ROTATION.md` | Secret rotation procedure (initial bootstrap, routine rotation, incident rotation, verification). |
| `PHASE_A_CHECKLIST.md` | Per-client-instance Phase A checklist with evidence fields and completion tracking. |

## Production deployment model (Phase A)

1. **Do not expose service ports directly.** The base `compose.yaml` publishes loopback ports for local dev convenience. The production override removes those host port publishes and exposes only the Nginx gateway.
2. **Terminate TLS at Nginx** (or an approved upstream LB that forwards TLS to Nginx). Mount real certs at runtime; never commit keys.
3. **Keep services private on the Docker network.** Grafana/Redash/CloudBeaver/Prometheus/Loki/Alloy/Redis/Postgres must not be reachable from untrusted networks.
4. **Enable and harden native auth** for Grafana, Redash, and CloudBeaver before first real use. Basic auth at Nginx is defense-in-depth, not a substitute.
5. **Provision secrets from a secret manager** into runtime environment / mounted files. `.env.prod.example` is a template only.

## How to use

```bash
# 1) Prepare secrets OUTSIDE Git (secret manager or protected runtime env file)
cp deploy/production/.env.prod.example /secure/path/.env.prod
# fill values, then restrict permissions
chmod 600 /secure/path/.env.prod

# 2) Create htpasswd (bcrypt) OUTSIDE Git
htpasswd -c -B /secure/path/nginx.htpasswd <admin-user>
chmod 600 /secure/path/nginx.htpasswd

# 3) Place TLS certs OUTSIDE Git (fullchain + privkey)
#    /secure/path/tls/fullchain.pem
#    /secure/path/tls/privkey.pem

# 4) Validate merged compose config
docker compose --env-file /secure/path/.env.prod \
  -f compose.yaml -f deploy/production/compose.production.yaml config

# 5) Start with production override
docker compose --env-file /secure/path/.env.prod \
  -f compose.yaml -f deploy/production/compose.production.yaml up -d

# 6) Verify
docker compose --env-file /secure/path/.env.prod \
  -f compose.yaml -f deploy/production/compose.production.yaml ps
curl -sk https://__OBS_STACK_HOST__/health
```

> Replace `__OBS_STACK_HOST__` and `/secure/path/...` for the target instance. Do not use placeholder values in real deployments.

## Endpoint exposure policy (Phase A)

| Endpoint / Service | Public internet | Private admin network (optional) | Notes |
|---|---:|---:|---|
| `/` portal, `/grafana/`, `/redash/`, `/cloudbeaver/` | HTTPS + native auth + basic auth | same | Only via gateway |
| `/health` | allowed (minimal JSON) | allowed | No internals leaked |
| Prometheus (`9090`, `/prometheus/`) | **NO** | only via `nginx.internal-admin.conf` + TLS + auth + IP allowlist | Prefer Grafana for dashboards |
| Loki (`3100`) | **NO** | **NO** by default | Query via Grafana datasource on private network |
| Alloy (`12345`) | **NO** | **NO** by default | Local debug only; never public |
| Postgres (`5433`) | **NO** | only via approved private admin path | No direct public DB exposure |
| Redis (`6380`) | **NO** | **NO** | Internal only |

## Important limitations / follow-ups

- The base repo's Postgres init script (`database/postgres/init-appdb.sh`) contains a dev fallback for `APP_DB_PASSWORD` to preserve local-dev ergonomics. **Production deployments must set `APP_DB_PASSWORD` explicitly** and should use a secret manager/injected env; do not rely on fallbacks. Consider a follow-up hardening change to fail-fast when the password is missing/placeholder in production.
- Redash/CloudBeaver first-run admin setup is interactive; complete it over a private/TLS-protected channel and store resulting API keys/tokens in the secret manager.
- This profile covers Phase A. It does not by itself satisfy the full production hardening checklist in `AGENTS.md` section 8 (backups/restore testing, alerting, upgrade/rollback, resource limits/load review, etc. remain tracked separately).
- No real secrets, tokens, certs, or `.htpasswd` files are committed by this profile.
