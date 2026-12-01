-- Application database (logical DB on the shared Postgres)
-- Created on first container start. Provides a dev data source for Redash/DBHub.
SELECT 'CREATE DATABASE appdb' WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'appdb')\gexec

\c appdb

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

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_ro') THEN
    CREATE ROLE app_ro LOGIN PASSWORD 'change_me';
  END IF;
END$$;
GRANT CONNECT ON DATABASE appdb TO app_ro;
GRANT USAGE ON SCHEMA public TO app_ro;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO app_ro;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO app_ro;
