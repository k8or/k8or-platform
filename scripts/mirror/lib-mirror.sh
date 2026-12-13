# shellcheck shell=bash
# lib-mirror.sh — shared helpers for the mirror scripts. Sourced, never run directly.

MIRROR_DIR="$(cd "$(dirname "${BASH_SOURCE[1]:-$0}")" && pwd)"
REPO_DIR="$(cd "$MIRROR_DIR/../.." && pwd)"
APPS_VALUES="$REPO_DIR/platform/apps/values.yaml"
IMAGES_FILE="$REPO_DIR/mirror/images.txt"
MIRROR_ORG="${MIRROR_ORG:-polyclave}"
# shellcheck disable=SC2034  # used by the scripts that source this file
CHART_REPO="ghcr.io/$MIRROR_ORG/charts"
IMAGE_PREFIX="ghcr.io/$MIRROR_ORG/mirror"

say()  { printf '\n==> %s\n' "$*"; }
ok()   { printf '    ok    %s\n' "$*"; }
warn() { printf '    WARN  %s\n' "$*"; }
fail() { printf '    FAIL  %s\n' "$*"; FAILED=$((${FAILED:-0} + 1)); }
die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "$1 not found. Run: sudo bash scripts/admin/03-install-tools.sh"; }

# charts -> lines of "key chart version upstream" from platform/apps/values.yaml
charts() {
  python3 - "$APPS_VALUES" <<'PY'
import sys, yaml
v = yaml.safe_load(open(sys.argv[1]))
for key, c in v["charts"].items():
    print(key, c["chart"], c["version"], c["upstream"])
PY
}

# images -> upstream image references from mirror/images.txt (comments and blanks skipped)
images() { grep -vE '^[[:space:]]*(#|$)' "$IMAGES_FILE" | awk '{print $1}'; }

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
