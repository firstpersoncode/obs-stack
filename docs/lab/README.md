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

## Final E1 verification and teardown (2026-12-06)

The live canonical stack was exercised with `obs-stack` (16 services) after the prior attempt restored it. Placement was correct: `redash-server`/`redash-worker`/`redash-scheduler` on `obs-worker`; `postgres`/`redis`/`nginx`/`grafana`/`prometheus`/`loki`/`cloudbeaver`/`wal-g` on `orbstack`; `alloy`/`node-exporter` global. The stack was not green, and the failures classify as:

- nginx crash-loop `[emerg] host not found in upstream "grafana:3000"` because Grafana was 0/1; nginx resolves all static upstreams at config load. E2.
- Grafana failed with `lookup postgres on 127.0.0.11:53: no such host` on a task that was on the same overlay network as Postgres; classify/confirm separately if reproducible.
- RedisInsight 0/1 with `non-zero exit (137): dockerexec: unhealthy container` and zombie-stop errors; `redash-server` 0/2 starts gunicorn, gets SIGTERM after ~2 min, and Swarm reports "did not receive an exit event". E2 signal/init.
- The live project stack had 1 `alembic_version` row (manually bootstrapped); the clean-DB lab path still leaves 0 because the Makefile bootstrap hardcodes the URL and swallows errors. E2.
- Docker 29.4.0/29.7.2 skew and worker 3976 MB total / ~798 MB available vs the 6 GB preflight minimum. The clean preflight correctly failed before deploy; a diagnostic run with overrides deployed all 16 services but could not be green.

Teardown (`LAB_STACK=obs-stack LAB_CLEAN_VOLUMES=0 make lab-down`):

- 0 stacks and 0 `obs-stack` containers on either node after cleanup; 9 `obs-stack_*` project volumes preserved intentionally.
- 9 orphaned `obs-test_*` lab volumes (labelled `com.docker.stack.namespace=obs-test`, created 2026-12-05, 0 container users) were removed via `LAB_STACK=obs-test LAB_CLEAN_VOLUMES=1 make lab-down`; 0 `obs-test_*` volumes remain.
- One stale overlay network `obs-stack_obs` remains. `docker network rm obs-stack_obs` returns `Error response from daemon: network ns5pz06n6qq42tzsdx0rzeb6w not found`, while `docker network ls` still lists `ns5pz06n6qq4 obs-stack_obs overlay swarm`. The network has no containers (only Swarm's synthetic `lb-obs-stack_obs` endpoint), so it is an empty phantom, but the daemon cannot remove it by ID. This is a Docker/OrbStack overlay-network removal inconsistency after the stack rm, not a remaining stack/container. The harness now prints the exact error instead of hiding it; the task is blocked on this daemon-level cleanup until the operator approves a Docker/OrbStack daemon restart or another safe removal path.
- Harness fix in this commit: `infra/lab/lib.sh` adds `lab_cleanup_node_containers()` (worker dead-task cleanup, IDs normalized to spaces); `infra/lab/down.sh` calls it before removing the overlay network, reports the exact network-removal error, and includes worker containers in the final leftover check.

## Teardown and restore

`make lab-down` verified: 0 lab stacks and 0 lab containers; 9 `obs-stack_*` volumes preserved. In the final run one empty phantom `obs-stack_obs` overlay network remains because the Docker/OrbStack daemon returns `network ... not found` on removal (see the final verification section); the project stack was stopped for the lab (not its volumes) and restored with `STACK_NAME=obs-stack make up`; the E2 gaps may keep the project redash-server down (as before the lab). The final `make lab-down` also removes the lab env.

## Supported-environment path

A worker with >=6GB available and Docker 29.4.0, the project stack stopped (or a dedicated worker), and the E2 bootstrap fix applied, then `make lab-up` with no overrides. The preflight should pass; the deploy/bootstrap/health should be green; then `make lab-down` and a second clean `make lab-up`. The lab uses the same stack files and placement as production; the only substitution is the nginx host port (8080) because the project stack owns 80.

## Evidence

- `preflight-baseline.txt` — preflight output (with diagnostic overrides).
- `lab-up-run1.log` — first deploy/bootstrap/health (E2 gap; the run used the two diagnostic overrides).
- `lab-up-second-clean.log` — clean second run: preflight blocks on the 6GB worker memory before deploy.
- `lab-down.log` — lab teardown (stack/containers/network/volumes removed).
- `final-live-teardown-20261206T1310Z.txt` — live pre-teardown capture (placement, failing tasks, nginx/redash logs, alembic count), exact post-cleanup `docker ps -a` / `docker stack ls` / `docker network ls` / `docker volume ls`, the stuck `obs-stack_obs` removal error, and the E2 handoff.
- `failure-snapshot-20261206T103409Z.txt` — the earlier live failure snapshot (nginx/Redash/RedisInsight).

The E2 handoff is on `t_1ec512dd`; the E1 PR is the branch evidence.