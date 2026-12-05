# Service Configuration Files

This directory contains all service configuration files, organized by service.

## Structure

```
config/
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

Stack files (deploy/dev/stack.yml, deploy/prod/stack.yml) reference these files via `${STACK_ROOT:-.}/config/...` volume mounts. All configs are mounted read-only (`:ro`).

## Conventions

- Each service gets its own subdirectory under `config/`.
- Config files are mounted into containers at their expected paths.
- No secrets in config files — use environment variables.
- All configs are tracked in Git and deployed via `docker stack deploy`.
```