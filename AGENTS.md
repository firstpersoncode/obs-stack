# AGENTS.md

Repository specific engineering instructions for `firstpersoncode/obs-stack`.

This repository provisions a Docker Swarm based Platform-as-a-Service (PaaS) for client applications with built-in observability, analytics, and infrastructure services. These instructions describe the architecture and operational constraints verified in the repository. For Hermes agent roles, collaboration, profile configuration, MCP authentication, and project workflow, follow `.hermes.md`. Notion remains the source of truth for approved project requirements and decisions.

## 1. Project Purpose and Scope

`obs-stack` is a Docker Swarm based platform intended to give Hermes agents access to:

- Application database inspection through DBHub.
- Business analytics through Redash.
- Infrastructure metrics and dashboards through Prometheus and Grafana.
- Container log collection and querying through Grafana Alloy and Loki.
- A browser based database administration interface through CloudBeaver.
- A single local HTTP entry point through Nginx.

The checked-in stack targets macOS with OrbStack Docker. Nginx publishes host port 80 in dev; internal services have no direct host ports. Keep the dev gateway loopback-bound when the host is shared, and do not expose the stack publicly without the production hardening checklist.

This repository contains infrastructure configuration, service configuration, and provisioning scripts. It is not the source code for the Hermes agent, Redash, Grafana, DBHub, or the application whose data may be inspected.

Production deployment and public exposure are supported directions for this project when explicitly approved and documented in Notion. They are not permitted as an incidental change: a production deployment requires a completed production hardening checklist (see section 8) before any service is exposed beyond loopback. Do not expose services publicly, or treat this stack as production-ready, without that checklist and the corresponding approval.

## 2. Verified Repository Structure

The following paths and responsibilities exist in the current repository:

| Path | Responsibility |
| --- | --- |
| `infra/stack.{dev,prod}.yml` | Defines the shared Docker Swarm base (currently the `obs` overlay network); per-app stacks add volumes/configs |
| `apps/{manager,worker}/<app>/{dev,prod}/stack.yml` | Defines the services for one app bundle in dev/prod (one bundle can contain several services) |
| `.env.example` | Documents environment variables required by the Swarm stack and agent MCP integrations |
| `.gitignore` | Excludes local secrets, local data, logs, and generated dependencies |
| `apps/manager/nginx/dev/nginx.conf` | Nginx gateway config for local dev |
| `apps/manager/nginx/prod/nginx.conf` | Nginx gateway config for production hardening profile |
| `apps/manager/database/cloudbeaver.conf` | CloudBeaver server and application configuration |
| `apps/manager/database/initial-data-sources.conf` | Initial read only AppDB connection for CloudBeaver |
| `apps/worker/redash/provision-redash-datasource.sh` | Idempotent Redash datasource provisioning script |
| `apps/manager/database/init-appdb.sh` | First initialization of the local AppDB, sample tables/data, and read only database role |
| `apps/manager/redis/redis.conf` | Redis persistence, memory, and runtime configuration |
| `apps/manager/grafana/prometheus.swarm.yml` | Prometheus scrape configuration for Swarm (route-prefix aware); `apps/manager/grafana/prometheus.yml` is the non-Swarm variant |
| `apps/manager/grafana/loki-config.yaml` | Loki storage, schema, and retention configuration |
| `apps/manager/grafana/config.alloy` | Docker container log discovery and forwarding to Loki |
| `apps/manager/grafana/provisioning/datasources/datasources.yaml` | Grafana Prometheus and Loki datasource provisioning |

Manager-runtime bundles: `database` (postgres, wal-g, cloudbeaver), `grafana` (grafana, alloy, loki, prometheus, node-exporter), `redis` (redis, redisinsight), `nginx` (gateway), `portal` (static assets only). The only worker-only bundle is `redash` (server/worker/scheduler/init) under `apps/worker/redash/`. `make` discovers every `apps/{manager,worker}/*/{dev,prod}/stack.yml` and `config.yml`.

Always inspect the current tree before relying on this list. Do not assume an undocumented path, dashboard, script, or service exists.

### Adding a new service

Use the "Adding a new service" section in `apps/README.md` for the full checklist. In short: manager-runtime services go under `apps/manager/<app>/` and worker-only services go under `apps/worker/<app>/`; add the service to an existing bundle when it shares that bundle's lifecycle, or create a new bundle only for independent deployment, config, or lifecycle. Include `dev/stack.yml`, optional `dev/config.yml`, and the `prod/` equivalents. Discovery, Nginx routing, and placement rules are documented in `apps/README.md`; follow them and validate with `make config ENV=dev` and `make config ENV=prod`.

## 3. Runtime Architecture

### 3.1 Swarm stack

The Swarm project is named `obs-stack` and uses one overlay network named `obs`.

Images are version pinned in `apps/{manager,worker}/<app>/{dev,prod}/stack.yml`. Do not replace pinned versions with `latest`. Any image upgrade must be deliberate, checked for compatibility, and documented with the reason and validation evidence.

Persistent state is stored in named Docker volumes:

- `postgres_data`
- `walg_backups`
- `grafana_data`
- `prometheus_data`
- `loki_data`
- `alloy_data`
- `redis_data`
- `redisinsight_data`
- `cloudbeaver_data`

Do not delete, recreate, or migrate persistent volumes as a troubleshooting shortcut. Such actions can destroy user data. Explain the impact and obtain authorization before destructive operations.

### 3.2 Services

| Swarm service | Purpose | Access |
| --- | --- | --- |
| `postgres` | Shared PostgreSQL instance containing the Redash metadata database and local `appdb` | No direct host port; overlay network only |
| `redis` | Redash cache and queue backend, also available for application caching and queues | No direct host port; overlay network only |
| `cloudbeaver` | Browser based database UI | Through Nginx `/cloudbeaver/` |
| `redash-init` | One shot Redash database initialization | Internal only |
| `redash-server` | Redash web application | Through Nginx `/redash/` |
| `redash-worker` | Redash background query and task worker | Internal only |
| `redash-scheduler` | Redash scheduled query scheduler | Internal only |
| `grafana` | Dashboards and visualization | Through Nginx `/grafana/` |
| `prometheus` | Metrics collection and storage | Through Nginx `/prometheus/` in dev; blocked on the public prod gateway |
| `node-exporter` | Host metrics exporter | Internal only |
| `loki` | Log aggregation and query backend | Internal only |
| `alloy` | Discovers Docker containers and forwards their logs to Loki | Internal only (global) |
| `nginx` | Local HTTP gateway | Host port 80 (dev; prod requires hardening) |

Only Nginx publishes a host port. All other services are reachable on the `obs` overlay network or through Nginx. Do not add direct service host ports without an approved exposure design.

### 3.3 Request routing

Nginx config is selected by deployment profile: `apps/manager/nginx/dev/nginx.conf` for dev and `apps/manager/nginx/prod/nginx.conf` for production. Config is mounted via the Swarm `nginx_conf` config. Use `make` with `ENV=dev|prod` as the normal entrypoint (see `README.md`). The gateway listens on port 80 in dev. Production uses `apps/manager/nginx/prod/nginx.conf`; it is not production-ready until the hardening checklist (TLS, host bindings, authentication) is complete.

| Local path | Backend |
| --- | --- |
| `/health` | Nginx gateway health response |
| `/grafana/` | Grafana |
| `/redash/` | Redash |
| `/prometheus/` | Prometheus |
| `/cloudbeaver/` | CloudBeaver |
| `/` | Gateway information response |

Preserve the configured subpaths and corresponding upstream application settings. In particular, Grafana is configured with `GF_SERVER_ROOT_URL` and `GF_SERVER_SERVE_FROM_SUB_PATH=true`; Prometheus uses a web route prefix and external URL; CloudBeaver has a root URI; and Redash uses `SCRIPT_NAME`, `REDASH_HOST`, and an Nginx redirect rule.

When troubleshooting a path or redirect issue, inspect both the upstream application's base path configuration and the matching Nginx location. Do not solve subpath problems by switching to subdomains or changing the public access model unless explicitly requested.

### 3.4 PostgreSQL and database access

There is one PostgreSQL container, `postgres`, with two logical databases:

- `redash`, used for Redash metadata.
- `appdb`, the local application database initialized by `apps/manager/database/init-appdb.sh`.

The initialization script creates sample `users` and `orders` tables and an `app_ro` login role with SELECT privileges on the initialized schema. The script is mounted into the PostgreSQL image's first initialization directory. PostgreSQL initialization scripts run when the data directory is first initialized, not on every container restart.

The CloudBeaver initial connection is named `AppDB (read-only)` and targets `appdb` using `app_ro`. Preserve its read only intent.

DBHub is not a service defined in `apps/{manager,worker}/<app>/{dev,prod}/stack.yml`. The README documents its Hermes MCP configuration outside this repository at `~/.hermes/mcp/dbhub/dbhub.toml`. The documented default target is `appdb` on the shared PostgreSQL instance. A managed database can be configured by changing that external DBHub configuration. Do not invent or add a DBHub container, repository config file, or fallback DSN without an approved requirement.

Do not grant write privileges to `app_ro`, use an administrative database account for routine agent inspection, or silently change the DBHub target. Treat changes to database roles, grants, initialization behavior, and connection targets as security sensitive.

### 3.5 Redis

Redis is a single instance defined in `apps/manager/redis/{dev,prod}/stack.yml`, configured by `apps/manager/redis/redis.conf` (the same bundle also runs RedisInsight).

Current configuration enables append only persistence, uses a 256 MB memory limit with `allkeys-lru`, and binds inside the container. It has no direct host port; Redash uses Redis over the `obs` overlay network for its cache and queues. The same instance is available for application caching and queue use. In a multi-node Swarm deployment, Redis runs on a stateful node (pinned via placement constraints) and is accessible to all services over the overlay network.

Do not assume Redis databases, key prefixes, queue names, or application ownership that are not established by the actual configuration or project documentation. Do not flush keys or change persistence and eviction behavior without understanding the impact on Redash and other consumers.

### 3.6 Metrics and logs

Prometheus is configured by `apps/manager/grafana/prometheus.swarm.yml` (the Swarm variant; `apps/manager/grafana/prometheus.yml` is the non-Swarm variant). The current scrape jobs are:

- Prometheus itself.
- Node Exporter at `node-exporter:9100`.

Grafana provisions Prometheus and Loki datasources from `apps/manager/grafana/provisioning/datasources/datasources.yaml`.

Grafana Alloy uses Docker service discovery and the Docker socket to discover container logs, then forwards them to Loki at `http://loki:3100/loki/api/v1/push`.

Loki uses filesystem storage in its persistent volume, TSDB schema v13, and a configured retention period of 168 hours.

Do not claim that application metrics, traces, alert rules, dashboards, or additional scrape targets are configured unless the relevant files are present and verified. The current Alloy configuration is for container log collection; do not describe it as a complete distributed tracing pipeline.

The Docker socket gives Alloy access to Docker daemon information and is security sensitive even when mounted read only. Do not broaden this mount or expose the Alloy HTTP endpoint beyond the intended local environment without an explicit security review.

### 3.7 Redash

Redash runs as separate server, worker, scheduler, and one shot initialization services. It uses the shared PostgreSQL instance for metadata and Redis for caching and queues.

The repository includes `apps/worker/redash/provision-redash-datasource.sh` for idempotent datasource creation through the Redash API. The script requires `REDASH_URL`, `REDASH_API_KEY`, `REDASH_DATASOURCE_NAME`, and `REDASH_DATASOURCE_TYPE`, plus datasource connection variables as applicable.

Do not print API keys or datasource passwords. Inspect the script before changing its API behavior, request payload, or idempotency logic.

## 4. Configuration and Secrets

The local setup documented by the README is:

```bash
cp .env.example .env
```

Then edit `.env` with non placeholder values before starting the stack.

The checked in `.env.example` documents these groups:

- Application database password: `APP_DB_PASSWORD`.
- Redash metadata database password and application secrets: `REDASH_DB_PASSWORD`, `REDASH_SECRET_KEY`, `REDASH_COOKIE_SECRET`.
- Grafana administrator credentials: `GRAFANA_ADMIN_USER`, `GRAFANA_ADMIN_PASSWORD`.
- Redash MCP connection values: `REDASH_URL`, `REDASH_API_KEY`.
- Grafana MCP connection values: `GRAFANA_URL`, `GRAFANA_SERVICE_ACCOUNT_TOKEN`.

The real `.env` is ignored by Git. Never commit it, print its contents, paste secrets into Notion, or include credentials in logs, screenshots, task comments, or agent prompts.

The README also documents external Hermes configuration for DBHub, Redash, and Grafana MCP servers. These Hermes configuration files and OAuth or token state are outside this repository. Do not confuse the existence of an environment variable in `.env.example` with proof that an MCP server is configured, authenticated, or connected in a Hermes profile.

Do not replace real credentials with placeholders in an existing user environment. Do not rotate credentials, change authentication, or overwrite local configuration unless the task explicitly authorizes it.

Important existing configuration behavior to preserve and verify when touching database initialization: `apps/manager/database/init-appdb.sh` currently has a fallback value for `APP_DB_PASSWORD`. Do not silently treat that fallback as a secure default. Any change to required environment validation or initialization semantics must account for existing persistent volumes and be documented.

## 5. Local Development Workflow

Use the repository's Swarm stack file and documented setup. Do not invent a separate orchestration method.

Initial setup:

```bash
cp .env.example .env
docker swarm init
```

Edit `.env` and replace all placeholder secrets before starting services.

Validate Swarm stack configuration:

```bash
make config ENV=dev
```

Start the stack:

```bash
make up ENV=dev
```

Inspect service state:

```bash
make ps ENV=dev
```

Inspect logs for a specific service:

```bash
docker service logs --tail=100 obs-stack_<service>
```

Stop services without deleting persistent volumes:

```bash
make down ENV=dev
```

Do not remove volumes unless the user explicitly authorizes deletion of all project volumes and understands that it destroys persisted service data.

For any additional command, first verify it against the installed tool, service image, repository scripts, or official documentation. Do not assume a command exists inside a minimal container image.

## 6. Operational Verification

Choose checks appropriate to the change. At minimum, validate Swarm stack syntax for stack changes:

```bash
make config ENV=dev
```

After starting or changing services, inspect:

```bash
make ps ENV=dev
docker service logs --tail=100 obs-stack_<affected-service>
```

The following host endpoints are configured by the current Swarm and Nginx configuration:

- `http://127.0.0.1/health`
- `http://127.0.0.1/grafana/`
- `http://127.0.0.1/redash/`
- `http://127.0.0.1/prometheus/`
- `http://127.0.0.1/cloudbeaver/`

Only Nginx publishes a host port. Internal services have no direct host ports; reach them through Nginx or the `obs` overlay network.

A configured URL is not proof that the service is healthy. Verify actual HTTP responses and service health. Do not claim successful integration based only on a running container.

For database changes, verify the intended database, role, and grants. For Redash datasource changes, verify the datasource through the Redash API or UI without exposing its credentials. For telemetry changes, verify that Prometheus targets are healthy and that logs arrive in Loki. For gateway changes, verify each affected subpath and redirects.

Do not run destructive verification against persistent databases, Redis, or volumes.

## 7. Change Specific Rules

### Stack and service configuration

- Keep service versions pinned.
- Preserve the `obs` network unless a documented design change requires otherwise.
- Keep the dev Nginx gateway on loopback when the host is shared. Never expose internal services or change a host binding to `0.0.0.0` without explicit authorization and a security review.
- Preserve health checks and dependency conditions. Update them when service startup behavior changes.
- Understand named volume implications before changing mounts or volume names.
- Keep credentials in environment configuration or approved secret mechanisms, never in stack literals.

### Nginx and URL paths

- Keep all configured application subpaths consistent with upstream settings.
- Test both trailing slash and normalized paths where applicable.
- Preserve forwarded headers and WebSocket upgrade behavior where required.
- Do not add public listeners or subdomains as an unrequested workaround.

### Database and Redis

- Default agent database access is for inspection, not mutation.
- Preserve read only access for `app_ro` and CloudBeaver's AppDB connection.
- Do not run schema changes, data mutations, migrations, destructive SQL, Redis flushes, or queue purges unless explicitly authorized.
- Account for the fact that PostgreSQL init scripts do not rerun against an already initialized data volume.

### Telemetry and host access

- Keep Prometheus scrape targets aligned with services that actually exist on the `obs` overlay network.
- Keep Alloy log discovery and Loki endpoint configuration consistent.
- Treat Docker socket access, host PID namespace, and host root filesystem mounts as privileged host integrations.
- Do not add collection of application data, secrets, or personal information to logs or metrics.
- Avoid high cardinality labels and unbounded log ingestion.

### Provisioning scripts

- Preserve idempotency where the script claims to be idempotent.
- Validate required environment variables before making API calls.
- Quote shell variables and use strict shell options for new Bash scripts.
- Avoid echoing tokens, passwords, or full secret-bearing API responses.
- Handle API errors explicitly; do not report success merely because a request returned a body.

## 8. Security and Exposure Boundaries

Default posture is local development; Nginx publishes host port 80 in dev. Keep it loopback-bound when the host is shared. Production deployment is an approved direction for this project; before production use, complete the production hardening checklist below. Until that checklist is complete, treat the stack as development-grade and do not expose it publicly.

- The dev Nginx host port should remain loopback-bound. Production exposure requires the approved hardening checklist and explicit host binding changes.
- Never expose PostgreSQL, Redis, Grafana, Redash, Prometheus, Loki, Alloy, or CloudBeaver to an untrusted network as an incidental configuration change.
- Keep database inspection credentials read only wherever possible.
- Do not weaken authentication, disable access controls, or enable anonymous access as a troubleshooting shortcut.
- Treat service account tokens, Redash API keys, database DSNs, passwords, and signing secrets as confidential.
- Treat Docker socket access and host filesystem mounts as security sensitive.
- Do not include real secrets in commits, Notion, logs, test fixtures, or generated documentation.
- Do not use production credentials or production data for local testing unless explicitly approved and protected by the relevant data handling requirements.

If a requested change would broaden network exposure, database write access, host access, or collection of sensitive data, stop and explain the security impact before implementing it.

### Production hardening checklist (required before production use)

A production deployment is not complete until all of the following are verified and documented in Notion:

- Network exposure reviewed and approved: host bindings, reverse proxy, TLS termination, firewall rules.
- Authentication enabled and hardened for every service (Grafana, Redash, CloudBeaver, Prometheus, Nginx); no anonymous or default-credential access.
- All dev/placeholder secrets rotated; secrets stored in an approved secret mechanism, never in Git, Notion, logs, or images.
- Database roles remain read-only for agents; production database accounts are separate from dev accounts.
- TLS for all external and inter-service traffic where applicable; cloud database connections use TLS.
- Backup and restore procedures for stateful volumes (Postgres, Grafana, Prometheus, Loki, Redash metadata) tested. WAL-G is the backup tool for the local Postgres instance (Redash metadata + Grafana metadata): default target is a local volume (`WALG_FILE_PREFIX`); optional opt-in target is a software-house-controlled S3/R2 bucket (`WALG_S3_PREFIX` + credentials from secret manager). External/managed databases are the provider's backup responsibility, not obs-stack's.
- Retention, disk usage, and resource limits reviewed and set for production load.
- Monitoring of the monitoring stack: health checks, alerting, and log retention validated.
- Upgrade and rollback procedure documented and tested.
- Security review of Docker socket access, host PID namespace, and host filesystem mounts.
- Observability endpoints (Prometheus, Loki, Alloy) not exposed publicly without authentication.

Track this checklist as a Notion page and Kanban tasks; do not mark production-ready until it is complete.

## 9. Testing and Documentation

There is no verified application package manager, application build, or conventional unit test suite in the inspected repository. Do not invent `npm`, `pnpm`, `yarn`, Go, or application test commands.

For infrastructure changes:

1. Run `make config ENV=dev` to validate Swarm stack syntax.
2. Validate changed YAML, JSON, Alloy, Prometheus, Loki, Nginx, or shell configuration with the relevant installed validator where available.
3. Start or reload only the affected services when safe and authorized.
4. Inspect container health and logs.
5. Verify affected routes, integrations, scrape targets, or log flow.
6. Report any validation that could not be run.

Update the README when user facing setup, service inventory, routes, environment variables, or operational procedures change. Update `.env.example` when required configuration changes, but never put real credentials there.

Update relevant Notion documentation when an approved architecture, requirement, operational procedure, or project decision changes. Do not use this file as a replacement for detailed project documentation.

## 10. Git Change Management

Before editing:

- Inspect the current branch and working tree when a local checkout is available.
- Read the current versions of every affected file.
- Preserve unrelated user changes.
- Check whether the target file or configuration is generated or mounted into a container.

Keep changes focused. Do not commit, push, rewrite history, or delete files unless the task or user explicitly authorizes it.

Before reporting completion:

- Review the complete diff.
- Check for secrets and accidental local state.
- Confirm that stack references and mounted paths still exist.
- Confirm that documentation matches the implementation.
- State exactly which validation commands were run and their results.

## 11. Working With Uncertainty

The repository may evolve. The checked in files and running configuration are stronger evidence than assumptions or old descriptions.

When documentation conflicts with implementation:

1. Identify the exact conflict.
2. Determine whether the implementation or documentation reflects the approved design by checking Notion and relevant project decisions.
3. Do not silently change either side to make them appear consistent.
4. Raise unresolved security, data loss, network exposure, or architecture decisions before proceeding.

Never claim that a service, endpoint, dashboard, datasource, MCP connection, authentication flow, or test exists or works unless it has been verified.

## 12. Workflow Enforcement (Mandatory)

These rules are non-negotiable. Violation of any rule is a task failure.

### 12.1 No untracked work

- Every code change MUST be committed to a feature branch and pushed to the remote before the task is marked done.
- Every feature branch MUST have an open pull request before the task is marked done.
- No task may be marked `done` while uncommitted changes exist in the working tree.
- No task may be marked `done` while untracked files exist from that task's work.
- The engineer agent MUST verify `git status --short` is clean (or only contains unrelated changes) before reporting completion.

### 12.2 No stranded processes or containers

- Every container spawned for testing MUST be stopped and removed immediately after test results are captured.
- Every volume created for testing MUST be removed after test completion.
- Every network created for testing MUST be removed after test completion.
- No background process may be left running between sessions.
- Before reporting completion, the engineer MUST run `docker ps -a` and confirm no test containers remain.
- If test containers cannot be cleaned up, the task MUST be marked blocked with the specific cleanup failure documented.

### 12.3 QA review before done

- No task may be marked `done` without QA review (`agent-qa` must verify against acceptance criteria).
- The engineer agent MUST request review via `kanban_request_review` before marking done.
- QA must independently verify:
  - Swarm stack config validates (`make config ENV=dev`)
  - All affected services start and are healthy
  - CI checks pass on the pull request
  - No secrets or credentials are exposed
  - Test containers and volumes are cleaned up
- If QA is not available, the task remains in `review` status, not `done`.

### 12.4 Test evidence required

- No task may be marked `done` without test evidence attached or referenced.
- Test evidence must include:
  - Commands run and their output
  - CI check results (pass/fail)
  - Container status after cleanup (`docker ps -a` showing no test containers)
  - Git status showing clean working tree
- "It works" without evidence is not acceptable. Evidence must be reproducible.

### 12.5 Commit and PR before done

- The engineer agent MUST create a feature branch for all work.
- The engineer agent MUST commit all changes with a descriptive message.
- The engineer agent MUST push the branch to the remote.
- The engineer agent MUST create a pull request.
- The engineer agent MUST verify CI passes on the PR.
- Only after all of the above is the task eligible for QA review and eventual completion.

### 12.6 Definition of done

A task is `done` ONLY when ALL of the following are true:

1. Code is committed to a feature branch.
2. Feature branch is pushed to remote.
3. Pull request is open and CI passes.
4. QA has reviewed and approved.
5. Test evidence is documented.
6. No test containers, volumes, or networks remain.
7. Working tree is clean (no untracked files from this task).
8. Kanban task status reflects actual completion with evidence.

If any condition is not met, the task is NOT done. It is `review`, `blocked`, or `in_progress`.
