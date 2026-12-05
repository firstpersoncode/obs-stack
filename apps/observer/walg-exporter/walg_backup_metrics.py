#!/usr/bin/env python3
"""
WAL-G backup metrics exporter for Prometheus node_exporter textfile collector.

Runs WAL-G's built-in status commands (backup-list, wal-verify), parses their
structured output, and writes a .prom file atomically. No secrets are written.

Scope: obs-stack database backups managed by WAL-G. Default target is the local
backup target; if the deployment opts in to the software-house-controlled backup
target (S3/R2), the same exporter covers it because WAL-G reads whichever target
is configured in its own environment/config. The opt-in is a WAL-G configuration
change, not a code change. This wrapper does not configure credentials/endpoints
and must never reference client app storage buckets.
"""
from __future__ import annotations

import argparse
import json
import os
import shlex
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

METRICS = {
    "obs_backup_last_success_timestamp": "Unix timestamp of the last successful base backup.",
    "obs_backup_last_run_timestamp": "Unix timestamp of the last metrics collection attempt.",
    "obs_backup_success": "1 if the last backup status collection succeeded, 0 otherwise.",
    "obs_backup_count": "Number of available backups reported by WAL-G.",
    "obs_backup_latest_size_bytes": "Size in bytes of the latest backup (0 when unavailable).",
    "obs_backup_wal_verify": "1 if WAL verification passed, 0 if failed or unavailable.",
}


def log(msg: str) -> None:
    print(f"[walg-backup-metrics] {msg}", file=sys.stderr)


def now_ts() -> int:
    return int(datetime.now(timezone.utc).timestamp())


def parse_ts(value: Any) -> int:
    """Parse a WAL-G timestamp into unix seconds; return 0 if unknown."""
    if value is None or value == "":
        return 0
    if isinstance(value, (int, float)):
        # WAL-G sometimes emits unix seconds; milliseconds are unlikely but guard.
        ts = int(value)
        return ts if ts < 10_000_000_000 else int(ts / 1000)
    if isinstance(value, str):
        s = value.strip()
        if not s:
            return 0
        # numeric string
        if s.isdigit():
            return parse_ts(int(s))
        # RFC3339 / ISO8601 variants
        for fmt in (None,):
            try:
                # Python 3.11+ handles +00:00; WAL-G often emits RFC3339Nano.
                cleaned = s.replace("Z", "+00:00")
                # Trim nanosecond fractional seconds to microseconds for fromisoformat.
                if "." in cleaned:
                    head, tail = cleaned.split(".", 1)
                    # split timezone from fraction
                    tz = ""
                    frac = tail
                    for i, ch in enumerate(tail):
                        if ch in "+-":
                            frac = tail[:i]
                            tz = tail[i:]
                            break
                    else:
                        # maybe no tz
                        frac = tail
                    frac = (frac[:6]).ljust(6, "0")
                    cleaned = f"{head}.{frac}{tz}"
                dt = datetime.fromisoformat(cleaned)
                if dt.tzinfo is None:
                    dt = dt.replace(tzinfo=timezone.utc)
                return int(dt.timestamp())
            except Exception:
                pass
        # Common WAL-G format fallback: 2006-01-02T15:04:05.000000Z style already handled;
        # try a few strptime patterns.
        for fmt in (
            "%Y-%m-%dT%H:%M:%S.%f%z",
            "%Y-%m-%dT%H:%M:%S%z",
            "%Y-%m-%d %H:%M:%S.%f%z",
            "%Y-%m-%d %H:%M:%S%z",
            "%Y-%m-%d %H:%M:%S",
            "%Y-%m-%dT%H:%M:%S",
        ):
            try:
                dt = datetime.strptime(s.replace("Z", "+00:00"), fmt)
                if dt.tzinfo is None:
                    dt = dt.replace(tzinfo=timezone.utc)
                return int(dt.timestamp())
            except Exception:
                continue
    return 0


def run_cmd(cmd: list[str], timeout: int) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        text=True,
        capture_output=True,
        timeout=timeout,
        check=False,
        env=os.environ.copy(),
    )


def parse_backup_list_json(raw: str) -> list[dict[str, Any]]:
    raw = raw.strip()
    if not raw:
        return []
    data = json.loads(raw)
    if isinstance(data, list):
        return [x for x in data if isinstance(x, dict)]
    if isinstance(data, dict):
        # Some formats return {"backups": [...]} or keyed objects.
        for key in ("backups", "backup_list", "Backups"):
            if isinstance(data.get(key), list):
                return [x for x in data[key] if isinstance(x, dict)]
        # If dict values look like backup records, keep them.
        rows = []
        for k, v in data.items():
            if isinstance(v, dict):
                row = {"backup_name": k}
                row.update(v)
                rows.append(row)
        if rows:
            return rows
    raise ValueError(f"Unsupported backup-list JSON shape: {type(data).__name__}")


def parse_backup_list_text(raw: str) -> list[dict[str, Any]]:
    """Best-effort fallback for non-JSON output (name + time lines/tables)."""
    rows: list[dict[str, Any]] = []
    for line in raw.splitlines():
        line = line.strip()
        if not line or line.lower().startswith("name") or line.startswith("+") or line.startswith("| name"):
            continue
        # Common table row: | name | modified | wal_segment_backup_start |
        if line.startswith("|") and line.endswith("|"):
            parts = [p.strip() for p in line.strip("|").split("|")]
            if len(parts) >= 2 and parts[0] and parts[0].lower() != "name":
                rows.append({"backup_name": parts[0], "time": parts[1]})
            continue
        # Space-separated: <name> <time...>
        parts = line.split()
        if len(parts) >= 2:
            rows.append({"backup_name": parts[0], "time": " ".join(parts[1:])})
    return rows


def backup_time(record: dict[str, Any]) -> int:
    for key in (
        "time",
        "start_time",
        "finish_time",
        "modify_time",
        "created_time",
        "creation_time",
        "Time",
        "StartTime",
        "FinishTime",
    ):
        if key in record:
            ts = parse_ts(record[key])
            if ts:
                return ts
    return 0


def backup_size(record: dict[str, Any]) -> int:
    for key in (
        "compressed_size",
        "uncompressed_size",
        "size",
        "compressedSize",
        "uncompressedSize",
        "Size",
    ):
        if key in record:
            val = record[key]
            try:
                if isinstance(val, str):
                    val = val.strip()
                    if not val:
                        continue
                return max(0, int(float(val)))
            except Exception:
                continue
    return 0


def collect_backup_metrics(cmd: list[str], timeout: int) -> dict[str, Any]:
    result = {"success": 0, "count": 0, "last_success_ts": 0, "latest_size_bytes": 0, "error": None}
    try:
        proc = run_cmd(cmd, timeout)
    except FileNotFoundError:
        result["error"] = f"wal-g binary not found: {cmd[0]}"
        return result
    except subprocess.TimeoutExpired:
        result["error"] = f"backup-list timed out after {timeout}s"
        return result
    except Exception as e:
        result["error"] = f"backup-list failed: {e}"
        return result

    if proc.returncode != 0:
        stderr = (proc.stderr or "").strip()
        stdout = (proc.stdout or "").strip()
        detail = stderr or stdout or f"exit {proc.returncode}"
        result["error"] = f"backup-list error: {detail[:500]}"
        return result

    raw = (proc.stdout or "").strip()
    try:
        records = parse_backup_list_json(raw)
    except Exception:
        try:
            records = parse_backup_list_text(raw)
        except Exception as e:
            result["error"] = f"backup-list parse error: {e}"
            return result

    result["success"] = 1
    result["count"] = len(records)
    if records:
        # Choose latest by timestamp; fall back to last record.
        dated = [(backup_time(r), r) for r in records]
        dated.sort(key=lambda x: x[0])
        latest_ts, latest = dated[-1]
        if latest_ts == 0:
            # no parseable timestamps; use last record as latest, but don't invent time
            latest = records[-1]
            latest_ts = backup_time(latest)
        result["last_success_ts"] = latest_ts
        result["latest_size_bytes"] = backup_size(latest)
    return result


def parse_verify_json(raw: str) -> tuple[int | None, str | None]:
    data = json.loads(raw)
    if not isinstance(data, dict):
        return None, "wal-verify JSON is not an object"
    # WAL-G wal-verify --json returns sections like integrity/timeline with status.
    statuses: list[str] = []
    for key, value in data.items():
        if isinstance(value, dict):
            status = value.get("status")
            if isinstance(status, str):
                statuses.append(status.upper())
    if not statuses:
        # maybe top-level status
        status = data.get("status")
        if isinstance(status, str):
            statuses.append(status.upper())
    if not statuses:
        return None, "wal-verify JSON contained no status fields"
    bad = [s for s in statuses if s not in ("OK", "FOUND", "SUCCESS")]
    return (0 if bad else 1), None


def parse_verify_text(raw: str) -> tuple[int | None, str | None]:
    text = raw.upper()
    if not text.strip():
        return None, "wal-verify produced no output"
    # Explicit failure markers first.
    fail_markers = ("STATUS: FAIL", "STATUS: MISSING", "STATUS: ERROR", "[ERROR]", "INTEGRITY CHECK STATUS: FAIL")
    if any(m in text for m in fail_markers):
        return 0, None
    ok_markers = ("INTEGRITY CHECK STATUS: OK", "STATUS: OK", "STATUS: FOUND")
    if any(m in text for m in ok_markers):
        # Make sure there isn't a mixed FAIL elsewhere.
        if "FAIL" in text or "MISSING" in text:
            return 0, None
        return 1, None
    return None, "could not determine wal-verify status from output"


def collect_verify_metrics(cmd: list[str], timeout: int) -> dict[str, Any]:
    result = {"verify": 0, "available": 0, "error": None}
    try:
        proc = run_cmd(cmd, timeout)
    except FileNotFoundError:
        result["error"] = f"wal-g binary not found: {cmd[0]}"
        return result
    except subprocess.TimeoutExpired:
        result["error"] = f"wal-verify timed out after {timeout}s"
        return result
    except Exception as e:
        result["error"] = f"wal-verify failed: {e}"
        return result

    raw = ((proc.stdout or "") + "\n" + (proc.stderr or "")).strip()
    parsed: tuple[int | None, str | None] = (None, None)
    try:
        parsed = parse_verify_json((proc.stdout or "").strip())
    except Exception:
        parsed = parse_verify_text(raw)

    status, err = parsed
    if proc.returncode != 0 and status != 1:
        # Non-zero exit is a failure unless we positively parsed an OK status.
        result["available"] = 1 if raw else 0
        result["verify"] = 0
        detail = (proc.stderr or proc.stdout or "").strip()
        result["error"] = err or f"wal-verify exit {proc.returncode}: {detail[:500]}"
        return result

    if status is None:
        result["error"] = err or "wal-verify status unknown"
        result["available"] = 1 if raw else 0
        result["verify"] = 0
        return result

    result["available"] = 1
    result["verify"] = status
    if status != 1:
        result["error"] = err or "wal-verify reported non-OK status"
    return result


def render_prom(metrics: dict[str, float | int], labels: dict[str, str]) -> str:
    label_str = ",".join(f'{k}="{v}"' for k, v in sorted(labels.items()))
    lines: list[str] = []
    for name, help_text in METRICS.items():
        lines.append(f"# HELP {name} {help_text}")
        lines.append(f"# TYPE {name} gauge")
        value = metrics[name]
        if isinstance(value, float):
            rendered = format(value, ".6f").rstrip("0").rstrip(".")
        else:
            rendered = str(int(value))
        lines.append(f"{name}{{{label_str}}} {rendered}")
    return "\n".join(lines) + "\n"


def atomic_write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=path.name + ".", dir=str(path.parent))
    tmp = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(content)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    except Exception:
        try:
            tmp.unlink()
        except Exception:
            pass
        raise


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Write WAL-G backup metrics for node_exporter textfile collector.")
    p.add_argument("--output", default=os.environ.get("WALG_PROM_OUTPUT", "/var/lib/node_exporter/textfile_collector/walg_backup.prom"),
                   help="Output .prom file path (env: WALG_PROM_OUTPUT)")
    p.add_argument("--walg-binary", default=os.environ.get("WALG_BINARY", "wal-g"),
                   help="wal-g binary (env: WALG_BINARY)")
    p.add_argument("--backup-list-args",
                   default=os.environ.get("WALG_BACKUP_LIST_ARGS", "backup-list --json --detail"),
                   help="Arguments for wal-g backup listing (env: WALG_BACKUP_LIST_ARGS)")
    p.add_argument("--wal-verify-args",
                   default=os.environ.get("WALG_WAL_VERIFY_ARGS", "wal-verify integrity timeline --json"),
                   help="Arguments for wal-g wal-verify (env: WALG_WAL_VERIFY_ARGS)")
    p.add_argument("--target", default=os.environ.get("WALG_BACKUP_TARGET", "local"),
                   help="Logical backup target label (env: WALG_BACKUP_TARGET). "
                        "Default 'local'; set to the configured software-house backup target name when opted in.")
    p.add_argument("--timeout", type=int, default=int(os.environ.get("WALG_COMMAND_TIMEOUT", "60")),
                   help="Per-command timeout seconds (env: WALG_COMMAND_TIMEOUT)")
    p.add_argument("--skip-verify", action="store_true",
                   default=os.environ.get("WALG_VERIFY_ENABLED", "true").lower() in ("0", "false", "no"),
                   help="Skip wal-verify (env: WALG_VERIFY_ENABLED=false)")
    p.add_argument("--print", action="store_true", dest="print_only",
                   help="Print metrics to stdout instead of writing file")
    return p.parse_args()


def main() -> int:
    args = parse_args()
    target = args.target.strip() or "local"

    run_ts = now_ts()
    list_cmd = [args.walg_binary] + shlex.split(args.backup_list_args)
    verify_cmd = [args.walg_binary] + shlex.split(args.wal_verify_args)

    backup = collect_backup_metrics(list_cmd, timeout=args.timeout)
    if backup["error"]:
        log(backup["error"])

    if args.skip_verify:
        verify = {"verify": 0, "available": 0, "error": "wal-verify skipped"}
        log("wal-verify skipped")
    else:
        verify = collect_verify_metrics(verify_cmd, timeout=args.timeout)
        if verify["error"]:
            log(verify["error"])

    metrics = {
        "obs_backup_last_success_timestamp": int(backup["last_success_ts"]),
        "obs_backup_last_run_timestamp": int(run_ts),
        "obs_backup_success": int(backup["success"]),
        "obs_backup_count": int(backup["count"]),
        "obs_backup_latest_size_bytes": int(backup["latest_size_bytes"]),
        "obs_backup_wal_verify": int(verify["verify"]),
    }
    labels = {"target": target}
    content = render_prom(metrics, labels)

    if args.print_only:
        sys.stdout.write(content)
    else:
        out = Path(args.output)
        atomic_write(out, content)
        log(f"wrote {out}")

    # Exit 0 after writing metrics so a scheduler captures state via the .prom file.
    # Non-zero exit would hide the failure signal from Prometheus.
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
