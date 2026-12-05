# Service Configuration Files

This directory contains all service configuration files, organized by service.

## Structure

```
apps/
├── postgres/          # PostgreSQL init scripts
├── redis/             # Redis configuration
├── cloud-beaver/      # CloudBeaver server and datasource config
├── redash/            # Redash provisioning scripts
├── walg/              # WAL-G backup scripts
├── observer/          # Observability stack configs
│   ├── alloy/         # Alloy (log/metric forwarding)
│   ├── grafana/       # Grafana provisioning (datasources, dashboards)
│   ├── loki/          # Loki storage and retention
│   ├── prometheus/    # Prometheus scrape config and alert rules
│   └── walg-exporter/ # WAL-G backup metrics exporter
├── portal/            # Static portal (index.html, services.json)
└── nginx/             # Nginx gateway configs
```

## Usage

Base stack files (`infra/stack.dev.yml`, `infra/stack.prod.yml`) define shared networks/volumes/configs. Per-app stack files live in `apps/<service>/{dev,prod}/stack.yml`.

## Conventions

- Each service gets its own subdirectory under `apps/`.
- Config files are mounted into containers at their expected paths.
- No secrets in config files — use environment variables.
- All configs are tracked in Git and deployed via `docker stack deploy`.
```