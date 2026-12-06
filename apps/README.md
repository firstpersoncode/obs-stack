# Service Configuration Files

This directory contains all service configuration files, organized by **application bundle** and **role**. Manager-runtime apps live under `apps/manager/`; worker-only apps live under `apps/worker/`. An app bundle is a single deployable unit under `apps/{manager,worker}/<app>/` that can contain several Docker Swarm services. This keeps related services (and their shared config, volumes, and lifecycle) together under one app folder.

## App bundles

| Role | App bundle | Services | Notes |
| --- | --- | --- | --- |
| Manager | `database` | `postgres`, `wal-g-init-perms`, `wal-g-backup`, `cloudbeaver` | Postgres + WAL-G backups + CloudBeaver DB UI |
| Manager | `grafana` | `grafana`, `alloy`, `loki`, `prometheus`, `node-exporter` | Grafana, log/metric pipeline, Prometheus, node exporter |
| Worker | `redash` | `redash-init`, `redash-server`, `redash-worker`, `redash-scheduler` | Redash API/server/worker/scheduler |
| Manager | `redis` | `redis`, `redisinsight` | Redis cache/queue + RedisInsight UI |
| Manager | `nginx` | `nginx` | Single-service gateway |
| Manager | `portal` | — | Static portal assets mounted into nginx (no service of its own) |

`infra/stack.dev.yml` / `infra/stack.prod.yml` define the shared Swarm base (currently the `obs` overlay network). Per-app stacks live in `apps/manager/<app>/{dev,prod}/stack.yml` for manager-runtime apps or `apps/worker/<app>/{dev,prod}/stack.yml` for worker-only apps, with optional `config.yml` overrides. `make` discovers every stack and config under both role roots automatically.

## Structure

```
apps/
├── manager/
│   ├── database/          # postgres, wal-g, cloudbeaver
│   │   ├── dev/{stack.yml,config.yml,nginx.conf}
│   │   ├── prod/{stack.yml,config.yml,nginx.conf}
│   │   ├── init-appdb.sh
│   │   ├── backup-loop.sh
│   │   ├── walg_backup_metrics.py
│   │   ├── cloudbeaver.conf
│   │   └── initial-data-sources.conf
│   ├── grafana/           # grafana, alloy, loki, prometheus, node-exporter
│   │   ├── dev/{stack.yml,config.yml,nginx.conf}
│   │   ├── prod/{stack.yml,config.yml,nginx.conf}
│   │   ├── config.alloy
│   │   ├── loki-config.yaml
│   │   ├── prometheus.yml          # non-Swarm variant (no route prefix)
│   │   ├── prometheus.swarm.yml    # Swarm variant (--web.route-prefix=/prometheus)
│   │   ├── rules/
│   │   └── provisioning/
│   ├── nginx/             # gateway stack + main nginx.conf
│   │   ├── dev/{stack.yml,config.yml,nginx.conf}
│   │   └── prod/{stack.yml,config.yml,nginx.conf,nginx.internal-admin.conf}
│   ├── portal/            # static portal assets (no service)
│   └── redis/             # redis + redisinsight
│       ├── dev/{stack.yml,config.yml,nginx.conf}
│       ├── prod/{stack.yml,config.yml,nginx.conf}
│       └── redis.conf
└── worker/
    └── redash/            # redash server/worker/scheduler/init
        ├── dev/{stack.yml,config.yml,nginx.conf}
        └── prod/{stack.yml,config.yml,nginx.conf}
```

## Usage

Deploy with the normal entrypoint:

```bash
make up ENV=dev
make up ENV=prod ENV_FILE=/secure/path/obs-stack.env
```

`make` builds the Swarm config from `infra/stack.<env>.yml` plus every stack and config under `apps/manager/` and `apps/worker/` for the selected environment. The stack merge combines the files in that order, so `config.yml` is the place for non-secret environment/service overrides while `stack.yml` owns the service definition.

## Conventions

- An app bundle owns all of its services; do not create a per-service `apps/{manager,worker}/<service>/` folder for a service that belongs to a bundle.
- `stack.yml` defines the service; `config.yml` holds non-secret overrides (environment variables, optional service additions). Avoid duplicating a whole service in `config.yml`.
- Config files are mounted into containers at their expected paths.
- No secrets in config files — use environment variables or the host env file.
- All configs are tracked in Git and deployed via `docker stack deploy` through `make`.