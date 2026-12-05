# Service Configuration Files

This directory contains all service configuration files, organized by service.

## Structure

```
apps/
├── alloy/              # Alloy (log/metric forwarding)
├── cloud-beaver/       # CloudBeaver server and datasource config
├── grafana/            # Grafana provisioning
├── loki/               # Loki storage and retention
├── nginx/              # Nginx gateway (dev/prod stack + nginx.conf)
├── portal/             # Static portal (index.html, services.json)
├── postgres/           # PostgreSQL init scripts
├── prometheus/         # Prometheus scrape config and alert rules
├── redash/             # Redash provisioning/scripts
├── redis/              # Redis configuration
├── redisinsight/       # RedisInsight config
├── walg/               # WAL-G backup scripts
└── walg-exporter/      # WAL-G backup metrics exporter
```

## Usage

Base stack files (`infra/stack.dev.yml`, `infra/stack.prod.yml`) define shared networks/volumes/configs. Per-app stack files live in `apps/<service>/{dev,prod}/stack.yml` with optional `config.yml` overrides. Environment-specific assets (e.g. `nginx.conf`) stay in `dev/` and `prod/`.

## Conventions

- Each service gets its own subdirectory under `apps/`.
- Config files are mounted into containers at their expected paths.
- No secrets in config files — use environment variables.
- All configs are tracked in Git and deployed via `docker stack deploy`.
