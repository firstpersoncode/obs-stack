#!/usr/bin/env bash
# E1: print the live lab state: nodes, placement, tasks, health, and the E2 gap list.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

section "lab status: stack=$LAB_STACK env=$LAB_ENV worker=$LAB_WORKER"
echo "env file: $LAB_ENV_FILE"
echo "branch:   $(git -C "$LAB_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown) @ $(git -C "$LAB_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
echo
echo "--- docker node ls"; docker node ls 2>/dev/null || true
echo
echo "--- stack services"; docker stack services "$LAB_STACK" 2>/dev/null || true
echo
echo "--- current tasks / placement"
docker stack ps "$LAB_STACK" --no-trunc --format '{{.Name}} | {{.Node}} | {{.CurrentState}} | {{.Error}}' 2>/dev/null | grep -v ' Shutdown ' | head -80 || true
echo
echo "--- endpoints"
if docker stack ls --format '{{.Name}}' | grep -qx "$LAB_STACK"; then
  MGR_ADDR="$(lab_manager_addr)"
  if [[ -n "$LAB_HEALTH_URL" ]]; then
    HEALTH_URL="$LAB_HEALTH_URL"
  elif [[ "${LAB_HTTP_PORT:-80}" == "80" ]]; then
    HEALTH_URL="http://${MGR_ADDR}"
  else
    HEALTH_URL="http://${MGR_ADDR}:${LAB_HTTP_PORT}"
  fi
  echo "health url: $HEALTH_URL"
  for path in /health /redash/ /grafana/ /prometheus/; do
    printf '  %-14s ' "$path"
    curl -sS -o /dev/null -m 5 -w '%{http_code}\n' "${HEALTH_URL}${path}" 2>/dev/null || echo 'FAIL'
  done
  if lab_stack_network >/dev/null 2>&1; then
    NET="$(lab_stack_network)"
    if docker run --rm --network "$NET" redis:7-alpine redis-cli -h redis ping 2>/dev/null | grep -q PONG; then
      echo "  manager -> redis: PONG"
    else
      echo "  manager -> redis: FAIL"
    fi
  fi
else
  echo "stack $LAB_STACK is not deployed"
fi
echo
echo "--- E2-owned gaps (not fixed by E1)"
cat <<'EOF'
  1. Redash bootstrap: hardcoded/separate DB URL in apps/worker/redash/dev/stack.yml:6,28,66,96 and Makefile:94-106; no single idempotent deploy+bootstrap path.
  2. nginx optional upstream: apps/manager/nginx/dev/nginx.conf:14-33 resolves static upstreams at config load; core routes can fail when RedisInsight/Grafana is not ready.
  3. Signal/init: Redash/CloudBeaver/Alloy stop errors ("zombie ... --init", "did not receive an exit event") need an init/signal contract.
  4. RedisInsight: apps/manager/redis/dev/stack.yml:38-44 healthcheck/startup contract.
  5. Docker skew: preflight requires the same pinned version on both nodes and a Docker restart after pinning.
EOF