#!/usr/bin/env bash
# Shared helpers for the obs-stack two-node lab harness (E1).
# This file only orchestrates the canonical stack; it does not define a second
# deployment path. Every deploy goes through `make up` / `make bootstrap`.
set -euo pipefail

LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LAB_STACK="${LAB_STACK:-obs-lab}"
LAB_ENV="${LAB_ENV:-dev}"
LAB_WORKER="${LAB_WORKER:-obs-worker}"
LAB_BACKEND="${LAB_BACKEND:-auto}"
LAB_MANAGER="${LAB_MANAGER:-local}"
LAB_MANAGER_BACKEND="${LAB_MANAGER_BACKEND:-auto}"
DOCKER_VERSION="${DOCKER_VERSION:-29.4.0}"
LAB_ENV_FILE="${LAB_ENV_FILE:-$LAB_ROOT/.lab/$LAB_STACK.env}"
LAB_HEALTH_TIMEOUT="${LAB_HEALTH_TIMEOUT:-300}"
LAB_POLL="${LAB_POLL:-10}"
LAB_MIN_WORKER_AVAILABLE_MB="${LAB_MIN_WORKER_AVAILABLE_MB:-6144}"
LAB_ALLOW_DOCKER_SKEW="${LAB_ALLOW_DOCKER_SKEW:-0}"
LAB_SKIP_PREFLIGHT="${LAB_SKIP_PREFLIGHT:-0}"
LAB_CLEAN_VOLUMES="${LAB_CLEAN_VOLUMES:-1}"
LAB_KEEP_VOLUMES="${LAB_KEEP_VOLUMES:-0}"
LAB_ALLOW_LOW_MEMORY="${LAB_ALLOW_LOW_MEMORY:-0}"

log()  { printf '\033[1;34m[lab]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[ ok ]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
fail() { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

section() { printf '\n== %s ==\n' "$*"; }

# --- node execution ---------------------------------------------------------
# The manager is the Docker daemon the harness uses. By default that is the
# local machine (e.g. the OrbStack/Lima VM that owns the Docker context). For a
# remote manager, set LAB_MANAGER=ssh LAB_SSH=user@host.
lab_manager_backend() {
  if [[ "$LAB_MANAGER_BACKEND" != auto ]]; then echo "$LAB_MANAGER_BACKEND"; return; fi
  if docker context show 2>/dev/null | grep -q '^orbstack$' && have orbctl; then
    echo orbstack
  elif [[ "$LAB_MANAGER" != local ]]; then
    echo ssh
  else
    echo local
  fi
}

lab_manager_exec() {
  local cmd="$1" backend
  backend="$(lab_manager_backend)"
  case "$backend" in
    orbstack)
      local mgr="$LAB_MANAGER"
      [[ "$mgr" == "local" ]] && mgr="orbstack"
      orbctl run -m "$mgr" sh -c "$cmd"
      ;;
    lima)     limactl shell "${LAB_MANAGER:-default}" -- bash -lc "$cmd" ;;
    ssh)      ssh "$LAB_SSH" "bash -lc $(printf '%q' "$cmd")" ;;
    local)    bash -c "$cmd" ;;
    *) fail "unknown manager backend '$backend'" ;;
  esac
}

lab_detect_backend() {
  if [[ "$LAB_BACKEND" != auto ]]; then echo "$LAB_BACKEND"; return; fi
  if have orbctl && orbctl list 2>/dev/null | awk '{print $1}' | grep -qx "$LAB_WORKER"; then
    echo orbstack
  elif have limactl && limactl list --json 2>/dev/null | grep -q "\"$LAB_WORKER\""; then
    echo lima
  elif have ssh && [[ -n "${LAB_SSH:-}" ]]; then
    echo ssh
  else
    echo none
  fi
}

lab_backend() { [[ -z "${_LAB_BACKEND:-}" ]] && _LAB_BACKEND="$(lab_detect_backend)"; echo "$_LAB_BACKEND"; }

lab_node_exec() {
  local node="$1" cmd="$2"
  case "$node" in
    manager) lab_manager_exec "$cmd" ;;
    worker)
      case "$(lab_backend)" in
        orbstack) orbctl run -m "$LAB_WORKER" sh -c "$cmd" ;;
        lima)     limactl shell "$LAB_WORKER" -- bash -lc "$cmd" ;;
        ssh)      ssh "$LAB_SSH" "bash -lc $(printf '%q' "$cmd")" ;;
        *) fail "no worker backend (set LAB_BACKEND=orbstack|lima|ssh or LAB_SSH)" ;;
      esac
      ;;
    *) fail "unknown node '$node'" ;;
  esac
}

lab_worker_ip() {
  if [[ -n "${LAB_WORKER_IP:-}" ]]; then echo "$LAB_WORKER_IP"; return; fi
  case "$(lab_backend)" in
    orbstack) orbctl run -m "$LAB_WORKER" sh -c 'hostname -I | awk "{print \$1}"' ;;
    lima)     limactl shell "$LAB_WORKER" -- sh -c 'hostname -I | awk "{print \$1}"' ;;
    ssh)      ssh "$LAB_SSH" 'hostname -I' | awk '{print $1}' ;;
    *) fail "cannot determine worker IP without a worker backend" ;;
  esac
}

lab_manager_addr() {
  if [[ -n "${LAB_MANAGER_ADVERTISE_ADDR:-}" ]]; then echo "$LAB_MANAGER_ADVERTISE_ADDR"; return; fi
  docker info --format '{{.Swarm.NodeAddr}}' 2>/dev/null || true
}

lab_docker_version() {
  local node="$1"
  if [[ "$node" == manager ]]; then
    docker version --format '{{.Server.Version}}' 2>/dev/null || true
  else
    lab_node_exec worker "docker version --format '{{.Server.Version}}'" 2>/dev/null || true
  fi
}

# TCP connect check. Uses nc when available, otherwise python3.
lab_tcp_check() {
  local host="$1" port="$2" timeout="${3:-3}"
  if have nc; then
    timeout "$timeout" nc -z "$host" "$port" >/dev/null 2>&1
  elif have python3; then
    python3 - "$host" "$port" "$timeout" <<'PY'
import socket, sys
host, port, timeout = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
try:
    socket.create_connection((host, port), timeout).close()
except Exception:
    sys.exit(1)
PY
  else
    warn "neither nc nor python3 available for TCP check $host:$port"
    return 2
  fi
}

# UDP reachability probe. A UDP service need not reply; an ICMP port unreachable
# (ConnectionRefusedError) proves the port is closed. Timeout means "sent, no
# rejection" and is reported as such, not as a positive proof.
lab_udp_check() {
  local host="$1" port="$2" timeout="${3:-2}"
  if have nc; then
    local rc=0
    timeout "$timeout" nc -u -z "$host" "$port" >/dev/null 2>&1 || rc=$?
    if [[ "$rc" -eq 0 || "$rc" -eq 124 ]]; then
      if [[ "$rc" -eq 0 ]]; then echo "udp-open (no ICMP refusal)"; else echo "udp-sent-no-reply"; fi
      return 0
    fi
    return 1
  fi
  if ! have python3; then
    warn "neither nc nor python3 available for UDP check $host:$port"
    return 0
  fi
  python3 - "$host" "$port" "$timeout" <<'PY'
import socket, sys
host, port, timeout = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(timeout)
s.connect((host, port))
try:
    s.send(b'obs-stack-lab-udp-probe')
    try:
        s.recvfrom(1024)
        print('udp-response')
    except socket.timeout:
        print('udp-sent-no-reply')
except ConnectionRefusedError:
    sys.exit(1)
PY
}

lab_stack_exists() { docker stack ls --format '{{.Name}}' | grep -qx "$LAB_STACK"; }
lab_stack_containers() { docker ps -aq --filter "label=com.docker.stack.namespace=$LAB_STACK" 2>/dev/null || true; }
lab_stack_network() { docker network ls --format '{{.Name}}' | grep -qx "${LAB_STACK}_obs" && echo "${LAB_STACK}_obs" || true; }

# Remove leftover containers for this lab stack on a node. Swarm normally
# removes them with the stack, but dead tasks can survive `docker stack rm`
# and hold the lab overlay network open. Only containers labeled with this
# lab's stack namespace are ever touched.
lab_cleanup_node_containers() {
  local node="$1" ids
  [[ "$node" == worker && "$(lab_backend)" == none ]] && return 0
  ids="$(lab_node_exec "$node" "docker ps -aq --filter label=com.docker.stack.namespace=$LAB_STACK" 2>/dev/null | tr '\n' ' ' || true)"
  ids="${ids# }"; ids="${ids% }"
  [[ -z "$ids" ]] && return 0
  log "removing leftover lab containers on $node: $(printf '%s' "$ids" | tr '\n' ' ')"
  # shellcheck disable=SC2086
  if ! lab_node_exec "$node" "docker rm -f $ids" >/tmp/obs-lab-cleanup.$$ 2>&1; then
    warn "could not remove all leftover lab containers on $node:"
    cat /tmp/obs-lab-cleanup.$$ >&2 || true
    rm -f /tmp/obs-lab-cleanup.$$
  else
    rm -f /tmp/obs-lab-cleanup.$$
  fi
}

# Print a compact, copy-pasteable summary of the lab.
lab_print_summary() {
  local health_url="${1:-}"
  section "lab summary"
  echo "stack:        $LAB_STACK"
  echo "env file:     $LAB_ENV_FILE"
  echo "branch:       $(git -C "$LAB_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
  echo "commit:       $(git -C "$LAB_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "manager:      $(docker info --format '{{.Swarm.NodeAddr}}  docker {{.ServerVersion}}' 2>/dev/null || echo unknown)"
  echo "worker:       $(lab_node_exec worker 'hostname 2>/dev/null; docker version --format "docker {{.Server.Version}}"' 2>/dev/null | tr '\n' ' ' || echo unknown)"
  echo "nodes:"; docker node ls 2>/dev/null || true
  echo "services:"; docker stack services "$LAB_STACK" 2>/dev/null || true
  if [[ -n "$health_url" ]]; then
    echo "health url:   $health_url"
    for path in /health /redash/ /grafana/ /prometheus/; do
      printf '  %-14s ' "$path"
      curl -sS -o /dev/null -m 5 -w '%{http_code}\n' "${health_url}${path}" 2>/dev/null || echo 'FAIL'
    done
  fi
}