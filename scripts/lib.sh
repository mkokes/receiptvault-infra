# Shared helpers for the deploy scripts. Source, don't run.
set -euo pipefail

INFRA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && (pwd -W 2>/dev/null || pwd))"
PROD_DIR="$INFRA_DIR/envs/prod"
API_DIR="$INFRA_DIR/../receiptvault-api"
WEB_DIR="$INFRA_DIR/../receiptvault-web"

: "${AWS_PROFILE:=receiptvault}"
export AWS_PROFILE

tf_output() {
  terraform -chdir="$PROD_DIR" output -raw "$1"
}

require_dir() {
  [[ -d "$1" ]] || { echo "Missing $1 (clone it next to receiptvault-infra)" >&2; exit 1; }
}
