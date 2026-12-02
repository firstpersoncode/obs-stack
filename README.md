# Hermes Data & Observability (Local Dev)

Local development stack giving Hermes agents shared access to application databases (DBHub), business analytics (Redash), and infrastructure observability (Grafana/Prometheus/Loki/Alloy). All services run via Docker Compose on loopback.

## Quick start

```bash
cp .env.example .env   # edit secrets
docker compose up -d
```

## Application gateway (nginx)

Nginx runs as the app gateway on port 8080 (loopback). It routes traffic to backend services:

| Path | Backend |
| --- | --- |
| `/health` | Gateway health check |
| `/grafana/` | Grafana (port 3000) |
| `/redash/` | Redash (port 5000) |
| `/prometheus/` | Prometheus (port 9090) |

Config: `apps/nginx/nginx.conf`. Add new upstreams and location blocks for application backends as they are deployed.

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
| Redash | 127.0.0.1:5000 | Business analytics |
| Grafana | 127.0.0.1:3000 | Observability UI |
| Postgres (app+metadata) | 127.0.0.1:5433 | Application + Redash metadata DB |
| Redis | 127.0.0.1:6380 | Caching & queues |
| Prometheus | 127.0.0.1:9090 | Metrics |
| Loki | 127.0.0.1:3100 | Logs |
| Alloy | 127.0.0.1:12345 | Telemetry collector |
| Nginx | 127.0.0.1:8080 | App gateway |

## CloudBeaver (database UI)

Self-hosted database UI, accessible only via Nginx at `/cloudbeaver/`. No direct host port. Config/data: `database/cloud-beaver/`. First-run requires admin setup wizard.

## MCP integrations

Registered in `~/.hermes/config.yaml`: `database` (DBHub), `redash` (redash-mcp), `grafana` (mcp-grafana). Shared skill: `data-observability`.

## Provisioning a Redash datasource

```bash
REDASH_URL=... REDASH_API_KEY=<admin key> \
  REDASH_DATASOURCE_NAME=appdb REDASH_DATASOURCE_TYPE=pg \
  REDASH_DS_HOST=redash-postgres REDASH_DS_PORT=5432 REDASH_DS_DB=appdb \
  REDASH_DS_USER=app_ro REDASH_DS_PASSWORD=change_me \
  bash database/redash/provision-redash-datasource.sh
```