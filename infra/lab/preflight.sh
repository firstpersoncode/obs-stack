#!/usr/bin/env bash
# E1 preflight: fail before deploy when the two-node lab is not safe to start.
# Every failure prints a specific remediation hint. This script never deletes
# volumes, force-removes nodes, or restarts services.
set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# Collect all failures instead of exiting on the first one; lib.sh enables -e.
set +e
LAB_HTTP_PORT="${LAB_HTTP_PORT:-80}"

FAILS=0
WARNS=0
pass() { ok "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; WARNS=$((WARNS + 1)); }
bad()  { printf '\033[1;31m[fail]\033[0m %s\n' "$*" >&2; FAILS=$((FAILS + 1)); }
note() { printf '       %s\n' "$*"; }

section "E1 preflight: stack=$LAB_STACK env=$LAB_ENV worker=$LAB_WORKER"

# ---------------------------------------------------------------- tools/repo
section "repository and tools"
for t in docker curl; do
  if have "$t"; then pass "tool $t"; else bad "missing required tool: $t"; exit 1; fi
done
if have git; then
  BRANCH="$(git -C "$LAB_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
  SHA="$(git -C "$LAB_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  DIRTY="$(git -C "$LAB_ROOT" status --porcelain 2>/dev/null || true)"
  pass "repo $LAB_ROOT branch=$BRANCH sha=$SHA"
  if [[ -n "$DIRTY" && "${LAB_ALLOW_DIRTY:-0}" != "1" ]]; then
    bad "working tree has uncommitted changes; commit or stash them (or set LAB_ALLOW_DIRTY=1 for a diagnostic run)"
    note "dirty files: $(printf '%s' "$DIRTY" | head -5 | tr '\n' ' ')"
  else
    pass "working tree clean${DIRTY:+ (LAB_ALLOW_DIRTY=1 override)}"
  fi
else
  bad "git is required to record the lab commit"
fi

# ---------------------------------------------------------------- docker skew
section "Docker engine parity (pinned: ${DOCKER_VERSION})"
MANAGER_VER="$(lab_docker_version manager)"
WORKER_VER="$(lab_docker_version worker)"
if [[ -z "$MANAGER_VER" ]]; then
  bad "manager Docker daemon is not reachable (docker version failed)"
else
  pass "manager Docker $MANAGER_VER"
fi
if [[ -z "$WORKER_VER" ]]; then
  bad "worker Docker daemon is not reachable (set LAB_BACKEND/LAB_SSH or check the worker)"
else
  pass "worker Docker $WORKER_VER"
fi
if [[ -n "$MANAGER_VER" && -n "$WORKER_VER" ]]; then
  if [[ "$MANAGER_VER" != "$DOCKER_VERSION" || "$WORKER_VER" != "$DOCKER_VERSION" ]]; then
    if [[ "${LAB_ALLOW_DOCKER_SKEW:-0}" == "1" ]]; then
      warn "Docker skew present (manager=$MANAGER_VER worker=$WORKER_VER, pinned=$DOCKER_VERSION); LAB_ALLOW_DOCKER_SKEW=1 allows a diagnostic deploy"
    else
      bad "Docker version mismatch: manager=$MANAGER_VER worker=$WORKER_VER, pinned=$DOCKER_VERSION"
      note "Remediation: pin both nodes, then restart Docker on both (operator-approved; the harness does not force-restart services)."
      note "  make lab-pin DOCKER_VERSION=$DOCKER_VERSION"
      note "  # after the package install, on each node: sudo systemctl restart docker"
      note "Upgrade path: choose one version available in both package repositories, install the same exact version on both nodes, restart Docker, then re-run this preflight."
      note "Do not mix versions and assume the old behavior; the supported lab contract is one pinned engine version."
    fi
  else
    pass "both nodes match pinned Docker $DOCKER_VERSION"
  fi
fi

# ---------------------------------------------------------------- swarm state
section "Swarm manager and worker membership"
SWARM_STATE="$(docker info --format '{{.Swarm.LocalNodeState}}' 2>/dev/null || echo unknown)"
if [[ "$SWARM_STATE" != "active" ]]; then
  bad "manager Swarm is '$SWARM_STATE'; initialize it first"
  note "  docker swarm init --advertise-addr <reachable-manager-ip>"
else
  pass "manager Swarm active (control available: $(docker info --format '{{.Swarm.ControlAvailable}}'))"
fi
MANAGER_ADDR="$(lab_manager_addr)"
WORKER_IP="${LAB_WORKER_IP:-$(lab_worker_ip 2>/dev/null || true)}"
if [[ -z "$MANAGER_ADDR" ]]; then
  bad "could not determine the manager advertise address"
else
  pass "manager advertise address: $MANAGER_ADDR"
  if [[ "$MANAGER_ADDR" == "127.0.0.1" || "$MANAGER_ADDR" == "::1" ]]; then
    bad "manager advertise address is loopback ($MANAGER_ADDR); a worker cannot manage it"
    note "  Re-initialize/join with the manager's reachable private IP, e.g. docker swarm init --advertise-addr <manager-ip>"
  fi
fi
if [[ -n "${LAB_MANAGER_ADVERTISE_ADDR:-}" && -n "$MANAGER_ADDR" && "$LAB_MANAGER_ADVERTISE_ADDR" != "$MANAGER_ADDR" ]]; then
  bad "LAB_MANAGER_ADVERTISE_ADDR=$LAB_MANAGER_ADVERTISE_ADDR does not match the active Swarm address $MANAGER_ADDR"
  note "  Use the active address or re-create the lab Swarm with the intended advertise address."
fi

NODE_ID="$(docker node ls --filter "name=${LAB_WORKER}" --format '{{.ID}}' 2>/dev/null | head -1 || true)"
if [[ -z "$NODE_ID" ]]; then
  bad "worker '$LAB_WORKER' is not a member of this Swarm"
  note "  Join hint (safe, non-destructive):"
  note "    TOKEN=\$(docker swarm join-token -q worker)"
  note "    on the worker: docker swarm join --token \"\$TOKEN\" --advertise-addr <worker-ip> $MANAGER_ADDR:2377"
else
  NODE_STATE="$(docker node inspect "$NODE_ID" --format '{{.Status.State}}' 2>/dev/null || echo unknown)"
  NODE_AVAIL="$(docker node ls --filter "id=$NODE_ID" --format '{{.Availability}}' 2>/dev/null || echo unknown)"
  NODE_ENG="$(docker node inspect "$NODE_ID" --format '{{.Description.Engine.EngineVersion}}' 2>/dev/null || echo unknown)"
  pass "worker $LAB_WORKER present (state=$NODE_STATE availability=$NODE_AVAIL engine=$NODE_ENG)"
  if ! printf '%s' "$NODE_STATE" | grep -qix ready || ! printf '%s' "$NODE_AVAIL" | grep -qix active; then
    bad "worker $LAB_WORKER is state=$NODE_STATE availability=$NODE_AVAIL"
    note "  Inspect: docker node inspect $NODE_ID --format '{{json .Status}}'"
    note "  If it is a stale/mis-joined entry, drain/leave/rejoin it deliberately; do not force-remove a healthy node."
  fi
  WORKER_ADDR="$(docker node inspect "$NODE_ID" --format '{{.Status.Addr}}' 2>/dev/null || echo unknown)"
  WORKER_SWARM_ADDR="$(lab_node_exec worker 'docker info --format {{.Swarm.NodeAddr}}' 2>/dev/null | tr -d '"' || true)"
  if [[ "$WORKER_ADDR" == "127.0.0.1" || "$WORKER_ADDR" == "::1" ]]; then
    if [[ -n "$WORKER_SWARM_ADDR" && "$WORKER_SWARM_ADDR" == "$WORKER_IP" ]]; then
      warn "manager node record Status.Addr=$WORKER_ADDR is loopback, but the worker's Swarm.NodeAddr=$WORKER_SWARM_ADDR and cross-node checks pass; this looks like a stale manager display. Rejoin with --advertise-addr $WORKER_IP to clear it (do not force-remove)."
    else
      bad "worker Swarm.NodeAddr=${WORKER_SWARM_ADDR:-unknown} is not routable (expected $WORKER_IP); the manager cannot use loopback"
      note "  Remediation: rejoin the worker with the real advertise address:"
      note "    docker node update --availability drain $LAB_WORKER"
      note "    on the worker: docker swarm leave   # then, if needed, remove the stale entry without --force"
      note "    on the worker: docker swarm join --token <worker-token> --advertise-addr $WORKER_IP $MANAGER_ADDR:2377"
      note "  Do not force-remove the node VM or delete its volumes."
    fi
  elif [[ -n "$WORKER_SWARM_ADDR" && "$WORKER_SWARM_ADDR" != "$WORKER_IP" ]]; then
    warn "worker Swarm.NodeAddr=$WORKER_SWARM_ADDR differs from LAB_WORKER_IP=$WORKER_IP; verify the intended address"
  fi
  if [[ -n "${LAB_WORKER_IP:-}" && "$WORKER_ADDR" != "$LAB_WORKER_IP" ]]; then
    warn "worker node address $WORKER_ADDR != LAB_WORKER_IP=$LAB_WORKER_IP; verify the intended address"
  fi
fi

# ---------------------------------------------------------------- ports/routes
section "Swarm ports and cross-node reachability"
WORKER_IP="${LAB_WORKER_IP:-$(lab_worker_ip 2>/dev/null || true)}"
if [[ -z "$WORKER_IP" ]]; then
  warn "could not determine the worker IP; skipping cross-node probes"
else
  pass "worker IP: $WORKER_IP"
  if lab_tcp_check "$MANAGER_ADDR" 2377 3; then
    pass "worker -> manager 2377/tcp"
  else
    bad "worker -> manager 2377/tcp failed (the worker cannot manage the Swarm)"
    note "  Check the manager advertise address, firewall, and that the worker joined with --advertise-addr <worker-ip>."
  fi
  if lab_tcp_check "$WORKER_IP" 7946 3; then
    pass "manager -> worker 7946/tcp"
  else
    bad "manager -> worker 7946/tcp failed"
  fi
  if lab_udp_check "$WORKER_IP" 7946 2 >/tmp/obs-lab-udp-7946.$$ 2>&1; then
    pass "manager -> worker 7946/udp ($(cat /tmp/obs-lab-udp-7946.$$))"
  else
    bad "manager -> worker 7946/udp unreachable (ICMP port unreachable)"
  fi
  rm -f /tmp/obs-lab-udp-7946.$$
  if lab_udp_check "$WORKER_IP" 4789 2 >/tmp/obs-lab-udp-4789.$$ 2>&1; then
    pass "manager -> worker 4789/udp ($(cat /tmp/obs-lab-udp-4789.$$; rm -f /tmp/obs-lab-udp-4789.$$))"
  else
    bad "manager -> worker 4789/udp unreachable (ICMP port unreachable)"
  fi
  # The manager API port on a worker is not required for task orchestration,
  # but a loopback/closed manager port on the node record is a red flag.
  if lab_tcp_check "$WORKER_IP" 2377 2; then
    pass "manager -> worker 2377/tcp (worker listens on the manager API port)"
  else
    warn "manager -> worker 2377/tcp closed (normal for many worker configs; 7946/4789 are the data-plane ports)"
  fi
  if ping -c 1 -W 1 "$MANAGER_ADDR" >/dev/null 2>&1; then
    pass "ICMP worker -> manager works"
  else
    warn "ICMP worker -> manager failed (may be blocked; TCP 2377 is the real check)"
  fi
fi

# ---------------------------------------------------------------- image pull
section "image pull"
if docker pull -q alpine >/dev/null 2>&1; then
  pass "manager can pull alpine (port check image)"
else
  warn "manager cannot pull alpine; the manager port check will be skipped"
fi
if docker pull -q nginx:1.27-alpine >/dev/null 2>&1; then
  pass "manager can pull nginx:1.27-alpine"
else
  bad "manager cannot pull nginx:1.27-alpine (registry/proxy/disk?)"
fi
if lab_node_exec worker "docker pull -q nginx:1.27-alpine" >/dev/null 2>&1; then
  pass "worker can pull nginx:1.27-alpine"
else
  bad "worker cannot pull nginx:1.27-alpine (worker backend/registry/proxy/disk?)"
fi

# ---------------------------------------------------------------- stale state
section "stale state and resources"
if lab_stack_exists; then
  bad "stack '$LAB_STACK' already exists; run 'make lab-down' first (or use LAB_REUSE=1 for an in-place redeploy)"
  note "  This guard prevents mixing a clean lab with a previous failed run."
fi
if [[ -n "$(lab_stack_containers)" ]]; then
  bad "stale lab containers exist for namespace $LAB_STACK; run 'make lab-down'"
fi
if [[ -n "$(lab_stack_network)" ]]; then
  bad "stale lab network $(lab_stack_network) exists; run 'make lab-down'"
fi
PORT_CHECK_OUT="$(timeout 20 docker run --rm --network host alpine netstat -ltn 2>/dev/null || true)"
if [[ -z "$PORT_CHECK_OUT" ]]; then
  warn "could not run the manager port check (docker run failed/timeout); verify port ${LAB_HTTP_PORT} manually"
elif printf '%s\n' "$PORT_CHECK_OUT" | grep -qE ":${LAB_HTTP_PORT}[[:space:]]"; then
  bad "port ${LAB_HTTP_PORT} is already in use on the manager; the dev gateway publishes it"
  note "  Identify the owner: docker run --rm --network host alpine netstat -ltnp | grep ':${LAB_HTTP_PORT}'"
  note "  Stop the conflicting test service; do not delete project volumes."
  note "  The existing project stack owns 80; the lab defaults to 8080. Use LAB_HTTP_PORT=80 only if 80 is free."
else
  pass "port ${LAB_HTTP_PORT} is free on the manager"
fi
if [[ -n "$WORKER_IP" ]]; then
  WORKER_DISK_KB="$(lab_node_exec worker 'df -Pm /' 2>/dev/null | awk 'NR==2{print $4}' || true)"
  if [[ -n "$WORKER_DISK_KB" && "$WORKER_DISK_KB" -ge 10240 ]]; then pass "worker disk free: ${WORKER_DISK_KB}MB"; else warn "worker disk free: ${WORKER_DISK_KB:-?}MB (<10GB; stack images need space)"; fi
  WORKER_AVAIL_MB="$(lab_node_exec worker 'free -m' 2>/dev/null | awk '/^Mem:/{print $7}' || true)"
  if [[ -n "$WORKER_AVAIL_MB" && "$WORKER_AVAIL_MB" -ge "$LAB_MIN_WORKER_AVAILABLE_MB" ]]; then
    pass "worker available memory: ${WORKER_AVAIL_MB}MB (target >= ${LAB_MIN_WORKER_AVAILABLE_MB}MB)"
  elif [[ "${LAB_ALLOW_LOW_MEMORY:-0}" == "1" ]]; then
    warn "worker available memory: ${WORKER_AVAIL_MB:-?}MB (low; LAB_ALLOW_LOW_MEMORY=1 override)"
  else
    bad "worker available memory: ${WORKER_AVAIL_MB:-?}MB (< ${LAB_MIN_WORKER_AVAILABLE_MB}MB); the Redash 2+2+1 stack declares ~4.5GB of limits and needs the 6GB lab minimum with headroom"
    note "  Remediation: use a worker with more RAM, or reduce Redash replicas only as an explicitly approved lab override (this changes stack semantics; do not do it silently)."
  fi
fi

# ---------------------------------------------------------------- render check
section "canonical stack render"
if [[ -f "$LAB_ENV_FILE" ]]; then
  if STACK_NAME="$LAB_STACK" make -C "$LAB_ROOT" config ENV="$LAB_ENV" ENV_FILE="$LAB_ENV_FILE" >/tmp/obs-lab-rendered.$$ 2>/tmp/obs-lab-render.err; then
    if [[ -s /tmp/obs-lab-rendered.$$ ]]; then pass "docker stack config renders ${LAB_STACK} ($LAB_ENV)"; else bad "rendered stack is empty"; fi
  else
    bad "docker stack config failed; see the error below"
    sed -n '1,40p' /tmp/obs-lab-render.err >&2 || true
  fi
  rm -f /tmp/obs-lab-rendered.$$ /tmp/obs-lab-render.err
else
  warn "lab env file not found: $LAB_ENV_FILE (make lab-up generates it before preflight)"
fi

# ---------------------------------------------------------------- result
section "preflight result"
if (( FAILS > 0 )); then
  printf '\033[1;31mPREFLIGHT FAILED: %d error(s), %d warning(s).\033[0m\n' "$FAILS" "$WARNS" >&2
  printf 'No deploy was attempted. Fix the errors above, then run: make lab-up\n' >&2
  exit 1
fi
printf '\033[1;32mPREFLIGHT PASSED: %d error(s), %d warning(s).\033[0m\n' "$FAILS" "$WARNS"