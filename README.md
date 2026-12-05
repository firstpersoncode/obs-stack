# obs-stack

Local data/observability stack (Docker Compose): Grafana, Prometheus, Loki, Alloy, Redash, Postgres, Redis, CloudBeaver, Nginx gateway + static portal.

## Dev

```bash
cp .env.example .env
make up
```

Useful:

```bash
make ps
make logs
make down
# make down ARGS="-v"   # destructive reset
```

Endpoints (dev): `http://127.0.0.1/` (portal), `/grafana/`, `/redash/`, `/prometheus/`, `/cloudbeaver/`, `/health`.

Notes:
- Use `make up` (or `compose.yaml + deploy/dev/compose.yaml`). Root `compose.yaml` is the shared base only.
- `.env.example` is the only committed env template. `.env` is local (gitignored). Never commit secrets.

## Prod (Phase A profile)

Hardening profile, not production-ready by default. Complete `AGENTS.md` section 8 before any real public exposure.

```bash
# env file must be OUTSIDE the repo
make config ENV=prod ENV_FILE=/secure/path/obs-stack.env
make up     ENV=prod ENV_FILE=/secure/path/obs-stack.env
make ps     ENV=prod ENV_FILE=/secure/path/obs-stack.env
make down   ENV=prod ENV_FILE=/secure/path/obs-stack.env
```

Prod profile: TLS gateway 80/443 only, basic auth (defense-in-depth), internal services not published, Prometheus/Loki/Alloy blocked on public gateway. Config: `deploy/prod/`.

## Layout

- `compose.yaml` — shared base (no host ports, no env fallbacks)
- `deploy/dev/` — dev overlay + nginx config
- `deploy/prod/` — prod overlay + nginx config
- `apps/portal/` — static portal (`index.html`, `services.json`)
- `Makefile` — `ENV=dev|prod` entrypoint

## Ops notes

- CloudBeaver: `http://127.0.0.1/cloudbeaver/` (first-run admin setup). Config in `apps/cloud-beaver/`.
- Redash datasource provisioning: `apps/redash/provision-redash-datasource.sh` (see script/env vars).
- DBHub/Redash/Grafana MCP are local Hermes integrations (`~/.hermes/config.yaml`); do not put secrets in git.
