# Hermes Data & Observability (Local Dev / Production-Capable)

Data and observability stack giving Hermes agents shared access to application databases (DBHub), business analytics (Redash), and infrastructure observability (Grafana/Prometheus/Loki/Alloy). Runs via Docker Compose on loopback by default. Production deployment is an approved direction; it requires completing the production hardening checklist in AGENTS.md section 8 before any service is exposed beyond loopback.

## Quick start

```bash
cp .env.example .env   # edit secrets
docker compose up -d
```

## Application gateway (nginx)

Nginx runs as the app gateway on loopback port 80. It routes traffic to backend services and serves the static Service Portal.

| Path | Backend / behavior |
| --- | --- |
| `/` | Service Portal v1 (static `apps/portal/index.html`) |
| `/services.json` | Static portal manifest (`apps/portal/services.json`) |
| `/health` | Gateway health check (JSON 200) |
| `/grafana/` | Grafana (port 3000) |
| `/redash/` | Redash (port 5000) |
| `/prometheus/` | Prometheus (port 9090) |
| `/cloudbeaver/` | CloudBeaver (port 8978, no direct host port) |

Unknown paths return a JSON 404 (no SPA fallback). Config: `apps/nginx/nginx.conf`. Add new upstreams and location blocks for application backends as they are deployed.

## Service Portal (v1)

The portal is a static, read-only page served by Nginx at `http://127.0.0.1/`. It provides local project context, getting-started checks, and links to gateway-routed services. No portal authentication is added; access follows the existing loopback gateway boundary.

### Portal service list

The portal lists exactly these gateway-routed services:

| Service | Gateway path | Purpose | Status shown in portal |
| --- | --- | --- | --- |
| Grafana | `/grafana/` | Dashboards, metrics visualization, and log exploration | Gateway reachability only |
| Redash | `/redash/` | Business analytics and SQL querying | Gateway reachability only |
| Prometheus | `/prometheus/` | Metrics collection, storage, and PromQL interface | Gateway reachability only |
| CloudBeaver | `/cloudbeaver/` | Browser-based database administration UI | Gateway reachability only |

### Reachability semantics

Portal status is **gateway reachability only**. A client-side browser probe (`fetch`, `mode: "no-cors"`, `credentials: "omit"`, 3s `AbortController` timeout) checks whether the gateway route responds. It refreshes on page load, manual refresh, and when the tab regains focus/visibility.

- **Reachable** means the gateway route responded to the probe.
- **Unreachable** means the probe failed/timed out.
- **Unknown** is the initial/checking state.

Reachability is **not** service health, authentication state, data readiness, or query correctness. Use service-native health endpoints/UIs for those checks.

### Static manifest

The portal reads static metadata from `/services.json`, served from `apps/portal/services.json` (mounted read-only into the Nginx container). The manifest is static metadata only; it does not contain live status.

Current format:

```json
{
  "schema_version": 1,
  "generated_at": "2026-12-03T00:00:00Z",
  "status_semantics": "gateway-reachability-only",
  "services": [
    {
      "id": "grafana",
      "name": "Grafana",
      "purpose": "...",
      "path": "/grafana/"
    }
  ]
}
```

When adding/removing a portal-listed gateway service, update both `apps/portal/services.json` and the service card data in `apps/portal/index.html`, then verify gateway routing/CSP behavior.

### Access / disable notes

- The portal is exposed only through the loopback Nginx gateway (`127.0.0.1:80`); there is no separate portal container or port.
- Portal files are mounted read-only into Nginx (`./apps/portal:/usr/share/nginx/html/portal:ro` in `compose.yaml`).
- To disable the portal, remove/comment the portal `/` and `/services.json` location blocks in `apps/nginx/nginx.conf` and the portal volume mount in `compose.yaml`, then recreate Nginx. Keep `/health` behavior intact unless intentionally changing gateway health semantics.
- Alloy UI is intentionally excluded from the v1 portal. Alloy remains direct loopback only at `127.0.0.1:12345` and is not gateway-routed.

## Single application database

There is ONE application database config: `~/.hermes/mcp/dbhub/dbhub.toml`. By default it points to `appdb` on the shared Postgres. To switch to a managed cloud database, edit that file (or replace it) with your cloud connection string. If the config is missing or empty, DBHub will not start — there is no fallback.

Switch to cloud:
```bash
# Edit ~/.hermes/mcp/dbhub/dbhub.toml — replace the source block with your cloud DSN
```
Switch back to local: restore the original toml (or re-run from repo's example).

## Redis

Single Redis instance for caching and queues. Port 6380 (loopback). Config: `database/redis/redis.conf`. Used by Redash and available for application caching/queues.

## Services

| Service | Port | Purpose |
|---|---|---|
| Nginx gateway + Service Portal | 127.0.0.1:80 | App gateway, portal at `/`, static manifest at `/services.json`, health at `/health` |
| Redash | 127.0.0.1:5000 | Business analytics (also via gateway `/redash/`) |
| Grafana | 127.0.0.1:3000 | Observability UI (also via gateway `/grafana/`) |
| Postgres (app+metadata) | 127.0.0.1:5433 | Application + Redash metadata DB |
| Redis | 127.0.0.1:6380 | Caching & queues |
| Prometheus | 127.0.0.1:9090 | Metrics (also via gateway `/prometheus/`) |
| Loki | 127.0.0.1:3100 | Logs |
| Alloy | 127.0.0.1:12345 | Telemetry collector (direct loopback UI; not gateway-routed / excluded from v1 portal) |

## CloudBeaver (database UI)

Self-hosted database UI, accessible via Nginx at `http://127.0.0.1/cloudbeaver/` (gateway-routed). No direct host port is exposed. Config/data: `apps/cloud-beaver/`. First-run requires the admin setup wizard. Portal status for CloudBeaver reflects gateway reachability only, not login/readiness state.

## MCP integrations

Registered in `~/.hermes/config.yaml`: `database` (DBHub), `redash` (redash-mcp), `grafana` (mcp-grafana). Shared skill: `data-observability`.

## Operational notes

- **Prometheus healthcheck (portal v1):** Prometheus is configured with `--web.route-prefix=/prometheus`, so the container healthcheck uses `http://localhost:9090/prometheus/-/healthy` (updated in `compose.yaml`). If Prometheus reports unhealthy after config changes, confirm the route prefix and healthcheck path match.

## Provisioning a Redash datasource

```bash
REDASH_URL=... REDASH_API_KEY=<admin key> \
  REDASH_DATASOURCE_NAME=appdb REDASH_DATASOURCE_TYPE=pg \
  REDASH_DS_HOST=redash-postgres REDASH_DS_PORT=5432 REDASH_DS_DB=appdb \
  REDASH_DS_USER=app_ro REDASH_DS_PASSWORD=change_me \
  bash apps/redash/provision-redash-datasource.sh
```