#!/usr/bin/env bash
# WAL-G scheduled base-backup loop for obs-stack (runs in wal-g sidecar).
# - Default target: local filesystem (WALG_FILE_PREFIX).
# - Opt-in target: software-house-controlled S3/R2 (set WALG_S3_PREFIX + creds).
# No secrets are logged. WAL archiving itself is handled by Postgres archive_command.

set -euo pipefail

log() { printf '[wal-g-backup] %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2; }

: "${PGHOST:=redash-postgres}"
: "${PGPORT:=5432}"
: "${PGUSER:=postgres}"
: "${PGDATABASE:=postgres}"
: "${PGDATA:=/var/lib/postgresql/data}"
: "${WALG_FILE_PREFIX:=/var/lib/postgresql/backups}"
: "${WALG_COMPRESSION_METHOD:=lz4}"
: "${WALG_BASEBACKUP_INTERVAL_SECONDS:=86400}"
: "${WALG_RETAIN_BACKUPS:=7}"

export PGHOST PGPORT PGUSER PGDATABASE PGDATA WALG_FILE_PREFIX WALG_COMPRESSION_METHOD

# If an S3/R2 prefix is explicitly configured, WAL-G uses it (opt-in). Otherwise
# keep S3 vars empty so WAL-G uses the local file target (WALG_FILE_PREFIX).
if [ -n "${WALG_S3_PREFIX:-}" ]; then
  export WALG_S3_PREFIX
  # Pass through optional S3 creds/config only when S3 target is selected.
  export AWS_ACCESS_KEY_ID="${AWS_ACCESS_KEY_ID:-}"
  export AWS_SECRET_ACCESS_KEY="${AWS_SECRET_ACCESS_KEY:-}"
  export AWS_ENDPOINT="${AWS_ENDPOINT:-}"
  export AWS_REGION="${AWS_REGION:-}"
  export AWS_S3_FORCE_PATH_STYLE="${AWS_S3_FORCE_PATH_STYLE:-}"
  log "backup target: S3-compatible prefix (opt-in)"
else
  unset WALG_S3_PREFIX AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_ENDPOINT AWS_REGION AWS_S3_FORCE_PATH_STYLE || true
  mkdir -p "$WALG_FILE_PREFIX"
  log "backup target: local file prefix ${WALG_FILE_PREFIX}"
fi

# Wait for Postgres to accept connections.
until pg_isready -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$PGDATABASE" >/dev/null 2>&1; do
  log "waiting for postgres at ${PGHOST}:${PGPORT}..."
  sleep 5
done
log "postgres is ready"

# Ensure local target dir exists (no-op for S3).
if [ -z "${WALG_S3_PREFIX:-}" ]; then
  mkdir -p "$WALG_FILE_PREFIX"
fi

run_backup() {
  log "starting base backup (wal-g backup-push)"
  if wal-g backup-push "$PGDATA"; then
    log "base backup completed"
    # Retention: keep last N base backups. Non-fatal if prune fails (e.g. first run).
    if [ "${WALG_RETAIN_BACKUPS}" -gt 0 ] 2>/dev/null; then
      log "applying retention: keep last ${WALG_RETAIN_BACKUPS} base backups"
      wal-g delete retain FULL "$WALG_RETAIN_BACKUPS" --confirm || log "retention prune failed (non-fatal)"
    fi
    # Write status marker for healthcheck.
    date -u +%Y-%m-%dT%H:%M:%SZ > /tmp/walg-last-backup.ok
    return 0
  else
    log "base backup FAILED"
    return 1
  fi
}

# Initial backup on startup (gives a known-good base backup for fresh dev/prod).
run_backup || true
touch /tmp/walg-backup-loop.ok

while true; do
  sleep "$WALG_BASEBACKUP_INTERVAL_SECONDS"
  run_backup || true
  touch /tmp/walg-backup-loop.ok
done
