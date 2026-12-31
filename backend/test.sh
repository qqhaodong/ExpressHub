#!/usr/bin/env bash
# A new MySQL volume per invocation, never attach to the production database.
set -euo pipefail
cd "$(dirname "$0")"
project="express-verify-$(openssl rand -hex 6)"
export DB_CONTAINER="$project-db" API_CONTAINER="$project-api"
export API_IMAGE=express-hub-tests:1.0
export API_SECRET_KEY=$(openssl rand -hex 24) DB_PASSWORD=$(openssl rand -hex 24)
export MYSQL_ROOT_PASSWORD=$(openssl rand -hex 24) ALLOWED_OWNER_KEYS="" RATE_PER_SECOND=10000
compose() { docker compose -p "$project" -f docker-compose.with-mysql.yml "$@"; }
trap 'compose down -v --remove-orphans >/dev/null' EXIT
docker build -q --target tests -t "$API_IMAGE" .
compose up -d --wait --wait-timeout 120 mysql
compose run --rm --no-deps -e EXPRESS_TEST_DB=isolated \
  -v "$PWD/../docs/api:/app/api-contract:ro" \
  express-api python -m pytest -p no:cacheprovider -q "$@"
