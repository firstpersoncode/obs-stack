# WAL-G Backup Monitoring (obs-stack)

This document describes how obs-stack monitors its **own database backups** produced by WAL-G.

## Scope / target

- **Default:** local WAL-G backup target.
- **Opt-in:** software-house-controlled backup target (dedicated S3/R2 bucket owned by the software house, separate from any client app storage). When WAL-G is configured for that target, the same wrapper/metrics/dashboard/alerts apply because `wal-g backup-list` and `wal-g wal-verify` report against the configured WAL-G target.
- The opt-in is a **WAL-G configuration change** (WAL-G env/config), not a code change in this repo.
- This repo does **not** store backup credentials, bucket names, endpoints, or keys. Never point monitoring at client app storage buckets.

## How metrics are produced

`config/observer/walg-exporter/walg_backup_metrics.py` is a thin wrapper around WAL-G's built-in status commands:

1. Runs `wal-g backup-list --json --detail` (configurable via `WALG_BACKUP_LIST_ARGS`).
   - Parses JSON (or falls back to table/text parsing) to compute backup count, latest backup timestamp, and latest backup size.
2. Runs `wal-g wal-verify integrity timeline --json` (configurable via `WALG_WAL_VERIFY_ARGS`).
   - Treats WAL-G status `OK`/`FOUND` as healthy; any other status or non-zero exit is a failure.
3. Writes a Prometheus textfile **atomically** (`.tmp` + fsync + rename) so node_exporter never reads a partial file.

The wrapper emits metrics even on failure (e.g. `obs_backup_success=0`, `obs_backup_wal_verify=0`) so Prometheus can alert on bad state instead of missing data.

## Metrics

All metrics are gauges with a low-cardinality `target` label (default `local`; set `WALG_BACKUP_TARGET` to the configured software-house target name when opted in).

| Metric | Type | Description |
|---|---|---|
| `obs_backup_last_success_timestamp` | gauge | Unix timestamp of latest successful base backup reported by WAL-G (0 if none/unknown). |
| `obs_backup_last_run_timestamp` | gauge | Unix timestamp of last exporter run attempt. |
| `obs_backup_success` | gauge | `1` if `backup-list` was collected/parsing succeeded, else `0`. |
| `obs_backup_count` | gauge | Number of backups reported by WAL-G. |
| `obs_backup_latest_size_bytes` | gauge | Size in bytes of latest backup (0 when unavailable). |
| `obs_backup_wal_verify` | gauge | `1` if `wal-g wal-verify` passed, else `0`. |

## Where the .prom file lives

- **Exporter default output:** `/var/lib/node_exporter/textfile_collector/walg_backup.prom`
- **In this compose stack:** node_exporter mounts `${WALG_TEXTFILE_DIR:-./data/walg-backup}` (host) to `/var/lib/node_exporter/textfile_collector` (container, read-only) and runs with:
  - `--collector.textfile.directory=/var/lib/node_exporter/textfile_collector`

So the default host-visible file is:

```text
./data/walg-backup/walg_backup.prom
```

The `data/` directory is gitignored; `.prom` output files must not be committed.

## Running the exporter

Manual run (prints metrics):

```bash
python3 config/observer/walg-exporter/walg_backup_metrics.py --print
```

Write to the stack's default host directory:

```bash
mkdir -p ./data/walg-backup
python3 config/observer/walg-exporter/walg_backup_metrics.py \
  --output ./data/walg-backup/walg_backup.prom \
  --target local
```

For the software-house S3/R2 opt-in (WAL-G already configured for that target via its own env/config):

```bash
python3 config/observer/walg-exporter/walg_backup_metrics.py \
  --output ./data/walg-backup/walg_backup.prom \
  --target software-house-s3
```

Recommended scheduling: every 5 minutes (systemd timer/cron) on the host that has WAL-G access to the configured backup target. See `config/observer/walg-exporter/README.md` for a systemd example.

## Prometheus / Grafana / Alert wiring

- **node_exporter** exposes textfile metrics at `node-exporter:9100` (existing Prometheus scrape job).
- **Prometheus** loads alert rules from `config/observer/prometheus/rules/*.yml` (mounted to `/etc/prometheus/rules`).
- **Grafana** provisions dashboards from `config/observer/grafana/provisioning/dashboards/` (auto-loaded on startup; no manual UI import).
- **Alertmanager**: rules are defined in Prometheus rule files and are ready for Alertmanager routing when Alertmanager is added (obs-stack gap #3). Until then, alerts are visible in Prometheus/Grafana Alerts UI.

## Alert rules

Defined in `config/observer/prometheus/rules/walg-backup.rules.yml`:

| Alert | Condition | Severity |
|---|---|---|
| `WalgBackupStale` | last successful backup age > 25h (while last collection succeeded) | critical |
| `WalgBackupLastRunFailed` | exporter reports `obs_backup_success=0` | critical |
| `WalgBackupWalVerifyFailed` | exporter reports `obs_backup_wal_verify=0` | critical |
| `WalgBackupMissing` | backup metrics absent from scrape | warning |
| `WalgBackupCountDropped` | backup count dropped vs previous-day window | warning |

## Runbook notes

### WalgBackupStale
- Check scheduler/timer running the exporter and the WAL-G backup job.
- Run `wal-g backup-list --detail` with the same WAL-G config used by backups.
- Confirm backup target access/credentials (from secret manager / runtime env, not repo files).

### WalgBackupLastRunFailed
- Check exporter logs (`journalctl -u walg-backup-metrics.service` or cron output).
- Run the exporter manually with `--print`.
- Verify `wal-g` binary is on PATH for the runtime user and WAL-G config is loaded.

### WalgBackupWalVerifyFailed
- Run `wal-g wal-verify integrity timeline` manually with the same WAL-G config.
- Inspect WAL archiving and recent base-backup/WAL segment continuity.
- Treat as potential restore-risk until verified healthy.

### WalgBackupMissing
- Confirm `.prom` file exists in `${WALG_TEXTFILE_DIR:-./data/walg-backup}`.
- Confirm node_exporter has the textfile collector arg and mount.
- Query Prometheus: `obs_backup_last_run_timestamp`.

### WalgBackupCountDropped
- Confirm retention/prune policy change was intentional.
- Check `wal-g backup-list --detail` before/after window.
- If unexpected, investigate backup deletion/corruption and verify restore point availability.

## Adding a new backup target

1. Configure WAL-G for the new obs-stack backup target via its own env/config (outside this repo). Do not commit secrets.
2. Run an exporter instance with a distinct low-cardinality `--target` label and distinct output filename in the same textfile directory.
3. Keep `obs_backup_*` metric names unchanged; the dashboard/alerts aggregate by `target`.
4. Do not add bucket names, endpoints, credentials, or client app storage identifiers to labels/files.

## Verification

Syntax/format checks:

```bash
python3 -m py_compile config/observer/walg-exporter/walg_backup_metrics.py
python3 -m json.tool config/observer/grafana/provisioning/dashboards/json/walg-backup.json >/dev/null
```

Prometheus rule check (uses Docker image in this repo's toolchain style):

```bash
docker run --rm --entrypoint promtool \
  -v "$PWD/config/observer/prometheus/prometheus.yml:/etc/prometheus/prometheus.yml:ro" \
  -v "$PWD/config/observer/prometheus/rules:/etc/prometheus/rules:ro" \
  prom/prometheus:v2.55.1 \
  check rules /etc/prometheus/rules/walg-backup.rules.yml
```

Local smoke (no real WAL-G needed): run the wrapper against fake commands via PATH to generate a `.prom`, mount `./data/walg-backup` into node_exporter, then query Prometheus for `obs_backup_*`.
