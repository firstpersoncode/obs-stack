#!/usr/bin/env bash
# Provision a Redash datasource idempotently.
# Usage: REDASH_URL=... REDASH_API_KEY=... ./provision-redash-datasource.sh
# Env vars:
#   REDASH_DATASOURCE_NAME  (required)
#   REDASH_DATASOURCE_TYPE  (required, e.g. pg, mysql)
#   REDASH_DS_HOST, REDASH_DS_PORT, REDASH_DS_DB, REDASH_DS_USER, REDASH_DS_PASSWORD
#   REDASH_DS_SSLMODE       (optional, default disable)
set -euo pipefail

: "${REDASH_URL:?REDASH_URL required}"
: "${REDASH_API_KEY:?REDASH_API_KEY required}"
: "${REDASH_DATASOURCE_NAME:?REDASH_DATASOURCE_NAME required}"
: "${REDASH_DATASOURCE_TYPE:?REDASH_DATASOURCE_TYPE required}"

# Check if datasource already exists
EXISTING=$(curl -s -H "Authorization: Key $REDASH_API_KEY" "$REDASH_URL/api/data_sources" | \
  python3 -c "import sys,json; ds=[d for d in json.load(sys.stdin) if d.get('name')=='$REDASH_DATASOURCE_NAME']; print(ds[0]['id'] if ds else '')")

if [ -n "$EXISTING" ]; then
  echo "Datasource '$REDASH_DATASOURCE_NAME' already exists (id=$EXISTING). Skipping."
  exit 0
fi

# Build options JSON
OPTIONS=$(python3 -c "
import json, os
opts = {
  'host': os.environ.get('REDASH_DS_HOST',''),
  'port': int(os.environ.get('REDASH_DS_PORT','5432')),
  'user': os.environ.get('REDASH_DS_USER',''),
  'password': os.environ.get('REDASH_DS_PASSWORD',''),
  'dbname': os.environ.get('REDASH_DS_DB',''),
  'sslmode': os.environ.get('REDASH_DS_SSLMODE','disable'),
}
print(json.dumps(opts))
")

RESPONSE=$(curl -s -X POST "$REDASH_URL/api/data_sources" \
  -H "Authorization: Key $REDASH_API_KEY" \
  -H "Content-Type: application/json" \
  -d "{\"name\":\"$REDASH_DATASOURCE_NAME\",\"type\":\"$REDASH_DATASOURCE_TYPE\",\"options\":$OPTIONS}")

echo "Created: $RESPONSE"
echo "$RESPONSE" | python3 -c "import sys,json; d=json.load(sys.stdin); print('id:', d.get('id'))"
