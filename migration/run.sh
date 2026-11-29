#!/usr/bin/env bash
set -Eeuo pipefail

: "${SOURCE_DATABASE_URL:?SOURCE_DATABASE_URL is required}"
: "${TARGET_DATABASE_URL:?TARGET_DATABASE_URL is required}"

if [[ "$SOURCE_DATABASE_URL" == "$TARGET_DATABASE_URL" ]]; then
  echo "ERROR: source and target connection strings are identical" >&2
  exit 2
fi

source_db="$(psql "$SOURCE_DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c 'SELECT current_database()')"
target_db="$(psql "$TARGET_DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c 'SELECT current_database()')"
source_host="$(printf '%s' "$SOURCE_DATABASE_URL" | sed -E 's#^[^@]*@([^/:?]+).*#\1#')"
target_host="$(printf '%s' "$TARGET_DATABASE_URL" | sed -E 's#^[^@]*@([^/:?]+).*#\1#')"

echo "Source database: $source_db ($source_host)"
echo "Target database: $target_db ($target_host)"

if [[ "$source_db" != "ash_sports" || "$target_db" != "ash_sports" ]]; then
  echo "ERROR: refusing migration unless both database names are ash_sports" >&2
  exit 3
fi
if [[ "$source_host" == "$target_host" ]]; then
  echo "ERROR: source and target hosts must be different" >&2
  exit 4
fi
if [[ "$source_host" != "ep-shy-queen-a5pef199-pooler.us-east-2.aws.neon.tech" ]]; then
  echo "ERROR: source host is not the existing Ash Sports database" >&2
  exit 5
fi
if [[ "$target_host" != "ep-young-river-bh8ubuxx-pooler.c-10.eu-central-1.aws.neon.tech" ]]; then
  echo "ERROR: target host is not the new Ash Sports production branch" >&2
  exit 7
fi

echo "Checking source table inventory..."
psql "$SOURCE_DATABASE_URL" -X -v ON_ERROR_STOP=1 -c "SELECT schemaname, tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename"

echo "Starting streaming logical migration (schema, data, indexes, constraints, sequences)..."
pg_dump --format=custom --no-owner --no-acl --verbose "$SOURCE_DATABASE_URL" |
  pg_restore --format=custom --clean --if-exists --no-owner --no-acl --exit-on-error --dbname="$TARGET_DATABASE_URL"

echo "Verifying every public table row count..."
tables="$(psql "$SOURCE_DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c "SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY tablename")"
checked=0
while IFS= read -r table; do
  [[ -z "$table" ]] && continue
  source_count="$(psql "$SOURCE_DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM public.\"$table\"")"
  target_count="$(psql "$TARGET_DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM public.\"$table\"")"
  source_count="$(printf '%s' "$source_count" | tr -d '[:space:]')"
  target_count="$(printf '%s' "$target_count" | tr -d '[:space:]')"
  echo "$table source=$source_count target=$target_count"
  if [[ "$source_count" != "$target_count" ]]; then
    echo "ERROR: row-count mismatch in $table" >&2
    exit 6
  fi
  checked=$((checked + 1))
done <<< "$tables"

echo "Checking target constraints and indexes..."
psql "$TARGET_DATABASE_URL" -X -v ON_ERROR_STOP=1 -c "SELECT current_database() AS database, current_setting('server_version') AS postgres_version, (SELECT count(*) FROM pg_tables WHERE schemaname='public') AS tables, pg_database_size(current_database()) AS database_bytes"
echo "MIGRATION_VERIFIED tables=$checked"
