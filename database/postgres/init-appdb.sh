#!/usr/bin/env bash
# Application database (logical DB on the shared Postgres)
# Created on first container start. Provides a dev data source for Redash/DBHub.
# Passwords come from environment variables (see .env), never hardcoded.

set -e

APP_DB_PASSWORD="${APP_DB_PASSWORD:-change_me}"
GRAFANA_DB_PASSWORD="${GRAFANA_DB_PASSWORD:-change_me}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
SELECT 'CREATE DATABASE appdb' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'appdb')\gexec
EOSQL

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "appdb" <<-EOSQL
CREATE TABLE IF NOT EXISTS users (
  id serial PRIMARY KEY,
  email text NOT NULL,
  created_at timestamptz DEFAULT now()
);
INSERT INTO users (email) SELECT 'alice@example.com' WHERE NOT EXISTS (SELECT 1 FROM users WHERE email='alice@example.com');
INSERT INTO users (email) SELECT 'bob@example.com' WHERE NOT EXISTS (SELECT 1 FROM users WHERE email='bob@example.com');

CREATE TABLE IF NOT EXISTS orders (
  id serial PRIMARY KEY,
  user_id int REFERENCES users(id),
  total numeric
);
INSERT INTO orders (user_id, total) SELECT 1, 9.99 WHERE NOT EXISTS (SELECT 1 FROM orders WHERE id=1);
INSERT INTO orders (user_id, total) SELECT 2, 19.50 WHERE NOT EXISTS (SELECT 1 FROM orders WHERE id=2);

DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_ro') THEN
    CREATE ROLE app_ro LOGIN PASSWORD '${APP_DB_PASSWORD}';
  END IF;
END\$\$;
GRANT CONNECT ON DATABASE appdb TO app_ro;
GRANT USAGE ON SCHEMA public TO app_ro;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO app_ro;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO app_ro;
EOSQL

# Grafana metadata database (used by Grafana instead of local SQLite).
# Created on first container start. Idempotent so it is safe to re-run.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
SELECT 'CREATE DATABASE grafana' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'grafana')\gexec
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'grafana') THEN
    CREATE ROLE grafana LOGIN PASSWORD '${GRAFANA_DB_PASSWORD}';
  END IF;
END\$\$;
GRANT ALL PRIVILEGES ON DATABASE grafana TO grafana;
EOSQL

# Grafana migrations create/own tables in the grafana DB; ensure schema privileges.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "grafana" <<-EOSQL
GRANT ALL ON SCHEMA public TO grafana;
ALTER DATABASE grafana OWNER TO grafana;
EOSQL
