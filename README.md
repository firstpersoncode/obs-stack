# Hermes Data & Observability (Local Dev)

Local development stack giving Hermes agents shared access to application databases (DBHub), business analytics (Redash), and infrastructure observability (Grafana/Prometheus/Loki/Alloy). All services run via Docker Compose on loopback.

## Quick start

```bash
cp .env.example .env   # edit secrets
docker compose up -d
```

## Single application database

There is ONE application database. By default it is a logical database (`appdb`) on the shared Postgres container. To switch to a managed cloud database, set `DBHUB_DSN` (and the Redash datasource) to your cloud connection string — no compose changes needed.

Switch to cloud:
```bash
echo "postgres://user:pass@host:5432/dbname?sslmode=require" > ~/.hermes/mcp/dbhub/dsn
# update Redash datasource via provision script (admin key required)
```
Switch back to local: delete the dsn file (or empty it).

## Services

| Service | Port | Purpose |
|---|---|---|
| Redash | 127.0.0.1:5000 | Business analytics |
| Grafana | 127.0.0.1:3000 | Observability UI |
| Postgres (app+metadata) | 127.0.0.1:5433 | Application + Redash metadata DB |
| Prometheus | 127.0.0.1:9090 | Metrics |
| Loki | 127.0.0.1:3100 | Logs |
| Alloy | 127.0.0.1:12345 | Telemetry collector |

## MCP integrations

Registered in `~/.hermes/config.yaml`: `database` (DBHub), `redash` (redash-mcp), `grafana` (mcp-grafana). Shared skill: `data-observability`.

## Provisioning a Redash datasource

```bash
REDASH_URL=... REDASH_API_KEY=<admin key> \
  REDASH_DATASOURCE_NAME=appdb REDASH_DATASOURCE_TYPE=pg \
  REDASH_DS_HOST=redash-postgres REDASH_DS_PORT=5432 REDASH_DS_DB=appdb \
  REDASH_DS_USER=app_ro REDASH_DS_PASSWORD=change_me \
  bash scripts/provision-redash-datasource.sh
```
