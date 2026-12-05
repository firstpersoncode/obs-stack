# Docker Swarm Migration (obs-stack)

Status: **Complete.** Swarm is the only deployment mode. Compose mode has been removed.

## Summary

obs-stack migrated from Docker Compose to Docker Swarm as the sole deployment mode. All services are deployed via `docker stack deploy` using stack files in `deploy/dev/stack.yml` and `deploy/prod/stack.yml`.

## Key changes

- Removed `compose.yaml` and `deploy/{dev,prod}/compose.yaml` overlays.
- All services now have `deploy.resources.limits` (CPU + memory).
- Stateful services (Postgres, Redis) use placement constraints (`node.role == manager`).
- Stateless services (Redash, CloudBeaver, RedisInsight, client apps) can run on any node.
- Grafana, Nginx, Prometheus, Loki stay on the manager.
- Alloy runs in `mode: global` on every node.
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