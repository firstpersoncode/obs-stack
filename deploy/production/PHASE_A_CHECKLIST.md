# Phase A Hardening Checklist — obs-stack (per client instance)

**Purpose:** Track Phase A production-hardening completion per client instance. A client instance is **not Phase-A-complete** until every applicable item below is verified and evidenced.

**Rules**
- Mark an item `[x]` only when verified on the target instance (not “planned”).
- Record evidence as a ticket/Notion link, change record, or sanitized command output reference. **Never record secrets.**
- Any exception must have an owner, expiry date, and compensating control.
- This checklist covers **Phase A** scope from `AGENTS.md` section 8 / project milestone. Full production readiness requires the remaining AGENTS.md section 8 items.

## How to use

1. Copy the “Instance record” block for each client.
2. Fill metadata.
3. Verify each control and attach evidence.
4. Require sign-off by engineering owner + security reviewer (or designated approver).

---

## Instance record template (copy per client)

### Instance: `<CLIENT_OR_ENV_NAME>`

| Field | Value |
|---|---|
| Client / environment | `<name>` |
| Host / domain | `<obs-stack.example.com>` |
| Deployment date | `<YYYY-MM-DD>` |
| Deployed by | `<name>` |
| Repo/compose ref | `<git sha / tag>` |
| Secret manager location (ref only) | `<vault path / manager ref>` |
| TLS certificate source / expiry | `<issuer / YYYY-MM-DD>` |
| Last Phase A review date | `<YYYY-MM-DD>` |
| Reviewer(s) | `<names>` |
| Overall Phase A status | `PENDING` / `COMPLETE` / `COMPLETE WITH EXCEPTIONS` |

#### A. Network exposure review

| Status | Control | Verification / evidence |
|---:|---|---|
| [ ] | Public ingress is TLS-only (80 redirects to 443; 443 serves gateway). | `curl -I http://<host>/` shows 301 to HTTPS; HTTPS health returns 200. Evidence: `<link>` |
| [ ] | Only Nginx gateway publishes host ports (80/443). No direct host ports for Postgres/Redis/Redash/Grafana/Prometheus/Loki/Alloy/CloudBeaver. | `docker compose -f compose.yaml -f deploy/production/compose.production.yaml ps` / `docker port` shows only nginx 80/443. Evidence: `<link>` |
| [ ] | Docker network is private; no service bound to `0.0.0.0` except gateway container as intended. | Compose override applied; no accidental `0.0.0.0` host binds. Evidence: `<link>` |
| [ ] | Firewall/security group restricts inbound to required sources (typically 443/80 from approved ranges/LB only). | Cloud firewall / SG screenshot or IaC ref. Evidence: `<link>` |
| [ ] | Prometheus is NOT publicly reachable. | External check: `https://<host>/prometheus/` returns 404/blocked; no host port 9090. Evidence: `<link>` |
| [ ] | Loki is NOT publicly reachable. | No host port 3100; no public route; gateway returns 404 for `/loki/`. Evidence: `<link>` |
| [ ] | Alloy UI/API is NOT publicly reachable. | No host port 12345; no public route; gateway returns 404 for `/alloy/`. Evidence: `<link>` |
| [ ] | Postgres/Redis not publicly reachable. | No host ports 5433/6380; security group denies. Evidence: `<link>` |
| [ ] | Admin-only access path (if any) is private (VPN/bastion/IP allowlist) + TLS + auth. | If used: `nginx.internal-admin.conf` deployed on private listener only. Evidence: `<link>` |

#### B. Authentication on all services

| Status | Control | Verification / evidence |
|---:|---|---|
| [ ] | Grafana native auth enabled; anonymous access disabled; sign-up/org creation disabled. | `GF_AUTH_ANONYMOUS_ENABLED=false`, sign-up disabled; unauthenticated request requires login. Evidence: `<link>` |
| [ ] | Grafana admin bootstrap password rotated from initial secret after first login; stored in secret manager. | Rotation record; no default/shared password. Evidence: `<link>` |
| [ ] | Redash admin account created with strong password; SSO/MFA configured where available. | Admin login verified; policy documented. Evidence: `<link>` |
| [ ] | CloudBeaver admin setup completed; anonymous access disabled; custom/public connections restricted per policy. | `anonymousAccessEnabled=false`; admin login required. Evidence: `<link>` |
| [ ] | Nginx basic auth (defense-in-depth) enabled for UI routes, or equivalent private-network+SSO control approved. | Unauthenticated request to `/`/`/grafana/`/`/redash/`/`/cloudbeaver/` returns 401. Evidence: `<link>` |
| [ ] | Prometheus protected if exposed internally (auth + IP allowlist + TLS); no anonymous public access. | Internal-only; config verified. Evidence: `<link>` |
| [ ] | API tokens/service accounts are least-privilege and owned (Redash API key, Grafana service account token). | Token scopes documented; no admin token for routine agent read. Evidence: `<link>` |
| [ ] | DB access for agents remains read-only (`app_ro` / least privilege). | Grants verified; no write/admin creds in agent config. Evidence: `<link>` |

#### C. Secret rotation & secret hygiene

| Status | Control | Verification / evidence |
|---:|---|---|
| [ ] | No real secrets committed to git (`.env`, `.env.prod`, certs, htpasswd, tokens). | `git ls-files` / secret scan clean; only `.env.prod.example` committed. Evidence: `<link>` |
| [ ] | All production secrets generated (no `change_me`, no placeholders). | Runtime env values set from secret manager; startup checks pass. Evidence: `<link>` |
| [ ] | Secrets stored in approved secret manager with owner and rotation due date. | Secret manager inventory ref. Evidence: `<link>` |
| [ ] | Initial rotation/bootstrap completed for all credentials (DB, Redash, Grafana, tokens, htpasswd, TLS). | Rotation log in `SECRET_ROTATION.md` / ops record. Evidence: `<link>` |
| [ ] | TLS private key permissions restricted; cert/key not in repo or images. | `chmod 600` / mount read-only. Evidence: `<link>` |
| [ ] | Incident rotation procedure reviewed and operators know escalation path. | Runbook link acknowledged. Evidence: `<link>` |

#### D. Endpoint protection / service hardening

| Status | Control | Verification / evidence |
|---:|---|---|
| [ ] | Nginx production TLS config applied (`deploy/production/nginx/nginx.prod.conf`). | Running container uses mounted prod config; nginx -t passes. Evidence: `<link>` |
| [ ] | Security headers present (HSTS, nosniff, frame/referrer/permissions policy as configured). | HTTPS response headers verified. Evidence: `<link>` |
| [ ] | Redash CSRF/rate-limit/secure cookies enabled for production. | Env/config verified; login over HTTPS works. Evidence: `<link>` |
| [ ] | Grafana secure cookies/HSTS/domain enforcement enabled. | Env/config verified. Evidence: `<link>` |
| [ ] | CloudBeaver public credential save / anonymous access / custom connections disabled per policy. | Config verified in UI/conf. Evidence: `<link>` |
| [ ] | Docker socket mount (Alloy) reviewed and accepted as sensitive host access. | Risk accepted/documented; read-only mount confirmed. Evidence: `<link>` |
| [ ] | Service versions remain pinned (no `latest`). | `compose.yaml` image tags reviewed. Evidence: `<link>` |

#### E. Verification evidence (attach sanitized output references)

| Check | Expected | Result / evidence ref |
|---|---|---|
| `docker compose ... config` (prod overlay) | exits 0 | `<ref>` |
| `docker compose ... ps` | expected services healthy/running | `<ref>` |
| `curl -sk https://<host>/health` | `{"status":"ok","service":"obs-stack-gateway"}` | `<ref>` |
| HTTPS redirect | HTTP -> HTTPS 301 | `<ref>` |
| Unauth UI access | 401 on protected routes | `<ref>` |
| Public Prometheus/Loki/Alloy | not reachable / 404 | `<ref>` |
| No direct DB/Redis host ports | connection refused from public | `<ref>` |
| Grafana login | works over HTTPS, anonymous disabled | `<ref>` |
| Redash login | works over HTTPS | `<ref>` |
| CloudBeaver login | works over HTTPS, no anonymous | `<ref>` |

#### Exceptions (if any)

| ID | Control | Reason | Compensating control | Owner | Expiry | Approved by |
|---|---|---|---|---|---:|---|
| EX-001 | `<control>` | `<why>` | `<compensating>` | `<owner>` | `<YYYY-MM-DD>` | `<approver>` |

#### Sign-off

- Engineering owner: `<name>` / `<date>`
- Security reviewer: `<name>` / `<date>`
- Notes: `<sanitized notes>`

---

## Current tracked instances

> Add one row per deployed client instance. Keep status current.

| Instance | Host | Phase A status | Last review | Reviewer | Open exceptions | Evidence link |
|---|---|---|---:|---|---:|---|
| _template-example_ | `obs-stack.example.com` | PENDING | YYYY-MM-DD | TBD | none | `<notion/ticket>` |

### Status definitions

- **PENDING** — profile not deployed or not fully verified.
- **IN PROGRESS** — deployment started; one or more controls unverified.
- **COMPLETE** — all applicable Phase A controls verified with evidence.
- **COMPLETE WITH EXCEPTIONS** — all controls verified except approved, time-bound exceptions with compensating controls.
- **BLOCKED** — cannot complete due to missing approval/secret/infra dependency.

## Phase A item mapping (acceptance coverage)

| Phase A scope item | Where covered |
|---|---|
| Network exposure review | Section A (host binds, firewall, TLS-only ingress) |
| Authentication on all services | Section B (Grafana/Redash/CloudBeaver/native + gateway basic auth + token least privilege) |
| Secret rotation | Section C + `SECRET_ROTATION.md` |
| Endpoint protection (Prometheus/Loki/Alloy not publicly exposed) | Section A/D + `nginx.prod.conf` + `compose.production.yaml` |
| Production profile (.env.prod.example, placeholders only) | `deploy/production/.env.prod.example` |
| Nginx TLS/auth config | `deploy/production/nginx/nginx.prod.conf` (+ optional internal-admin config) |
| Secret rotation procedure documented | `deploy/production/SECRET_ROTATION.md` |
| Per-client-instance completion status | “Current tracked instances” table + per-instance record |
