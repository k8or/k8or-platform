# shellcheck shell=bash
# lib.sh — shared helpers for the DigitalOcean scripts. Sourced, never run directly.
# Works in Git Bash on Windows, Linux and macOS.
# The scripts run the platform for one deployment: its settings file, in the deployment's own
# repository, is K8OR_DEPLOY in do.env (see load_deploy below and examples/deploy-values.yaml).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[1]:-$0}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck disable=SC2034  # used by the scripts that source this file
TOFU_DO_DIR="$REPO_DIR/infra/tofu/do"
PC_HOME="${PC_HOME:-$HOME/.polyclave}"
ENV_FILE="${POLYCLAVE_ENV:-$PC_HOME/do.env}"
PLAN_DIR="$PC_HOME/plans"
# shellcheck disable=SC2034
KUBECONFIG_DO="$PC_HOME/kubeconfig-do"

say()  { printf '\n==> %s\n' "$*"; }
ok()   { printf '    ok    %s\n' "$*"; }
warn() { printf '    WARN  %s\n' "$*"; }
fail() { printf '    FAIL  %s\n' "$*"; FAILED=$((${FAILED:-0} + 1)); }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# confirm "question" -> returns 0 on y/Y. AUTO_APPROVE=1 answers yes.
confirm() {
  [ "${AUTO_APPROVE:-0}" = "1" ] && return 0
  local a
  read -r -p "$1 [y/N] " a
  [[ "$a" =~ ^[Yy]$ ]]
}

need_cmd() { command -v "$1" >/dev/null 2>&1 || die "$1 not found. See scripts/do/README.md, Tools."; }

# timer "label" seconds_elapsed -> prints a one-line elapsed clock (mm:ss) in place
timer() { printf '\r    %s ... %02d:%02d ' "$1" $(($2 / 60)) $(($2 % 60)); }

load_versions() {
  [ -f "$REPO_DIR/versions.lock" ] || die "versions.lock not found in $REPO_DIR"
  # shellcheck disable=SC1091
  . "$REPO_DIR/versions.lock"
}

# Loads ~/.polyclave/do.env and exports what the tools expect.
load_env() {
  [ -f "$ENV_FILE" ] || die "$ENV_FILE not found. Copy scripts/do/do.env.example there and fill it in."
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) : ;;  # Windows has no Unix file modes
    *)
      # characters 5-10 of ls -l are the group and other permissions
      if [ "$(ls -l "$ENV_FILE" | cut -c5-10)" != "------" ]; then
        die "$ENV_FILE is readable by others. Run: chmod 600 $ENV_FILE"
      fi ;;
  esac
  set -a
  # shellcheck disable=SC1090
  . "$ENV_FILE"
  set +a
  local v
  for v in DIGITALOCEAN_TOKEN SPACES_ACCESS_KEY_ID SPACES_SECRET_ACCESS_KEY TF_VAR_state_passphrase PC_STATE_BUCKET PC_BACKUPS_BUCKET; do
    [ -n "${!v:-}" ] || die "$v is empty in $ENV_FILE"
  done
  load_deploy
  # Cluster settings: the defaults below are the only place they are defined.
  # Override any of them in do.env. Every script and every OpenTofu run reads them from here.
  PC_REGION="${PC_REGION:-sfo3}"
  PC_NAME="${PC_NAME:-polyclave}"
  PC_VPC_RANGE="${PC_VPC_RANGE:-10.200.0.0/20}"
  PC_NODE_SIZE="${PC_NODE_SIZE:-s-4vcpu-8gb}"
  PC_NODE_MIN="${PC_NODE_MIN:-3}"
  PC_NODE_MAX="${PC_NODE_MAX:-4}"
  PC_POSTGRES_SIZE="${PC_POSTGRES_SIZE:-db-s-1vcpu-2gb}"
  PC_MONGO_SIZE="${PC_MONGO_SIZE:-db-s-1vcpu-1gb}"
  PC_DOMAIN="${PC_DOMAIN:-$(deploy_value domain)}"
  PC_CLUSTER_SSO="${PC_CLUSTER_SSO:-off}"   # on: sign in to the cluster through Keycloak (Phase 3)
  case "$PC_CLUSTER_SSO" in on|off) : ;; *) die "PC_CLUSTER_SSO in $ENV_FILE must be on or off" ;; esac
  CLUSTER_NAME="$PC_NAME-do"
  PG_NAME="$PC_NAME-pg"
  MONGO_NAME="$PC_NAME-mongo"
  export DIGITALOCEAN_ACCESS_TOKEN="$DIGITALOCEAN_TOKEN"   # name doctl reads
  export AWS_ACCESS_KEY_ID="$SPACES_ACCESS_KEY_ID"         # names the S3 state backend reads
  export AWS_SECRET_ACCESS_KEY="$SPACES_SECRET_ACCESS_KEY"
  export PC_REGION PC_DOMAIN PC_CLUSTER_SSO CLUSTER_NAME PG_NAME MONGO_NAME
  mkdir -p "$PLAN_DIR"
}

# Every -var the cluster stack needs, in one place. Usage: tofu ... plan "${TOFU_VARS[@]}"
set_tofu_vars() {
  # shellcheck disable=SC2034  # read by the scripts that source this file
  TOFU_VARS=(
    -var "region=$PC_REGION"
    -var "name=$PC_NAME"
    -var "vpc_ip_range=$PC_VPC_RANGE"
    -var "node_size=$PC_NODE_SIZE"
    -var "node_min=$PC_NODE_MIN"
    -var "node_max=$PC_NODE_MAX"
    -var "postgres_size=$PC_POSTGRES_SIZE"
    -var "k8s_minor=$K8S_MINOR_DO"
    -var "postgres_version=$DO_POSTGRES_VERSION"
    -var "mongo_size=$PC_MONGO_SIZE"
    -var "mongo_version=$DO_MONGODB_VERSION"
    -var "backups_bucket=$PC_BACKUPS_BUCKET"
    -var "cluster_sso=$([ "$PC_CLUSTER_SSO" = "on" ] && echo true || echo false)"
    -var "sso_issuer_url=$([ "$PC_CLUSTER_SSO" = "on" ] && echo "https://auth.$PC_DOMAIN/realms/polyclave")"
  )
}

# Backend settings for a stack's state in Spaces, kept outside the repo.
write_backend_config() {
  local file="$PC_HOME/backend-do.hcl"
  cat > "$file" <<EOF
bucket    = "$PC_STATE_BUCKET"
endpoints = { s3 = "https://$PC_REGION.digitaloceanspaces.com" }
EOF
  printf '%s' "$file"
}

# Pins provider checksums for Windows, Linux and macOS the first time a stack is initialized,
# so the committed .terraform.lock.hcl works on every machine and in CI.
lock_providers() {
  local dir="$1"
  if ! grep -q 'h1:' "$dir/.terraform.lock.hcl" 2>/dev/null || [ "$(grep -c 'h1:' "$dir/.terraform.lock.hcl")" -lt 3 ]; then
    say "Recording provider checksums for Windows, Linux and macOS in $(basename "$dir")/.terraform.lock.hcl"
    tofu -chdir="$dir" providers lock -platform=windows_amd64 -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 >/dev/null
    echo "    Commit this file on your branch: it pins the provider exactly."
  fi
}

# tofu_version_ok MIN -> true when installed OpenTofu is MIN or newer (major.minor.patch)
tofu_version_ok() {
  local have
  have="$(tofu version 2>/dev/null | head -1 | sed -E 's/[^0-9]*([0-9]+\.[0-9]+\.[0-9]+).*/\1/')"
  [ -n "$have" ] || return 1
  [ "$(printf '%s\n%s\n' "$1" "$have" | sort -V | head -1)" = "$1" ]
}

# use_cluster -> point kubectl and helm at the DigitalOcean cluster (needs load_env first)
use_cluster() {
  [ -f "$KUBECONFIG_DO" ] || die "no $KUBECONFIG_DO. Run: bash scripts/do/30-verify-cluster.sh"
  export KUBECONFIG="$KUBECONFIG_DO"
  kubectl get --raw /readyz >/dev/null 2>&1 || die "cannot reach the cluster with $KUBECONFIG_DO."
}

# ------------------------------------------------------------------ the deployment
# load_deploy -> reads K8OR_DEPLOY (set in do.env): the path of the deployment's settings file,
# for example ~/github/polyclave/deploy/do/platform-values.yaml. Sets
#   DEPLOY_VALUES  that file          DEPLOY_DIR   the deployment's repository on this machine
#   SECRETS_DIR    its encrypted secrets (secrets.path)    ROOT_APP  the root Application (deployment.name)
load_deploy() {
  [ -n "${K8OR_DEPLOY:-}" ] || die "K8OR_DEPLOY is not set in $ENV_FILE: the path of your deployment's settings file (see examples/deploy-values.yaml)"
  DEPLOY_VALUES="${K8OR_DEPLOY/#\~/$HOME}"
  [ -f "$DEPLOY_VALUES" ] || die "K8OR_DEPLOY in $ENV_FILE: $DEPLOY_VALUES not found"
  DEPLOY_DIR="$(git -C "$(dirname "$DEPLOY_VALUES")" rev-parse --show-toplevel 2>/dev/null)" \
    || die "$DEPLOY_VALUES is not inside a Git repository"
  SECRETS_DIR="$DEPLOY_DIR/$(deploy_value secrets.path)"
  ROOT_APP="$(deploy_value deployment.name)"
  export DEPLOY_VALUES DEPLOY_DIR SECRETS_DIR ROOT_APP
}

# yaml_value FILE... PATH -> a value by dotted path from the files merged in order (later wins);
# lists print one item per line
yaml_value() {
  python3 - "$@" <<'PY'
import sys, yaml
def merge(a, b):
    if isinstance(a, dict) and isinstance(b, dict):
        return {**a, **{k: merge(a.get(k), v) for k, v in b.items()}}
    return b
v = {}
for f in sys.argv[1:-1]:
    v = merge(v, yaml.safe_load(open(f)) or {})
for part in sys.argv[-1].split("."):
    v = v[part]
print("\n".join(map(str, v)) if isinstance(v, list) else v)
PY
}

# deploy_value PATH -> a value from the deployment's settings file, for example: deploy_value domain
deploy_value() { yaml_value "$DEPLOY_VALUES" "$1"; }

# apps_value PATH -> a value of the platform's root chart (platform/apps/values.yaml) as the
# deployment sets it (its settings file wins), for example: apps_value charts.argocd.version
apps_value() {
  if [ -n "${DEPLOY_VALUES:-}" ]; then
    yaml_value "$REPO_DIR/platform/apps/values.yaml" "$DEPLOY_VALUES" "$1"
  else
    yaml_value "$REPO_DIR/platform/apps/values.yaml" "$1"
  fi
}

# run_with_timer "label" CMD... -> runs CMD with its output in a log, showing an elapsed clock;
# prints the end of the log if it fails
run_with_timer() {
  local label="$1"; shift
  local log; log="$(mktemp)"
  "$@" >"$log" 2>&1 &
  local pid=$! start=$SECONDS
  while kill -0 "$pid" 2>/dev/null; do timer "$label" $((SECONDS - start)); sleep 2; done
  if wait "$pid"; then
    printf '\r    ok    %s (%02d:%02d)        \n' "$label" $(((SECONDS - start) / 60)) $(((SECONDS - start) % 60))
    rm -f "$log"
  else
    printf '\n'; tail -20 "$log"; rm -f "$log"
    die "$label failed (output above)."
  fi
}

# ------------------------------------------------------------------ run log
# Every script that sources this file also writes its output to
# ~/.polyclave/logs/<script>-<date>-<time>.log (outside the repo). Scripts that print
# secrets set PC_NO_LOG=1 before sourcing. Questions and timers work as usual.
if [ "${PC_NO_LOG:-0}" != "1" ] && [ -z "${PC_LOG_FILE:-}" ]; then
  mkdir -p "${PC_HOME:-$HOME/.polyclave}/logs"
  PC_LOG_FILE="${PC_HOME:-$HOME/.polyclave}/logs/$(basename "${BASH_SOURCE[1]:-$0}" .sh)-$(date +%Y%m%d-%H%M%S).log"
  export PC_LOG_FILE
  exec > >(tee -a "$PC_LOG_FILE") 2>&1
  printf '# %s  %s  branch %s\n' "$(date '+%Y-%m-%d %H:%M:%S %Z')" "$(basename "${BASH_SOURCE[1]:-$0}")" \
    "$(git -C "$(dirname "${BASH_SOURCE[1]:-$0}")" branch --show-current 2>/dev/null || echo '-')" >> "$PC_LOG_FILE"
fi

# Calls the model gateway's API from inside its pod, with the gateway's master key, which never
# leaves the cluster. Usage: gateway_api METHOD PATH  (JSON body on stdin for POST).
# Prints the response body; returns non-zero on an HTTP error.
gateway_api() {
  kubectl -n models exec -i deploy/litellm -c litellm -- python3 -c '
import os, sys, urllib.request, urllib.error
method, path = sys.argv[1], sys.argv[2]
body = sys.stdin.read().encode() if method != "GET" else None
req = urllib.request.Request("http://127.0.0.1:4000" + path, data=body, method=method,
    headers={"Authorization": "Bearer " + os.environ["LITELLM_MASTER_KEY"],
             "Content-Type": "application/json"})
try:
    print(urllib.request.urlopen(req, timeout=180).read().decode())
except urllib.error.HTTPError as e:
    print(e.read().decode()); sys.exit(1)
' "$1" "$2"
}
