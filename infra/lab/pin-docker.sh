#!/usr/bin/env bash
# E1: install the pinned Docker engine version on both nodes. This script does
# NOT restart Docker or force-remove nodes; the restart is an operator-approved
# action so the daemon can be validated without hidden disruption.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

: "${DOCKER_VERSION:=29.4.0}"
log "pinning Docker engine to ${DOCKER_VERSION} on manager and worker (install only; restart is separate)"

install_on_manager() {
  local ver="$1"
  local current
  current="$(lab_docker_version manager)"
  if [[ "$current" == "$ver" ]]; then
    ok "manager already on Docker $ver"
    return 0
  fi
  warn "manager is on Docker ${current:-unknown}, not $ver; the harness cannot install packages inside the OrbStack Docker VM"
  note "  Install docker-ce=${ver} / docker-ce-cli=${ver} on the manager VM, then restart Docker there and re-run."
  return 1
}

install_on_worker() {
  local ver="$1"
  if [[ "$(lab_docker_version worker)" == "$ver" ]]; then
    ok "worker already on Docker $ver"
    return 0
  fi
  log "installing Docker $ver on worker"
  lab_node_exec worker "sudo apt-get update -qq && sudo apt-get install -y --allow-downgrades docker-ce=${ver} docker-ce-cli=${ver}"
}

RC=0
install_on_manager "$DOCKER_VERSION" || RC=1
install_on_worker "$DOCKER_VERSION" || RC=1

cat <<EOF

Install step finished. The running daemons still execute the old binary until restarted.
Restart Docker on each node (operator-approved; this does not delete volumes or nodes):
  # on the manager node
  sudo systemctl restart docker
  # on the worker node
  sudo systemctl restart docker
Then verify parity and re-run:
  docker version --format '{{.Server.Version}}'
  make lab-preflight
EOF
if [[ $RC -ne 0 ]]; then
  fail "Docker pin install failed on at least one node; see the output above"
fi