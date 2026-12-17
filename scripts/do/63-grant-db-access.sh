#!/usr/bin/env bash
# 63-grant-db-access.sh  [CHANGES THE DATABASE]
# Lets each app user create its tables in its own database. Since PostgreSQL 15 the public schema
# no longer lets every user create objects, so the keycloak, litellm, council, library and catalog users need explicit rights
# on their databases (Keycloak fails to start with "permission denied for schema public" without it).
# Runs as the database admin (doadmin) from a short-lived psql pod inside the cluster, because the
# database firewall admits only the cluster. The admin login comes from doctl at run time and is
# never written to Git or disk. Safe to re-run: the grants are idempotent.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd doctl
need_cmd kubectl
load_versions
load_env
use_cluster

APPS=(keycloak litellm council library catalog)
PSQL_IMAGE="ghcr.io/polyclave/mirror/library/postgres:17-alpine"

say "Finding the database (read-only)"
DB_ID="$(doctl databases list --format ID,Name --no-header | awk -v n="$PG_NAME" '$2==n{print $1}')"
[ -n "$DB_ID" ] || die "database $PG_NAME not found."
# doctl 2.x masks passwords in its output unless asked with --show
ADMIN_URI="$(doctl databases connection "$DB_ID" --private --show --format URI --no-header)"
[[ "$ADMIN_URI" != *"*****"* ]] || die "doctl returned a masked password. Update doctl, or check its --show option."
[[ "$ADMIN_URI" == postgresql://* ]] || die "could not read the private connection details of $PG_NAME."
ok "$PG_NAME (private connection)"

cat <<EOF

This will CHANGE the database $PG_NAME, as its admin user:
EOF
for app in "${APPS[@]}"; do
  echo "  - database $app: grant user $app full rights on schema public (create its tables)"
done
cat <<EOF
It runs a temporary psql pod in namespace keycloak, removed when done.
EOF
confirm "Grant?" || { echo "Aborted, nothing changed."; exit 0; }

for app in "${APPS[@]}"; do
  uri="${ADMIN_URI/\/defaultdb/\/$app}"
  say "database $app"
  kubectl -n keycloak run "db-grant-$app" --rm -i --restart=Never --quiet \
    --image="$PSQL_IMAGE" --env="PGURI=$uri" --command -- \
    sh -c 'psql "$PGURI" -v ON_ERROR_STOP=1 -q -c "GRANT ALL ON SCHEMA public TO '"$app"';" -c "GRANT CONNECT, CREATE, TEMPORARY ON DATABASE '"$app"' TO '"$app"';"' \
    || die "grant failed for $app (output above)."
  ok "user $app can create its tables in database $app"
done

echo
echo "Done. A crash-looping Keycloak retries on its own within 5 minutes; to restart it now:"
echo "  kubectl -n keycloak delete pod keycloak-0"
