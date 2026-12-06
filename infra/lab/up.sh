#!/usr/bin/env bash
# E1: one-command two-node lab. It prepares the env, ensures/joins Swarm,
# runs the E1 preflight, then deploys the canonical stack with `make up`,
# runs the bootstrap, waits for health, and prints a placement/health summary.
# It does not fix E2 (bootstrap URL/idempotency or nginx optional upstream).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LAB_BRANCH="${LAB_BRANCH:-}"
LAB_REUSE_ENV="${LAB_REUSE_ENV:-1}"
LAB_FRESH_ENV="${LAB_FRESH_ENV:-0}"
LAB_HEALTH_URL="${LAB_HEALTH_URL:-}"
LAB_HTTP_PORT="${LAB_HTTP_PORT:-80}"
LAB_KEEP_ON_FAILURE="${LAB_KEEP_ON_FAILURE:-1}"

log "E1 lab up: stack=$LAB_STACK env=$LAB_ENV worker=$LAB_WORKER backend=$(lab_backend)"

# ---------------------------------------------------------------- env file
if [[ ! -f "$LAB_ENV_FILE" || "$LAB_FRESH_ENV" == "1" ]]; then
  LAB_REUSE_ENV=0 "$LAB_ROOT/infra/lab/genenv.sh"
else
  ok "reusing lab env: $LAB_ENV_FILE"
fi

# ---------------------------------------------------------------- ensure swarm
SWARM_STATE="$(docker info --format '{{.Swarm.LocalNodeState}}' 2>/dev/null || echo unknown)"
if [[ "$SWARM_STATE" != "active" ]]; then
  MGR_IP="${LAB_MANAGER_ADVERTISE_ADDR:-}"
  if [[ -z "$MGR_IP" ]]; then
    fail "cannot determine a manager advertise address; set LAB_MANAGER_ADVERTISE_ADDR (the harness cannot run host commands inside the OrbStack Docker VM)"
  fi
  log "initializing Swarm on manager advertise address $MGR_IP"
  docker swarm init --advertise-addr "$MGR_IP"
fi
MANAGER_ADDR="$(lab_manager_addr)"
if [[ -z "$MANAGER_ADDR" ]]; then
  fail "cannot determine the manager advertise address after Swarm init"
fi
log "manager advertise address: $MANAGER_ADDR"

NODE_ID="$(docker node ls --filter "name=${LAB_WORKER}" --format '{{.ID}}' 2>/dev/null | head -1 || true)"
if [[ -z "$NODE_ID" ]]; then
  WORKER_IP="$(lab_worker_ip)"
  JOIN_TOKEN="$(docker swarm join-token -q worker)"
  log "joining worker $LAB_WORKER ($WORKER_IP) with advertise addr $WORKER_IP"
  lab_node_exec worker "docker swarm join --token '$JOIN_TOKEN' --advertise-addr '$WORKER_IP' '$MANAGER_ADDR:2377'"
  unset JOIN_TOKEN
  sleep 5
fi

# ---------------------------------------------------------------- preflight
if [[ "$LAB_SKIP_PREFLIGHT" != "1" ]]; then
  log "running preflight (fails before deploy)"
  if ! "$LAB_ROOT/infra/lab/preflight.sh"; then
    fail "preflight failed; no deploy was attempted. Fix the errors above or use LAB_ALLOW_DOCKER_SKEW=1 / LAB_SKIP_PREFLIGHT=1 only for a labelled diagnostic run."
  fi
else
  warn "LAB_SKIP_PREFLIGHT=1: skipping preflight for a labelled diagnostic run; this is not a clean-run proof"
fi

# ---------------------------------------------------------------- checkout/branch
CURRENT_BRANCH="$(git -C "$LAB_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
CURRENT_SHA="$(git -C "$LAB_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [[ -n "$LAB_BRANCH" && "$LAB_BRANCH" != "$CURRENT_BRANCH" ]]; then
  log "checking out program branch $LAB_BRANCH"
  git -C "$LAB_ROOT" fetch --depth=1 origin "$LAB_BRANCH"
  git -C "$LAB_ROOT" checkout "$LAB_BRANCH"
fi
log "deploying branch=$CURRENT_BRANCH sha=$CURRENT_SHA"
DIRTY="$(git -C "$LAB_ROOT" status --porcelain 2>/dev/null || true)"
if [[ -n "$DIRTY" && "${LAB_ALLOW_DIRTY:-0}" != "1" ]]; then
  fail "working tree is dirty; commit/stash first (or set LAB_ALLOW_DIRTY=1 for a diagnostic run)"
fi

# ---------------------------------------------------------------- deploy
log "deploying with the canonical path: make up ENV=$LAB_ENV STACK_NAME=$LAB_STACK"
NGINX_STACK_REL="apps/manager/nginx/dev/stack.yml"
NGINX_STACK_PATCHED=""
if [[ "$LAB_HTTP_PORT" != "80" ]]; then
  NGINX_STACK_PATCHED="$(mktemp)"
  sed "s/^    - published: 80$/    - published: ${LAB_HTTP_PORT}/" "$LAB_ROOT/$NGINX_STACK_REL" > "$NGINX_STACK_PATCHED"
  if ! grep -q "published: ${LAB_HTTP_PORT}" "$NGINX_STACK_PATCHED"; then
    fail "could not override the nginx published port to ${LAB_HTTP_PORT}; expected 'published: 80' in $NGINX_STACK_REL"
  fi
  log "lab nginx published port: 80 -> ${LAB_HTTP_PORT} (same service/config, host binding only)"
fi
SERVICE_STACKS=()
SERVICE_STACKS_STR=""
while IFS= read -r f; do
  [[ -z "$f" ]] && continue
  if [[ -n "$NGINX_STACK_PATCHED" && "$f" == "$NGINX_STACK_REL" ]]; then
    SERVICE_STACKS+=("$NGINX_STACK_PATCHED")
  else
    SERVICE_STACKS+=("$f")
  fi
done < <(
  cd "$LAB_ROOT" && for root in apps/manager apps/worker; do
    for f in "$root"/*/dev/stack.yml "$root"/*/dev/config.yml; do
      printf '%s\n' "$f"
    done
  done
)
SERVICE_STACKS_STR="${SERVICE_STACKS[*]}"
if ! (cd "$LAB_ROOT" && STACK_NAME="$LAB_STACK" make up ENV="$LAB_ENV" ENV_FILE="$LAB_ENV_FILE" SERVICE_STACKS="$SERVICE_STACKS_STR"); then
  log "deploy command failed; current task errors:"
  docker stack ps "$LAB_STACK" --no-trunc --format '{{.Name}} {{.Node}} {{.CurrentState}} {{.Error}}' 2>/dev/null | tail -40 || true
  [[ -n "$NGINX_STACK_PATCHED" ]] && rm -f "$NGINX_STACK_PATCHED"
  exit 1
fi
[[ -n "$NGINX_STACK_PATCHED" ]] && rm -f "$NGINX_STACK_PATCHED"

# ---------------------------------------------------------------- bootstrap
log "running bootstrap (first pass)"
set +e
BOOTSTRAP_OUT="$(STACK_NAME="$LAB_STACK" make -C "$LAB_ROOT" bootstrap ENV="$LAB_ENV" ENV_FILE="$LAB_ENV_FILE" 2>&1)"
BOOTSTRAP_RC=$?
set -e
printf '%s\n' "$BOOTSTRAP_OUT"
if [[ $BOOTSTRAP_RC -ne 0 ]]; then
  warn "make bootstrap exited $BOOTSTRAP_RC (the canonical Makefile currently swallows create_db errors with '|| true')"
fi

log "running bootstrap (idempotency/rerun pass)"
set +e
BOOTSTRAP2_OUT="$(STACK_NAME="$LAB_STACK" make -C "$LAB_ROOT" bootstrap ENV="$LAB_ENV" ENV_FILE="$LAB_ENV_FILE" 2>&1)"
BOOTSTRAP2_RC=$?
set -e
printf '%s\n' "$BOOTSTRAP2_OUT"
if [[ $BOOTSTRAP2_RC -ne 0 ]]; then
  warn "second make bootstrap exited $BOOTSTRAP2_RC"
fi
if ! printf '%s\n' "$BOOTSTRAP_OUT" | grep -qi 'already initialized'; then
  warn "bootstrap does not explicitly report 'already initialized' on rerun (E2: make one reliable idempotent path)"
fi

# Verify the Redash metadata DB is actually initialized, not just that the
# bootstrap command returned 0.
NET="$(docker network ls --filter "name=^${LAB_STACK}_obs$" -q | head -1 || true)"
DB_INIT_COUNT="unknown"
if [[ -n "$NET" ]]; then
  set +e
  # shellcheck disable=SC1091
  set -a; . "$LAB_ENV_FILE"; set +a
  DB_INIT_COUNT="$(docker run --rm --network "$NET" -e PGPASSWORD="${REDASH_DB_PASSWORD:-}" \
    ghcr.io/0xfl4g/postgres-wal-g:16-v3.0.9 --entrypoint psql \
    -h postgres -U redash -d redash -tAc 'select count(*) from alembic_version' 2>/dev/null | tr -d '[:space:]' || echo 0)"
  set +e
  log "Redash alembic_version rows: ${DB_INIT_COUNT:-0}"
  if [[ -z "$DB_INIT_COUNT" || "$DB_INIT_COUNT" == "0" ]]; then
    warn "Redash metadata DB is not initialized (alembic_version rows=${DB_INIT_COUNT:-0}); E2 must fix the bootstrap/migration path"
  fi
else
  warn "lab overlay network not found; cannot verify Redash DB initialization"
fi

# ---------------------------------------------------------------- wait/health
if [[ -n "$LAB_HEALTH_URL" ]]; then
  HEALTH_URL="$LAB_HEALTH_URL"
elif [[ "$LAB_HTTP_PORT" == "80" ]]; then
  HEALTH_URL="http://${MANAGER_ADDR}"
else
  HEALTH_URL="http://${MANAGER_ADDR}:${LAB_HTTP_PORT}"
fi
log "waiting up to ${LAB_HEALTH_TIMEOUT}s for health at $HEALTH_URL"
DEADLINE=$(( $(date +%s) + LAB_HEALTH_TIMEOUT ))
LAST_SERVICES=""
HEALTH_OK=0
while (( $(date +%s) < DEADLINE )); do
  SERVICES="$(docker stack services "$LAB_STACK" --format '{{.Name}} {{.Replicas}}' 2>/dev/null || true)"
  PENDING=""
  while read -r name replicas; do
    [[ -z "${name:-}" ]] && continue
    case "$name" in
      "${LAB_STACK}_redash-init"|"${LAB_STACK}_wal-g-init-perms") continue ;;
    esac
    ready="${replicas%%/*}"; desired="${replicas##*/}"
    if [[ "$ready" != "$desired" ]]; then
      PENDING="${PENDING}${name}=${replicas} "
    fi
  done <<< "$SERVICES"
  if [[ -z "$PENDING" && "$SERVICES" != "$LAST_SERVICES" ]]; then
    LAST_SERVICES="$SERVICES"
    sleep 3
    SERVICES="$(docker stack services "$LAB_STACK" --format '{{.Name}} {{.Replicas}}' 2>/dev/null || true)"
    PENDING=""
    while read -r name replicas; do
      [[ -z "${name:-}" ]] && continue
      case "$name" in
        "${LAB_STACK}_redash-init"|"${LAB_STACK}_wal-g-init-perms") continue ;;
      esac
      ready="${replicas%%/*}"; desired="${replicas##*/}"
      if [[ "$ready" != "$desired" ]]; then PENDING="${PENDING}${name}=${replicas} "; fi
    done <<< "$SERVICES"
  fi
  if [[ -z "$PENDING" ]]; then
    HEALTH_OK=1
    # Endpoints
    ENDPOINT_OK=1
    for path in /health /redash/ /grafana/ /prometheus/; do
      code="$(curl -sS -o /dev/null -m 5 -w '%{http_code}' "${HEALTH_URL}${path}" 2>/dev/null || echo 000)"
      if [[ "$code" =~ ^[23][0-9][0-9]$ ]]; then
        ok "  GET $path -> $code"
      else
        warn "  GET $path -> $code"
        ENDPOINT_OK=0
      fi
    done
    # Worker -> Redash (worker must reach the Redash service over the overlay)
    if lab_node_exec worker "docker run --rm --network ${LAB_STACK}_obs redash/redash:26.9.0 curl -fsS http://redash-server:5000/redash/ping" >/tmp/obs-lab-worker-redash.$$ 2>&1; then
      ok "  worker -> redash-server:5000/redash/ping OK"
    else
      warn "  worker -> redash-server:5000/redash/ping FAILED: $(tail -3 /tmp/obs-lab-worker-redash.$$ | tr '\n' ' ')"
      ENDPOINT_OK=0
    fi
    rm -f /tmp/obs-lab-worker-redash.$$
    # Manager -> Redis/Postgres (one-off containers on the manager daemon)
    if docker run --rm --network "$NET" redis:7-alpine redis-cli -h redis ping 2>/dev/null | grep -q PONG; then
      ok "  manager -> redis PING OK"
    else
      warn "  manager -> redis PING FAILED"; ENDPOINT_OK=0
    fi
    if docker run --rm --network "$NET" -e PGPASSWORD="${REDASH_DB_PASSWORD:-}" \
      ghcr.io/0xfl4g/postgres-wal-g:16-v3.0.9 --entrypoint psql \
      -h postgres -U redash -d redash -tAc 'select 1' 2>/dev/null | grep -q 1; then
      ok "manager -> postgres SELECT 1 OK"
    else
      warn "manager -> postgres SELECT 1 FAILED"; ENDPOINT_OK=0
    fi
    if [[ $ENDPOINT_OK -eq 1 ]]; then
      HEALTH_OK=1
      break
    fi
  fi
  printf '.' >&2
  sleep "$LAB_POLL"
done
echo >&2

# ---------------------------------------------------------------- summary
MANAGER_VER="$(lab_docker_version manager)"
WORKER_VER="$(lab_docker_version worker)"
if [[ $HEALTH_OK -ne 1 ]]; then
  HEALTH_OK=0
fi
lab_print_summary "$HEALTH_URL"
section "E1 result"
if [[ $HEALTH_OK -eq 1 ]]; then
  ok "lab is healthy: deploy, bootstrap, placement, and endpoint checks passed"
  exit 0
fi

cat >&2 <<EOF

\033[1;31mLAB NOT GREEN\033[0m
The harness, preflight, deploy, and teardown paths are implemented, but the canonical stack did not reach a clean green state in this run.
Likely E2-owned gaps (do not widen scope here):
  1. Redash bootstrap: apps/worker/redash/dev/stack.yml:6,28,66,96 and Makefile:94-106 use a hardcoded/separate DB URL; the one-shot init is not a single idempotent path. alembic_version rows: ${DB_INIT_COUNT:-unknown}.
  2. nginx optional upstream: apps/manager/nginx/dev/nginx.conf:14-33 resolve static upstreams at config load; a missing/not-yet-started backend (e.g. grafana/redisinsight) makes nginx exit at startup. E2 must make core routes independent of RedisInsight.
  3. Signal/init: Redash/CloudBeaver/Alloy tasks show "zombie ... Use the --init option" and "did not receive an exit event"; add an init process/stop contract to the affected services (E2).
  4. RedisInsight: apps/manager/redis/dev/stack.yml:38-44 healthcheck/startup contract; the service is unhealthy while nginx depends on it (E2).
  5. Docker skew: manager=${MANAGER_VER:-?} worker=${WORKER_VER:-?} pinned=${DOCKER_VERSION}; the preflight failed/warned until both are pinned and Docker restarted.

This is a diagnostic state, not a claim of success. The stack was left up for inspection:
  make lab-status
  make lab-down
EOF
exit 1