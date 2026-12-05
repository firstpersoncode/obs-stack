# Docker Swarm migration (obs-stack)

Status: implemented (MVP, single-node Swarm validated locally).  
Design: Notion "Design: Docker Swarm Migration from Compose" (Kanban `t_34f72dcc`).  
Implementation: Kanban `t_8208300a`.

## What changed

- **Compose mode unchanged** (default): `make up` / `make up ENV=prod ...` still use `compose.yaml` + `deploy/{dev,prod}/compose.yaml`.
- **Swarm mode added** (opt-in): `deploy/swarm/stack.yml` + `deploy/swarm/nginx.conf` + `apps/observer/prometheus/prometheus.swarm.yml`.
- **Makefile** gained `swarm-init`, `swarm-config`, `swarm-up`, `swarm-bootstrap`, `swarm-ps`, `swarm-logs`, `swarm-down`.

## Key Swarm adaptations

| Area | Compose | Swarm |
|---|---|---|
| Names | `container_name` set | no `container_name` (Swarm task names) |
| Network | bridge `obs` | overlay `obs` (attachable) |
| Config delivery | bind mounts | Swarm `configs` for nginx/prometheus/loki/alloy; bind mounts only for manager-pinned stateful assets (`STACK_ROOT`) |
| Startup ordering | `depends_on` conditions | ignored by Swarm; healthchecks + restart + `make swarm-bootstrap` for Redash DB init |
| Replicas | single containers | stateless services scalable (`redash-server`, `redash-worker` = 2); stateful singletons pinned to manager |
| Placement | implicit single host | `node.role == manager` for statefuls; `mode: global` for `node-exporter` + `alloy` |
| Updates | `docker compose up -d` | `docker stack deploy --prune` + `update_config` (`start-first`, rollback on failure) |
| Prometheus targets | static `node-exporter:9100` | `dns_sd_configs` `tasks.node-exporter` (one target per node) |
| Nginx upstreams | static service DNS | service DNS via Swarm embedded DNS + `resolve` + `proxy_next_upstream` (VIP load-balances replicas) |
| Ingress | host port bind | `mode: host` publish on manager (80) for predictable single entrypoint |

## Migration steps (Compose -> Swarm)

### 0) Prereqs / safety
- Back up Postgres (WAL-G backup + verify). Do **not** run destructive down with `-v`.
- Ensure Docker Engine with Swarm support on manager. Workers must run same Docker major/minor where possible.
- Pick an absolute repo path on manager for `STACK_ROOT` (default: repo root). For multi-node MVP, the same path must exist on nodes that run bind-mounted services (statefuls are manager-pinned).

### 1) Initialize Swarm (manager)
```bash
docker swarm init --advertise-addr <MANAGER_IP>
# for workers:
docker swarm join-token worker
```

### 2) Render/validate stack
```bash
cp .env.example .env   # or use secure env file
make swarm-config ENV_FILE=.env
```

### 3) Deploy
```bash
make swarm-up ENV_FILE=.env
make swarm-bootstrap ENV_FILE=.env   # first deploy only; idempotent
make swarm-ps
```

### 4) Verify
```bash
curl -sf http://<manager>/health
docker stack services obs-stack
docker service logs -f --tail=100 obs-stack_nginx
```

### 5) Rolling update (zero-downtime for stateless)
```bash
# example: update redash-server image tag in deploy/swarm/stack.yml, then:
make swarm-up ENV_FILE=.env
# or force a rolling restart:
docker service update --force obs-stack_redash-server
```
`redash-server` / `nginx` use `update_config.order: start-first` + `failure_action: rollback`.

### 6) Rollback
```bash
docker service rollback obs-stack_redash-server   # per-service
# or revert config + redeploy:
make swarm-up ENV_FILE=.env
```
Compose rollback remains available: `make swarm-down && make up`.

## Multi-machine notes

- **Single-node Swarm works now** (manager only) — validated locally with `docker stack deploy`.
- **Workers**: join with the token, then scale/move stateless services by relaxing placement constraints. Stateful services remain manager-pinned (local named volumes).
- **Service discovery**: Swarm overlay DNS resolves service names (`postgres`, `redis`, `grafana`, `redash-server`) to VIPs; no nginx upstream IP pinning. `dns_sd_configs` discovers per-task node-exporters.
- **Ports**: only nginx publishes 80 (host mode) on manager. Do not publish internal service ports on workers.
- **Bind mounts**: manager-pinned services use `${STACK_ROOT}` bind mounts; for true multi-node portability move those to Swarm configs/secrets or bake into images.

## Open questions resolved (per design §13)

- **O1 (DRY stack files):** kept separate Swarm stack (`deploy/swarm/stack.yml`) + CI `docker stack config` render check. Service names match Compose; future improvement can generate from a single source.
- **O2 (ingress mode):** `mode: host` on manager for predictable ingress (recommended for prod). Swarm routing mesh not used for the public gateway.
- **O3 (secrets):** env interpolation for MVP/dev parity; Docker secrets recommended for real prod (follow-up).

## Validation performed (local)

- `docker stack config -c deploy/swarm/stack.yml` renders cleanly (with `STACK_ROOT` set).
- `docker stack deploy` on a single-node Swarm succeeded (services created; nginx/prometheus/loki/redis/postgres/node-exporter/alloy/wal-g-backup reached running).
- Swarm gateway health endpoint responded: `{"status":"ok","service":"obs-stack-gateway","mode":"swarm"}`.
- Overlay DNS/service discovery confirmed from inside nginx task (`getent hosts redis`, `getent hosts redash-server` resolved on overlay network).
- Rolling update config verified on `redash-server` (`start-first`, `parallelism=1`, `failure_action=rollback`, `monitor=30s`). `docker service update --force` performed a rolling task replacement.
- Compose-mode files were not removed; `make up` remains the default path.

## Known limitations / follow-ups

- Redash bootstrap is a separate step (`make swarm-bootstrap`) because Swarm ignores `depends_on`.
- Bind-mounted app configs/provisioning require `STACK_ROOT` on the manager (and same path on any node running those tasks).
- Prometheus rules are bind-mounted from repo; consider baking into image or Swarm config for multi-node.
- Real multi-node end-to-end test requires a second node/VM (not available in this single-machine run). Single-node Swarm validates the stack contract.
- Prod TLS/auth Swarm overlay (secrets, cert mounts, host-mode 443) should be added as `deploy/swarm/stack.prod.yml` when deploying to real prod.
