# Rollback procedure — obs-stack

Configuration is the source of truth in Git. Rollback means restoring a known-good
configuration commit and re-deploying. There is no in-place mutation of a running
stack; the apply mechanism (`make up`) is idempotent and converges to the
checked-out config.

## Strategy
- Rollback = revert commit on `main` → CI redeploys previous config.
- Images are pinned by version in compose files, so a config revert also reverts
  any image version bump.
- Stateful data (Postgres volumes, Grafana metadata) is NOT rolled back by this
  procedure. Data migrations are separate and require their own backup/restore.

## Option A — Git revert (recommended, auditable)
1. Identify the bad commit:
   ```
   git log --oneline -10
   ```
2. Revert it (creates a new commit, keeps history):
   ```
   git revert <bad-sha>
   git push origin main
   ```
3. The push triggers `.github/workflows/deploy.yml`, which checks out the new
   SHA on the target host and runs `make up`. The stack converges to the
   previous config.

## Option B — Manual redeploy of a known-good ref
Use when CI is unavailable or you need an immediate rollback without a new commit.
1. Trigger the Deploy workflow manually:
   - GitHub → Actions → Deploy → Run workflow
   - `ref`: the known-good SHA
   - `env_profile`: prod (or dev)
2. The workflow checks out that SHA on the host and runs `make up`.

## Option C — Host-local emergency rollback (last resort)
Only if SSH/CI is down. On the target host:
```
cd /opt/obs-stack
git log --oneline -5
git checkout --detach <known-good-sha>
make up ENV=prod ENV_FILE=/secure/obs-stack.env
```
Then open a PR reverting the bad commit so Git stays the source of truth.

## Verification after rollback
- `make ps ENV=prod ENV_FILE=/secure/obs-stack.env` — all services running.
- Gateway health: `curl -sfk https://<host>/health`
- Grafana/Redash endpoints reachable.
- Check logs: `make logs ENV=prod ENV_FILE=/secure/obs-stack.env ARGS="..."`.

## Data safety
- Compose `up` does not delete volumes. Stateful data survives config rollback.
- Do NOT run `make down ARGS="-v"` during rollback — that destroys volumes.
- If a migration broke data, restore from WAL-G backup (see docs/backup-monitoring.md)
  into a throwaway instance first; never overwrite a live volume.

## Swarm (future)
For multi-machine mode, rollback is `docker service update --rollback <service>`
or re-deploying the previous stack file via `docker stack deploy`. Tracked in
Kanban t_34f72dcc.