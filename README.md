# obs-stack

obs-stack is a Docker Swarm based Platform-as-a-Service (PaaS): a multi-machine-first platform that hosts client applications, cache, queues/Kafka, and the observability stack, with obs-stack as the single entry point (Nginx + TLS + load balancing) for all client traffic. Client production databases and file/object storage remain external by default (managed cloud providers); obs-stack hosts them only for small/MVP clients with best-effort durability.

Services run across Swarm nodes via placement constraints. Grafana, Nginx, Prometheus, and Loki stay on the manager (obs-stack node). All other services — Redash, Postgres, Redis, CloudBeaver, RedisInsight, and client apps — are stateless or volume-pinned and can run on any node.

## Platform boundary

Hosted by obs-stack:
- Client applications (containers)
- Cache (Redis) and queues (Kafka for small/MVP clients)
- obs-stack metadata (Redash, Grafana, Prometheus, Loki, Alloy)
- Local application database for dev/testing (`appdb`)

External by default (client-managed):
- Client production databases (Neon, Supabase, etc.)
- File/object storage (S3, R2, etc.)
- Enterprise Kafka and any HA/replicated/compliance-bound data

Machine model: single machine first; multi-machine via Docker Swarm when needed. Autoscaling is not provided on a single machine. Provisioning is zero-touch via Terraform + cloud-init (future phase).

See the ADR in Notion: "ADR: obs-stack as PaaS — Product Direction and Architecture Boundary".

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

Endpoints (dev): `http://127.0.0.1/` (portal), `/grafana/`, `/redash/`, `/prometheus/`, `/cloudbeaver/`, `/redisinsight/`, `/health`.

Notes:
- Use `make up` (deploys via Docker Swarm). No compose mode — Swarm is the only deployment method.
- `.env.example` is the committed dev env template; `.env` is local (gitignored). Never commit secrets.
- Grafana metadata is stored in Postgres (`grafana` DB on `postgres`), not SQLite. `grafana_data` volume remains for plugins/cache only.
- Every service has `deploy.resources.limits` (CPU + memory) to prevent a single container from starving the stack. Defaults are sized by role (infra higher, observability medium, gateway low); app/client services (Redash, CloudBeaver, RedisInsight) are configurable via env vars (`APP_CPU_LIMIT`/`APP_MEM_LIMIT` as fallback, or per-service `REDASH_*`/`CLOUDBEAVER_*`/`REDISINSIGHT_*` overrides). See `.env.example`. Verify with `docker stats`.

## Grafana Postgres backend

- Grafana uses `GF_DATABASE_TYPE=postgres` (configured in `deploy/dev/stack.yml` and `deploy/prod/stack.yml`) with DB `grafana` and role `grafana`.
- On a fresh Postgres volume, `apps/postgres/init-appdb.sh` creates the `grafana` DB/role idempotently (password from `GRAFANA_DB_PASSWORD`).
- Grafana metadata lives in the same Postgres instance as Redash metadata (`postgres`), so Postgres backups (WAL-G) cover both automatically.

```bash
docker exec $(docker ps -q -f name=obs-stack_postgres) pg_dump -U redash -d grafana > grafana-metadata.sql
```

### Migration for existing initialized Postgres volumes

Postgres init scripts only run on an empty data dir. For an existing volume, create the DB/role manually before switching Grafana to Postgres:

```bash
# set a real password (match GRAFANA_DB_PASSWORD in your env file)
docker exec $(docker ps -q -f name=obs-stack_postgres) psql -U redash -d redash -c "CREATE ROLE grafana LOGIN PASSWORD 'REPLACE_ME';"
docker exec $(docker ps -q -f name=obs-stack_postgres) psql -U redash -d redash -c "CREATE DATABASE grafana OWNER grafana;"
docker exec $(docker ps -q -f name=obs-stack_postgres) psql -U redash -d grafana -c "GRANT ALL ON SCHEMA public TO grafana;"
```

Then add `GRAFANA_DB_PASSWORD` to your env file, apply the updated stack config, and restart Grafana. If you need to preserve existing SQLite-based Grafana state, export/import dashboards/datasources (or use a Grafana DB migration tool) before cutover; a fresh stack starts clean on Postgres.

## WAL-G backups (obs-stack Postgres)

WAL-G backs up the local `postgres` instance (Redash metadata DB + Grafana metadata DB + local `appdb`). It is the backup tool for obs-stack's own databases; **external/managed databases are the provider's responsibility**.

**How it works**
- `postgres` runs with WAL archiving enabled (`archive_mode=on`, `archive_command='wal-g wal-push %p'`). Every completed WAL segment is pushed to the configured WAL-G target.
- `wal-g-backup` sidecar runs scheduled base backups (`wal-g backup-push`) and retention pruning (`wal-g delete retain FULL N --confirm`). Default: daily base backup, keep last 7.
- Both services use the same WAL-G target configuration. Default is local; opt-in is a config change only (no code change).

**Default (local target)**
- `WALG_FILE_PREFIX=/var/lib/postgresql/backups` (named volume `walg_backups`, shared between Postgres and the sidecar).
- No external credentials required. Works for dev and small MVPs.

**Optional opt-in (software-house-controlled S3/R2)**
- Set `WALG_S3_PREFIX` to the software-house backup bucket/prefix (e.g. `s3://<software-house-backup-bucket>/obs-stack/<client-instance>/`).
- Provide credentials via env/secret manager: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and endpoint/region vars as needed (`AWS_ENDPOINT`, `AWS_REGION`, `AWS_S3_FORCE_PATH_STYLE` for R2/MinIO-compatible endpoints).
- Do **not** point this at client app storage buckets. The opt-in is env-only; same WAL-G commands.

**Key env vars (`.env.example`)**
- `WALG_FILE_PREFIX` (default local path)
- `WALG_COMPRESSION_METHOD` (`lz4` default)
- `WALG_RETAIN_BACKUPS` (default `7`)
- `WALG_BASEBACKUP_INTERVAL_SECONDS` (default `86400`)
- `WALG_S3_PREFIX` / `AWS_*` (optional, commented out in `.env.example`)

**Verify backup (dev/local)**

```bash
# confirm sidecar is running and has produced a backup
docker service logs --tail=100 obs-stack_wal-g-backup

# list base backups
docker exec $(docker ps -q -f name=obs-stack_wal-g-backup) wal-g backup-list

# confirm WAL segments are archived (local target)
docker exec $(docker ps -q -f name=obs-stack_postgres) ls /var/lib/postgresql/backups/wal_005 | head
```

**Restore test (throwaway instance / PITR)**

Use a throwaway Postgres container + a copy/volume of the backup target; do not overwrite a live data volume.

```bash
# 1) stop writes to source (or use a fresh throwaway volume)
docker volume create obs_restore_pgdata

# 2) fetch latest base backup into empty PGDATA
docker run --rm --user postgres   -e WALG_FILE_PREFIX=/backups -e PGDATA=/var/lib/postgresql/data   -v walg_backups:/backups:ro -v obs_restore_pgdata:/var/lib/postgresql/data   ghcr.io/0xfl4g/postgres-wal-g:16-v3.0.9   wal-g backup-fetch /var/lib/postgresql/data LATEST

# 3) configure recovery and start throwaway Postgres
docker run --rm --name obs-restore-test --user postgres   -e WALG_FILE_PREFIX=/backups -e PGDATA=/var/lib/postgresql/data   -v walg_backups:/backups:ro -v obs_restore_pgdata:/var/lib/postgresql/data   ghcr.io/0xfl4g/postgres-wal-g:16-v3.0.9   bash -lc "touch /var/lib/postgresql/data/recovery.signal &&     postgres -D /var/lib/postgresql/data       -c restore_command='wal-g wal-fetch %f %p'       -c recovery_target_timeline=latest"

# 4) in another shell, verify data then stop/remove the throwaway container + volume
docker exec obs-restore-test psql -U redash -d redash -c 'select now();'
```

Notes: for S3/R2 opt-in, pass the same `WALG_S3_PREFIX`/`AWS_*` env vars instead of mounting the local backup volume. For point-in-time recovery, set `recovery_target_time`/`recovery_target_lsn` before starting the restore Postgres.

## Prod (Phase A profile)

Hardening profile, not production-ready by default. Complete `AGENTS.md` section 8 before any real public exposure.

```bash
# env file must be OUTSIDE the repo
make config ENV=prod ENV_FILE=/secure/path/obs-stack.env
make up     ENV=prod ENV_FILE=/secure/path/obs-stack.env
make ps     ENV=prod ENV_FILE=/secure/path/obs-stack.env
make down   ENV=prod ENV_FILE=/secure/path/obs-stack.env
```

Prod profile: TLS gateway 80/443 only, basic auth (defense-in-depth), internal services not published, Prometheus/Loki/Alloy blocked on public gateway. Config: `deploy/prod/`. Example env template: `.env.example` (copy outside repo; includes `GRAFANA_DB_PASSWORD`).

## Layout

- `deploy/dev/base.yml` — dev Swarm base (networks, volumes, configs)
- `deploy/prod/base.yml` — prod Swarm base (networks, volumes, configs)
- `apps/<service>/stack.yml` — per-service Swarm stack definition
- `apps/` — all service configuration files (organized by service)
- `apps/portal/` — static portal (`index.html`, `services.json`)
- `Makefile` — `ENV=dev|prod` entrypoint

## GitOps CI/CD

- `validate.yml` — PR/push gate: validates dev+prod Swarm stack config and runs a dev smoke test (path-filtered to config changes).
- `deploy.yml` — deploys to the target host on merge to `main` (or manual `workflow_dispatch` with a specific `ref` for rollback). CI holds only deploy SSH credentials; app secrets stay in a host env file outside the repo.
- Rollback: revert the bad commit on `main` (auto-redeploy) or re-run Deploy with a known-good `ref`. See `docs/rollback.md`.
- Pipeline/secrets/setup details: `docs/gitops-pipeline.md`.

## Ops notes

- CloudBeaver: `http://127.0.0.1/cloudbeaver/` (first-run admin setup). Config in `apps/cloud-beaver/`.
- RedisInsight: `http://127.0.0.1/redisinsight/` (browser Redis UI). On first launch add the local Redis connection manually in the UI: host `redis`, port `6379` (no auth/TLS in this stack). Data persists in the `redisinsight_data` Docker volume.
- Redash datasource provisioning: `apps/redash/provision-redash-datasource.sh` (see script/env vars).
- DBHub/Redash/Grafana MCP are local Hermes integrations (`~/.hermes/config.yaml`); do not put secrets in git.
- WAL-G backup monitoring (obs-stack DB backups): `apps/observer/walg-exporter/walg_backup_metrics.py` writes `obs_backup_*` metrics to `${WALG_TEXTFILE_DIR:-./data/walg-backup}/walg_backup.prom` (node_exporter textfile collector). Prometheus rules: `apps/observer/prometheus/rules/walg-backup.rules.yml`. Grafana dashboard is provisioned from `apps/observer/grafana/provisioning/dashboards/` (auto-load on startup). Default target is local; opt-in to software-house-controlled S3/R2 is env-only (`WALG_S3_PREFIX` + credentials) and metrics label can be set via `WALG_BACKUP_TARGET` (no code change). Runbook: `docs/backup-monitoring.md`.
