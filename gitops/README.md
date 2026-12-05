# GitOps directory

This directory holds deployment manifests consumed by the GitOps pipeline.

- `stack.yml` — Docker Swarm stack definition (used by `docker stack deploy` in multi-machine mode).
  Single-machine mode uses `compose.yaml` + `deploy/<profile>/compose.yaml` via `make up`.

Changes under this directory trigger validation and deployment (see `.github/workflows/validate.yml` and `deploy.yml`).

## Single machine (default)
Deployed via Docker Compose:
```
make up ENV=prod ENV_FILE=/secure/obs-stack.env
```

## Multi-machine (Swarm, future)
Deployed via Docker Swarm from the manager node:
```
docker stack deploy -c gitops/stack.yml obs-stack
```
See ADR "obs-stack as PaaS" section 5 and child task t_34f72dcc (Swarm migration).