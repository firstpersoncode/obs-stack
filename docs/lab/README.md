# E1 two-node lab (reproducible deploy, preflight, and teardown)

This is the E1 harness for the canonical obs-stack Docker Swarm stack. It deploys the same stack files and placement as production under a separate stack name (`obs-lab`). It does not change stack semantics and does not contain E2's bootstrap/nginx fixes.

## Topology and prerequisites

- Manager: `orbstack` (192.168.139.3), Docker 29.4.0.
- Worker: `obs-worker` (192.168.139.236), Docker 29.4.0 (pinned; the sandbox currently has 29.7.2).
- Swarm active; the worker joined with `--advertise-addr <worker-ip>`; the manager advertise IP is 192.168.139.3.
- The lab stack is `obs-lab`. The project stack `obs-stack` must be stopped (its 9 volumes are preserved) or a dedicated worker used. The lab publishes nginx on host port **8080** (the project stack owns 80); the service definition is otherwise canonical. This is the local-lab substitution.
- The worker needs **>=6GB available**: the Redash 2+2+1 services declare ~4.5GB of limits. The sandbox worker has 3.9GB total / ~2.8GB available; the clean preflight correctly fails before deploy.
- The lab env `.lab/obs-lab.env` is mode 600 with synthetic secrets; `make lab-down` removes it. `.lab/` is gitignored.

## Commands

- `make lab-preflight` — fail before deploy with a specific remediation. This is the clean acceptance gate (no overrides).
- `make lab-up` — preflight -> deploy through the canonical `make up` path -> bootstrap (two passes) -> wait/health/placement summary.
- `make lab-status`, `make lab-bootstrap`, `make lab-logs SERVICE=redash-server`.
- `make lab-down` — removes the lab stack/containers/networks, lab-owned `obs-lab_*` volumes, and the lab env. Never touches `obs-stack_*`.
- `make lab-pin DOCKER_VERSION=29.4.0` — install only; restart Docker on each node. The harness does not force-restart services.
- `make lab-fresh-env` — regenerate synthetic secrets.

## Preflight

Checks Docker parity; Swarm active; manager/worker advertise; TCP/UDP 2377/7946/4789; worker->manager 2377; manager->worker 7946/4789; ICMP; image pull; stale containers/networks/volumes; the chosen host port; worker disk/memory (6GB minimum); and the canonical stack render. Every failure prints a specific remediation hint. It never deletes volumes or force-removes nodes. `LAB_ALLOW_DOCKER_SKEW` and `LAB_ALLOW_LOW_MEMORY` are diagnostic overrides only; the clean run uses neither.

## Current sandbox result (not green)

The first diagnostic run (`LAB_ALLOW_DOCKER_SKEW=1 LAB_ALLOW_LOW_MEMORY=1`) deployed all 16 services. Placement:

- `redash-server` (0/2), `redash-worker` (2/2), `redash-scheduler` (1/1) on `obs-worker`.
- `redis`, `postgres`, `nginx`, `grafana`, `loki`, `prometheus` on `orbstack`.
- `cloudbeaver` and `redisinsight` on `obs-worker` (the canonical stack does not constrain those optional services).
- `alloy` and `node-exporter` are global (one per node). `docker node ls` shows manager + worker Ready/Active.

The bootstrap ran twice and printed `Bootstrap done`, but `alembic_version` rows = 0 and `redash-init` is 0/0. The Makefile bootstrap swallows errors (`|| true`) and uses a hardcoded DB URL (`Makefile:104-107`, `apps/worker/redash/dev/stack.yml:6,28,63,96`). E2 owns this fix.

`redash-server` is 0/2 with `non-zero exit (137): dockerexec: unhealthy container` and `tried to kill container ... did not receive an exit event`; gunicorn starts, then SIGTERM. `/redash/` is 502; `/health` is 200; `/grafana/` is 302; `/prometheus/` is 302. The nginx optional-upstream gap was not triggered in this run (nginx 1/1, redisinsight 1/1); E2 still owns the absent-RedisInsight simulation.

The worker has 3.9GB total / ~2.8GB available vs the stack's ~4.5GB limits. The clean second run (`LAB_FRESH_ENV=1`, no low-memory override) fails the preflight at the 6GB minimum and does not deploy. The harness now fails closed; the first run used the low-memory override and exposed the E2 gap.

## Teardown and restore

`make lab-down` verified: 0 lab stacks/containers/networks/volumes; 9 `obs-stack_*` volumes preserved. The project stack was stopped for the lab (not its volumes) and restored with `STACK_NAME=obs-stack make up`; the E2 gaps may keep the project redash-server down (as before the lab). The final `make lab-down` also removed the lab env.

## Supported-environment path

A worker with >=6GB available and Docker 29.4.0, the project stack stopped (or a dedicated worker), and the E2 bootstrap fix applied, then `make lab-up` with no overrides. The preflight should pass; the deploy/bootstrap/health should be green; then `make lab-down` and a second clean `make lab-up`. The lab uses the same stack files and placement as production; the only substitution is the nginx host port (8080) because the project stack owns 80.

## Evidence

- `preflight-baseline.txt` — preflight output (with diagnostic overrides).
- `lab-up-run1.log` — first deploy/bootstrap/health (E2 gap; the run used the two diagnostic overrides).
- `lab-up-second-clean.log` — clean second run: preflight blocks on the 6GB worker memory before deploy.
- `lab-down.log` — lab teardown (stack/containers/network/volumes removed).
- `failure-snapshot-20261206T103409Z.txt` — the earlier live failure snapshot (nginx/Redash/RedisInsight).

The E2 handoff is on `t_1ec512dd`; the E1 PR is the branch evidence.