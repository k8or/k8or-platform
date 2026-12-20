# shellcheck shell=bash
# lib-mirror.sh — shared helpers for the mirror scripts. Sourced, never run directly.

MIRROR_DIR="$(cd "$(dirname "${BASH_SOURCE[1]:-$0}")" && pwd)"
REPO_DIR="$(cd "$MIRROR_DIR/../.." && pwd)"
APPS_VALUES="$REPO_DIR/platform/apps/values.yaml"
IMAGES_FILE="$REPO_DIR/mirror/images.txt"

say()  { printf '\n==> %s\n' "$*"; }
ok()   { printf '    ok    %s\n' "$*"; }
warn() { printf '    WARN  %s\n' "$*"; }
fail() { printf '    FAIL  %s\n' "$*"; FAILED=$((${FAILED:-0} + 1)); }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "$1 not found. Run: sudo bash scripts/admin/03-install-tools.sh"; }

# ------------------------------------------------------------------ the deployment
# The deployment's own charts and images are mirrored and checked with the platform's. Its
# settings file is K8OR_DEPLOY (from the environment, or from do.env); its block deployment.mirror
# names them:
#   org          the registry organization (ghcr.io/<org>/charts, ghcr.io/<org>/mirror)
#   images       its own list of upstream images, like mirror/images.txt
#   charts       a values file with its own chart pins (charts:, like platform/apps/values.yaml)
#   values       its values folder for those charts (<name>.yaml, and do/<name>.yaml)
#   localCharts  its own charts in its repository, rendered to find their images
#   apps         where its own images are built (<app>/VERSION), if not in its repository's apps/
# Without K8OR_DEPLOY, only the platform's.
DEPLOY_VALUES="${K8OR_DEPLOY:-$(sed -n 's/^K8OR_DEPLOY=//p' "${PC_HOME:-$HOME/.polyclave}/do.env" 2>/dev/null | tail -1 | tr -d '"')}"
DEPLOY_VALUES="${DEPLOY_VALUES/#\~/$HOME}"
DEPLOY_DIR=""
if [ -n "$DEPLOY_VALUES" ]; then
  [ -f "$DEPLOY_VALUES" ] || die "K8OR_DEPLOY: $DEPLOY_VALUES not found"
  DEPLOY_DIR="$(git -C "$(dirname "$DEPLOY_VALUES")" rev-parse --show-toplevel)" || die "$DEPLOY_VALUES is not in a Git repository"
fi

# deploy_mirror KEY -> deployment.mirror.KEY (lists one item per line); nothing without a deployment
deploy_mirror() {
  [ -n "$DEPLOY_VALUES" ] || return 0
  python3 - "$DEPLOY_VALUES" "$1" <<'PY'
import sys, yaml
v = ((yaml.safe_load(open(sys.argv[1])) or {}).get("deployment") or {}).get("mirror") or {}
v = v.get(sys.argv[2])
if v is not None:
    print("\n".join(map(str, v)) if isinstance(v, list) else v)
PY
}

MIRROR_ORG="${MIRROR_ORG:-$(deploy_mirror org)}"
MIRROR_ORG="${MIRROR_ORG:-polyclave}"
# shellcheck disable=SC2034  # used by the scripts that source this file
CHART_REPO="ghcr.io/$MIRROR_ORG/charts"
IMAGE_PREFIX="ghcr.io/$MIRROR_ORG/mirror"
DEPLOY_CHARTS="$(deploy_mirror charts)"
DEPLOY_IMAGES="$(deploy_mirror images)"
# shellcheck disable=SC2034  # used by check-images.sh
DEPLOY_APPS="$(deploy_mirror apps)"

# charts -> lines of "key chart version upstream": the platform's (platform/apps/values.yaml),
# then the deployment's, their keys starting with "deploy:"
charts() {
  python3 - "$APPS_VALUES" "${DEPLOY_CHARTS:+$DEPLOY_DIR/$DEPLOY_CHARTS}" <<'PY'
import sys, yaml
for prefix, f in (("", sys.argv[1]), ("deploy:", sys.argv[2])):
    if f:
        for key, c in ((yaml.safe_load(open(f)) or {}).get("charts") or {}).items():
            print(prefix + key, c["chart"], c["version"], c["upstream"])
PY
}

# images -> upstream image references from mirror/images.txt and the deployment's list
# (comments and blanks skipped)
images() {
  cat "$IMAGES_FILE" ${DEPLOY_IMAGES:+"$DEPLOY_DIR/$DEPLOY_IMAGES"} | grep -vE '^[[:space:]]*(#|$)' | awk '{print $1}' | sort -u
}

# mirror_of IMAGE -> our copy: drop the registry host, put it under IMAGE_PREFIX
mirror_of() { printf '%s/%s\n' "$IMAGE_PREFIX" "${1#*/}"; }

# anon CMD... -> run with empty credentials, to test what the public (and a cluster) can pull
anon() {
  local d; d="$(mktemp -d)"
  DOCKER_CONFIG="$d" HELM_REGISTRY_CONFIG="$d/config.json" "$@"
  local rc=$?; rm -rf "$d"; return $rc
}

# package_settings_url NAME -> GitHub page where the package's visibility is changed
package_settings_url() {
  printf 'https://github.com/orgs/%s/packages/container/%s/settings\n' "$MIRROR_ORG" "${1//\//%2F}"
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
