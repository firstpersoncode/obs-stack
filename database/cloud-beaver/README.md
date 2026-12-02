# CloudBeaver Community Edition

Self-hosted database UI. Accessible only via Nginx at /cloudbeaver/.

## First-run setup
1. Start the stack: `docker compose up -d`
2. Open http://127.0.0.1:8080/cloudbeaver/
3. Complete the initial admin setup wizard
4. Connect to Postgres using host `redash-postgres` (or `localhost` from within the container network), port 5432, database `appdb`, user `app_ro`

## Configuration
- Data persisted in Docker volume `cloudbeaver_data`
- Config overrides can be placed in this directory and mounted
