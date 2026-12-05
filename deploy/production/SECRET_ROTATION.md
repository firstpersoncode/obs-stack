# Secret Rotation Procedure — obs-stack (Phase A)

This procedure covers Phase A secret handling for obs-stack. It applies to all environments beyond local throwaway dev. **No secrets in Git, Notion, logs, screenshots, or chat.**

## Secret inventory

| Secret | Where used | Rotation impact | Notes |
|---|---|---|---|
| `APP_DB_PASSWORD` | Postgres `app_ro` role (first init), Redash datasource, CloudBeaver initial connection, DBHub external config | Requires DB role password update + dependent config updates | Read-only DB role; do not grant write privileges |
| `REDASH_DB_PASSWORD` | Postgres `redash` user (first init), Redash server/worker/scheduler/init | High impact if volume already initialized; coordinate DB + app | Metadata DB credential |
| `REDASH_SECRET_KEY` | Redash app signing/encryption | Invalidates sessions/tokens as applicable; schedule maintenance | Generate 64 hex chars |
| `REDASH_COOKIE_SECRET` | Redash session cookies | Forces session re-login | Generate 64 hex chars |
| `GRAFANA_ADMIN_USER` / `GRAFANA_ADMIN_PASSWORD` | Grafana bootstrap admin | Admin login changes; update secret manager | Use non-default username; enforce MFA/SSO where available |
| `REDASH_API_KEY` | Agent MCP / provisioning scripts | Breaks MCP/provisioning until updated | Least privilege; rotate on staff/process change |
| `GRAFANA_SERVICE_ACCOUNT_TOKEN` | Agent MCP | Breaks MCP until updated | Least privilege; prefer scoped service account tokens |
| TLS cert/key (`fullchain.pem`, `privkey.pem`) | Nginx TLS termination | Replace on expiry/compromise; reload nginx | Automate renewal (ACME/cert-manager) where possible |
| Nginx basic-auth htpasswd | Gateway defense-in-depth | Users must use new password | bcrypt (`htpasswd -B`) |
| CloudBeaver admin/user credentials (UI-created) | CloudBeaver login | Manual reset via CloudBeaver admin flow | Not in `.env`; track in secret manager inventory |

## Storage rules

- Store all real secrets in an **approved secret manager** (or encrypted runtime secret store) with access control and audit.
- Runtime injection: environment file outside Git with `chmod 600`, or platform secret injection. Never bake secrets into images.
- The only committed env file is `deploy/production/.env.prod.example` with placeholders.
- Never print secrets. When verifying, check presence/length/format only (e.g., `test -n "$VAR"`), never echo values.

## Generation

```bash
# Passwords / API-like tokens (32 bytes, base64)
openssl rand -base64 32

# Redash secrets (64 hex chars)
openssl rand -hex 32

# Verify length only (no value output)
# [ ${#REDASH_SECRET_KEY} -eq 64 ] && echo OK
```

## Initial bootstrap (new instance)

1. Create secrets in secret manager; generate values using commands above.
2. Create runtime env file from `.env.prod.example` in a secure, non-Git location. Set permissions `600`.
3. Create `htpasswd` file with bcrypt: `htpasswd -c -B /secure/path/nginx.htpasswd <admin-user>`.
4. Obtain TLS cert/key (public CA / ACME). Store outside Git; mount read-only.
5. Validate compose config with production override (see `README.md`).
6. Start stack. Complete first-run admin setup for Grafana/Redash/CloudBeaver over TLS/private channel.
7. Create least-privilege Redash API key and Grafana service account token; store in secret manager; configure agent MCP outside repo.
8. Record the instance in `PHASE_A_CHECKLIST.md` with evidence (no secrets).

## Routine rotation (scheduled)

Recommended cadence: passwords/tokens every 90 days (or per org policy); Redash signing secrets every 180 days; TLS before expiry (automate); immediately on staff/role change.

### A. Rotate Grafana admin password / service account token
1. Create/confirm replacement in secret manager.
2. For admin password: change in Grafana admin UI (or secure admin API) and update secret manager. Update runtime env for future bootstrap only (GF admin env is bootstrap behavior; confirm running instance behavior before relying on env change).
3. For service account token: create new scoped token, update MCP/consumers, verify, revoke old token.
4. Record rotation date + operator in checklist.

### B. Rotate Redash API key
1. Create new least-privilege API key in Redash.
2. Update secret manager and external MCP/provisioning config.
3. Verify agent/provisioning access.
4. Revoke old key. Record.

### C. Rotate Redash secret/cookie keys
1. Schedule a maintenance window (sessions will be invalidated).
2. Update `REDASH_SECRET_KEY` / `REDASH_COOKIE_SECRET` in secret manager and runtime env.
3. Recreate Redash services: `docker compose ... up -d --force-recreate redash-server redash-worker redash-scheduler`.
4. Verify login/session behavior over HTTPS.
5. Record.

### D. Rotate database passwords (Postgres)
**Caution:** `init-appdb.sh` runs only on first volume initialization. For existing volumes, rotate inside Postgres and then update consumers.

1. Maintenance window; notify operators.
2. Generate new password in secret manager.
3. Update DB role password in Postgres (as an authorized admin, over private channel):
   - `ALTER ROLE app_ro WITH PASSWORD '...';` (for `APP_DB_PASSWORD`)
   - `ALTER ROLE redash WITH PASSWORD '...';` (for `REDASH_DB_PASSWORD`) — requires coordinated app restart.
4. Update runtime env/secret manager for: compose env, Redash datasource config, CloudBeaver connection, external DBHub MCP config.
5. Recreate affected services (`redash-server`, `redash-worker`, `redash-scheduler`, `cloudbeaver` as needed; DBHub outside repo).
6. Verify: Redash queries work, CloudBeaver read-only AppDB connection works, DBHub MCP can connect.
7. Record. Never log the SQL containing the password.

### E. Rotate TLS cert/key
1. Obtain/renew cert.
2. Stage new cert/key outside Git with `600` permissions.
3. Replace mounted files atomically and reload nginx: `docker compose ... exec nginx nginx -s reload` (or recreate).
4. Verify HTTPS cert chain/expiry: `openssl s_client -connect <host>:443 -servername <host> </dev/null 2>/dev/null | openssl x509 -noout -dates -subject`.
5. Record.

### F. Rotate Nginx basic auth
1. Generate new htpasswd file with bcrypt.
2. Replace mounted file; reload nginx.
3. Verify 401 without creds / 200 with new creds (do not log creds).
4. Record.

## Incident rotation (suspected compromise)

1. **Contain:** remove public exposure / restrict to admin IPs / stop affected service.
2. **Identify scope:** which secret, where exposed, which logs/systems may contain it.
3. **Rotate immediately** the affected secret and any downstream tokens/sessions.
4. **Invalidate** old keys/tokens/sessions (revoke API keys, rotate cookie/secret keys, replace cert if key exposed).
5. **Audit:** check access logs, Grafana/Redash/CloudBeaver audit logs where available, cloud/LB logs.
6. **Document** incident timeline and remediation in the approved incident tracker/Notion (no secret values).
7. **Post-incident:** confirm no secrets remain in Git history, images, CI logs, or chat; add preventive control.

## Verification after any rotation

- [ ] Old secret no longer works.
- [ ] New secret works for intended consumer only.
- [ ] No secret value appears in shell history/logs/compose output captured by operators.
- [ ] Secret manager entry updated (value, owner, rotation date, next due).
- [ ] `PHASE_A_CHECKLIST.md` instance row updated with date/evidence reference.

## Prohibited

- No `change_me` / placeholder values in production runtime env.
- No real secrets in `.env.example`, `.env.prod.example`, compose files, nginx configs, docs, or git history.
- No sharing secrets over unencrypted chat/tickets.
- No reusing dev secrets in production.
