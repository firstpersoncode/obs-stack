# WAL-G backup metrics exporter (obs-stack backups)

This exporter lives in the `database` app bundle alongside Postgres and WAL-G. It is a thin wrapper around WAL-G's built-in status commands. It does **not** implement backup logic; it only reports WAL-G status as Prometheus metrics for `node_exporter`'s textfile collector.

## Scope

- Monitors **obs-stack's own database backups** managed by WAL-G.
- **Default target:** local backup target.
- **Opt-in target:** the software-house-controlled backup target (dedicated S3/R2 bucket owned by the software house, separate from any client app storage). When that opt-in is configured in WAL-G, the same exporter/metrics/dashboard/alerts cover it because `wal-g backup-list` and `wal-g wal-verify` read whichever target WAL-G is configured to use. The opt-in is a **WAL-G configuration change**, not a code change.
- This wrapper does **not** configure bucket names/credentials/endpoints. WAL-G reads its target/config from its own runtime environment/config (managed outside this repo; secrets never committed).
- Do **not** point this exporter at client app storage buckets.

## What it runs

- `wal-g backup-list --json --detail` — source of backup count / latest backup timestamp / latest size.
- `wal-g wal-verify integrity timeline --json` — source of WAL verification status.

Both commands/args are configurable via env/flags.

## Metrics

Written as gauges (default label `target="local"`; set `WALG_BACKUP_TARGET` to the configured software-house target name when the opt-in S3/R2 target is used):

| Metric | Meaning |
|---|---|
| `obs_backup_last_success_timestamp` | Unix timestamp of latest successful base backup reported by WAL-G (0 if none/unknown). |
| `obs_backup_last_run_timestamp` | Unix timestamp of the last exporter run. |
| `obs_backup_success` | `1` if `backup-list` was collected successfully, else `0`. |
| `obs_backup_count` | Number of backups reported by WAL-G. |
| `obs_backup_latest_size_bytes` | Size of latest backup in bytes (0 if unavailable). |
| `obs_backup_wal_verify` | `1` if WAL verification passed, else `0`. |

## Output

- Default output: `/var/lib/node_exporter/textfile_collector/walg_backup.prom`
- Writes atomically (`tmp` + `fsync` + rename) so node_exporter never reads a partial file.
- Contains **no secrets** (only metric names/labels/values).

## Run manually

```bash
python3 apps/manager/database/walg_backup_metrics.py --print
# or write a file
python3 apps/manager/database/walg_backup_metrics.py \
  --output ./data/walg-backup/walg_backup.prom
```

Useful env/flags:

- `WALG_BINARY` / `--walg-binary` (default `wal-g`)
- `WALG_BACKUP_LIST_ARGS` / `--backup-list-args`
- `WALG_WAL_VERIFY_ARGS` / `--wal-verify-args`
- `WALG_PROM_OUTPUT` / `--output`
- `WALG_BACKUP_TARGET` / `--target` (default `local`)
- `WALG_COMMAND_TIMEOUT` / `--timeout` (seconds)
- `WALG_VERIFY_ENABLED=false` / `--skip-verify`

## systemd timer example (host)

Install script (or run from repo path) and create:

`/etc/systemd/system/walg-backup-metrics.service`
```ini
[Unit]
Description=WAL-G backup metrics exporter (obs-stack)
After=network.target

[Service]
Type=oneshot
# Run as the postgres/wal-g user that has WAL-G env/config access.
User=postgres
Environment=WALG_PROM_OUTPUT=/var/lib/node_exporter/textfile_collector/walg_backup.prom
# Default local target:
Environment=WALG_BACKUP_TARGET=local
# If opted in to the software-house-controlled backup target, set the label to
# that configured target name instead (e.g. software-house-s3). WAL-G target/config
# itself is provided via WAL-G's own env/config outside this repo.
ExecStart=/usr/bin/python3 /opt/obs-stack/apps/manager/database/walg_backup_metrics.py
```

`/etc/systemd/system/walg-backup-metrics.timer`
```ini
[Unit]
Description=Run WAL-G backup metrics exporter every 5 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
Unit=walg-backup-metrics.service

[Install]
WantedBy=timers.target
```

Then:
```bash
sudo systemctl daemon-reload
sudo systemctl enable --now walg-backup-metrics.timer
```

## Adding a new backup target

The default is the local target. The software-house-controlled S3/R2 opt-in uses the **same** exporter/metrics/alerts — just configure WAL-G for that target and set `WALG_BACKUP_TARGET` to the matching label (e.g. `software-house-s3`).

If a future approved task adds another obs-stack backup target, run one exporter instance per target with a distinct `--target` label and distinct output filename, e.g.:

```bash
python3 walg_backup_metrics.py --target local --output /var/lib/node_exporter/textfile_collector/walg_backup_local.prom
python3 walg_backup_metrics.py --target software-house-s3 --output /var/lib/node_exporter/textfile_collector/walg_backup_software_house_s3.prom
```

Keep labels low-cardinality (target name only). Do **not** add secrets, bucket names, credentials, endpoints, or host-specific sensitive identifiers as labels. Never point monitoring at client app storage buckets.