-- Dev application database seed (runs once on first container start)
CREATE DATABASE devdb;

\c devdb

CREATE TABLE users (
  id serial PRIMARY KEY,
  email text NOT NULL,
  created_at timestamptz DEFAULT now()
);
INSERT INTO users (email) VALUES ('alice@example.com'),('bob@example.com');

CREATE TABLE orders (
  id serial PRIMARY KEY,
  user_id int REFERENCES users(id),
  total numeric
);
INSERT INTO orders (user_id, total) VALUES (1, 9.99),(2, 19.50);

-- Read-only role for agents
CREATE ROLE dev_ro LOGIN PASSWORD 'dev_ro_pw';
GRANT CONNECT ON DATABASE devdb TO dev_ro;
GRANT USAGE ON SCHEMA public TO dev_ro;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO dev_ro;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO dev_ro;
