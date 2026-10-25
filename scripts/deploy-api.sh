#!/usr/bin/env bash
# Builds receiptvault-api, runs pending migrations, then applies Terraform so
# Lambdas never run against a schema they don't expect. On the very first
# deploy the database doesn't exist yet, so migrations run after the apply.
source "$(dirname "$0")/lib.sh"
require_dir "$API_DIR"

echo "==> Building API"
(cd "$API_DIR" && npm ci && npm run check && npm run build)

run_migrations() {
  echo "==> Running migrations"
  (cd "$API_DIR" &&
    DB_CLUSTER_ARN="$(tf_output db_cluster_arn)" \
    DB_SECRET_ARN="$(tf_output db_secret_arn)" \
    DB_NAME="$(tf_output db_name)" \
    npm run migrate)
}

if tf_output db_cluster_arn >/dev/null 2>&1; then
  run_migrations
  migrated=1
fi

echo "==> terraform apply"
terraform -chdir="$PROD_DIR" apply

if [[ -z "${migrated:-}" ]]; then
  run_migrations
fi
