#!/usr/bin/env bash
# E1: clean teardown of the lab stack and lab-owned resources only.
# Never touches pre-existing project stacks/volumes (e.g. obs-stack_*).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

log "tearing down lab stack: $LAB_STACK"
if docker stack ls --format '{{.Name}}' | grep -qx "$LAB_STACK"; then
  docker stack rm "$LAB_STACK"
else
  warn "stack '$LAB_STACK' is not present; cleaning leftovers only"
fi

for _ in $(seq 1 60); do
  if ! docker stack ls --format '{{.Name}}' | grep -qx "$LAB_STACK"; then break; fi
  sleep 2
done

if docker stack ls --format '{{.Name}}' | grep -qx "$LAB_STACK"; then
  fail "stack $LAB_STACK is still present after 120s; inspect: docker stack ps $LAB_STACK --no-trunc"
fi

# Remove any orphaned lab containers/networks, then lab-owned volumes only.
LEFTOVER_CONTAINERS="$(lab_stack_containers || true)"
if [[ -n "$LEFTOVER_CONTAINERS" ]]; then
  warn "removing leftover lab containers: $(echo "$LEFTOVER_CONTAINERS" | tr '\n' ' ')"
  # shellcheck disable=SC2086
  docker rm -f $LEFTOVER_CONTAINERS >/dev/null 2>&1 || true
fi

NET="$(lab_stack_network || true)"
if [[ -n "$NET" ]]; then
  log "removing leftover lab network: $NET"
  docker network rm "$NET" >/dev/null 2>&1 || true
fi

if [[ "$LAB_KEEP_VOLUMES" == "1" ]]; then
  warn "LAB_KEEP_VOLUMES=1: preserving lab volumes (they are lab-owned: ${LAB_STACK}_*); nothing pre-existing is touched"
elif [[ "$LAB_CLEAN_VOLUMES" == "1" ]]; then
  LAB_VOLS="$(docker volume ls -q 2>/dev/null | grep -E "^${LAB_STACK}_" || true)"
  if [[ -n "$LAB_VOLS" ]]; then
    log "removing lab-owned volumes (safe: created by this lab, prefix ${LAB_STACK}_):"
    printf '  %s\n' $LAB_VOLS
    docker volume rm $LAB_VOLS >/dev/null 2>&1 || warn "some lab volumes could not be removed immediately (in use?); re-run 'make lab-down'"
  else
    ok "no lab-owned volumes to remove"
  fi
else
  warn "LAB_CLEAN_VOLUMES=0: preserving lab volumes (pre-existing project volumes are never touched)"
fi

if [[ "${LAB_KEEP_ENV:-0}" == "1" ]]; then
  warn "LAB_KEEP_ENV=1: preserving lab env $LAB_ENV_FILE"
else
  log "removing lab env (synthetic secrets): $LAB_ENV_FILE"
  rm -f "$LAB_ENV_FILE"
fi

LEFTOVER_CONTAINERS="$(lab_stack_containers || true)"
LEFTOVER_NETWORKS="$(docker network ls --format '{{.Name}}' 2>/dev/null | grep -E "^${LAB_STACK}_" || true)"
if [[ -n "$LEFTOVER_CONTAINERS$LEFTOVER_NETWORKS" ]]; then
  fail "lab leftovers remain: containers=[$LEFTOVER_CONTAINERS] networks=[$LEFTOVER_NETWORKS]"
fi

ok "lab teardown complete: stack/network/containers removed"
ok "pre-existing project stacks/volumes (e.g. obs-stack_*) were not inspected for deletion or removed"
echo "Downgrade/cleanup note: if you later reuse the same lab name with preserved volumes, run with LAB_REUSE_ENV=1 so the Redash/Postgres passwords still match."