# Docker Swarm Migration (obs-stack)

Status: **Complete.** Swarm is the only deployment mode. Compose mode has been removed.

## Summary

obs-stack migrated from Docker Compose to Docker Swarm as the sole deployment mode. All services are deployed via `docker stack deploy` using stack files in `infra/stack.dev.yml` and `infra/stack.prod.yml`.

## Key changes

- Removed `compose.yaml` and legacy deploy overlays.
- All services now have `deploy.resources.limits` (CPU + memory).
- Stateful and manager-pinned services (Postgres, WAL-G, Grafana, Loki, Prometheus, Redis, Nginx) use `node.role == manager`.
- Redash and every service under `apps/worker/redash` are pinned to `node.role == worker`. Redash is the only auxiliary service and runs on a separate machine (worker) from the manager runtime.
- Services without a placement constraint can run on any node: CloudBeaver and RedisInsight. CloudBeaver and RedisInsight keep local data volumes, so their data is node-local; use manager placement or external storage if cross-node persistence is required.
- Alloy and node-exporter run in `mode: global` on every node.
- Nginx uses Swarm DNS resolution for upstream load balancing.
- Prometheus uses DNS SD for multi-node service discovery.

## Operational commands

```bash
make init                                    # Initialize Swarm (once)
make up ENV=dev                              # Deploy dev stack
make config ENV=dev                          # Validate stack config
make ps ENV=dev                              # Show services
make down ENV=dev                            # Remove stack
make bootstrap ENV=dev                       # Redash DB init (first deploy only)
```
```