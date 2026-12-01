# Hermes Data & Observability (Local Dev)

Local development stack giving Hermes agents shared access to application databases (DBHub), business analytics (Redash), and infrastructure observability (Grafana/Prometheus/Loki/Alloy). All services run via Docker Compose on loopback.

## Quick start

```bash
cp .env.example .env   # edit secrets
docker compose up -d
```

See the Notion guide for full architecture and runbook.

## Services

| Service | Port | Purpose |
|---|---|---|
| Redash | 127.0.0.1:5000 | Business analytics |
| Grafana | 127.0.0.1:3000 | Observability UI |
| Prometheus | 127.0.0.1:9090 | Metrics |
| Loki | 127.0.0.1:3100 | Logs |
| Alloy | 127.0.0.1:12345 | Telemetry collector |

## MCP integrations

Registered in `~/.hermes/config.yaml`: `database` (DBHub), `redash` (redash-mcp), `grafana` (mcp-grafana). Shared skill: `data-observability`.
