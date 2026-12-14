#!/usr/bin/env bash
# 62-keycloak-breakglass.sh
# Emergency access to Keycloak when normal sign-in cannot fix the problem: every admin locked out,
# a lost passkey, a broken sign-in flow. Opens a shell inside the Keycloak pod, signed in to the
# master realm as the bootstrap admin, with kcadm.sh ready. No browser, no tunnel, no public route.
#
#   bash scripts/do/62-keycloak-breakglass.sh          emergency shell (asks for a reason)
#   bash scripts/do/62-keycloak-breakglass.sh rotate   new bootstrap admin password (CHANGES Keycloak
#                                                      and the encrypted secret file; required after every use)
#   bash scripts/do/62-keycloak-breakglass.sh first-password
#                                                      READ-ONLY: the first administrator's one-time password,
#                                                      needed once, on a new install
#
# The shell itself changes nothing until you type a command in it.
# Every use is recorded in ~/.polyclave/logs/breakglass.log. Procedure: docs/admin/README.md.
set -euo pipefail
# shellcheck disable=SC2034  # read by lib.sh
PC_NO_LOG=1   # handles the bootstrap admin password: the normal run log is off; uses are recorded below
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd sops
need_cmd python3
load_versions
load_env
use_cluster
export SOPS_AGE_KEY_FILE="$PC_HOME/age.key"
RECORD="$PC_HOME/logs/breakglass.log"
mkdir -p "$PC_HOME/logs"
MODE="${1:-shell}"
stamp() { date '+%Y-%m-%d %H:%M:%S %Z'; }

# The bootstrap admin login as the cluster has it now (decrypted by sops-secrets-operator)
kc_user() { kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.username}' | base64 -d; }
kc_pass() { kubectl -n keycloak get secret keycloak-bootstrap-admin -o jsonpath='{.data.password}' | base64 -d; }
kubectl -n keycloak get pod keycloak-0 >/dev/null 2>&1 || die "keycloak-0 is not running."

case "$MODE" in
  shell)
    read -r -p "Reason for using break-glass (recorded): " reason
    [ -n "$reason" ] || die "a reason is required."
    printf '%s  %s  shell-opened  %s\n' "$(stamp)" "$(whoami)" "$reason" >> "$RECORD"
    cat <<'HELP'

Break-glass shell: kcadm.sh is signed in to the master realm. Type exit to leave.
Find a user's id first:   kcadm.sh get users -r polyclave -q username=<name> --fields id,username,enabled
Common fixes (all in realm polyclave):
  unlock after failed sign-ins   kcadm.sh delete attack-detection/brute-force/users/<id> -r polyclave
  list a user's credentials      kcadm.sh get users/<id>/credentials -r polyclave
  remove a lost passkey          kcadm.sh delete users/<id>/credentials/<credential-id> -r polyclave
                                 (they register a new one at their next sign-in: do this only when
                                  they are ready to sign in right away, and confirm it is really them)
  one-time password              kcadm.sh set-password -r polyclave --username <name> --new-password '<pw>' --temporary
  disable an account             kcadm.sh update users/<id> -r polyclave -s enabled=false
After you exit: bash scripts/do/62-keycloak-breakglass.sh rotate   (required after every use)

HELP
    kubectl -n keycloak exec -it keycloak-0 -- env KC_U="$(kc_user)" KC_P="$(kc_pass)" bash -c '
      cfg=/tmp/kcadm-breakglass.config
      /opt/keycloak/bin/kcadm.sh config credentials --config "$cfg" --server http://localhost:8080 \
        --realm master --user "$KC_U" --password "$KC_P" >/dev/null || exit 1
      unset KC_U KC_P
      printf "%s\n" \
        "kcadm.sh() { /opt/keycloak/bin/kcadm.sh \"\$@\" --config $cfg; }" \
        "trap \"rm -f $cfg /tmp/breakglass.rc\" EXIT" \
        "PS1=\"break-glass> \"" > /tmp/breakglass.rc
      exec bash --rcfile /tmp/breakglass.rc -i' || true
    printf '%s  %s  shell-closed\n' "$(stamp)" "$(whoami)" >> "$RECORD"
    echo
    echo "Recorded in $RECORD."
    echo "Now run: bash scripts/do/62-keycloak-breakglass.sh rotate"
    ;;

  rotate)
    cat <<'EOF'

This will CHANGE:
  - platform/secrets/do/keycloak.sops.yaml: a new bootstrap admin password (encrypted)
  - Keycloak: the master realm admin's password, set to that new value now
Then you commit and push, so the cluster secret (used by keycloak-config-cli) matches.
EOF
    confirm "Rotate the bootstrap admin password?" || { echo "Aborted, nothing changed."; exit 0; }
    OLD_USER="$(kc_user)"
    OLD_PASS="$(kc_pass)"
    AUTO_APPROVE=1 ROTATE=keycloak-bootstrap-admin.password bash "$SCRIPT_DIR/61-write-secrets.sh" >/dev/null
    NEW="$(sops --decrypt "$REPO_DIR/platform/secrets/do/keycloak.sops.yaml" | python3 -c '
import sys, yaml
doc = yaml.safe_load(sys.stdin)
t = next(t for t in doc["spec"]["secretTemplates"] if t["name"] == "keycloak-bootstrap-admin")
print(t["stringData"]["password"])')"
    kubectl -n keycloak exec -i keycloak-0 -- env KC_U="$OLD_USER" KC_P="$OLD_PASS" KC_NEW="$NEW" bash -c '
      cfg=/tmp/kcadm-rotate.config
      trap "rm -f $cfg" EXIT
      /opt/keycloak/bin/kcadm.sh config credentials --config "$cfg" --server http://localhost:8080 \
        --realm master --user "$KC_U" --password "$KC_P" >/dev/null &&
      /opt/keycloak/bin/kcadm.sh set-password --config "$cfg" -r master --username "$KC_U" --new-password "$KC_NEW"' \
      || die "Keycloak did not accept the change. Undo the file change with: git checkout platform/secrets/do/keycloak.sops.yaml"
    printf '%s  %s  rotated-bootstrap-password\n' "$(stamp)" "$(whoami)" >> "$RECORD"
    ok "new bootstrap admin password set in Keycloak and written to the repo (encrypted)"
    cat <<'EOF'

Now commit and push it on your current branch:
  git add platform/secrets/do/keycloak.sops.yaml
  git commit -m "Rotate Keycloak bootstrap admin password"
  git push
EOF
    ;;

  first-password)
    printf '%s  %s  first-password-shown\n' "$(stamp)" "$(whoami)" >> "$RECORD"
    user="$(python3 -c 'import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))["admin"]["username"])' "$REPO_DIR/platform/charts/identity/values.yaml")"
    pw="$(kubectl -n keycloak get secret keycloak-realm -o jsonpath='{.data.admin-first-password}' | base64 -d)"
    cat <<EOF

First sign-in at https://argocd.$PC_DOMAIN (Log in via Keycloak):
  username        $user
  first password  $pw
Keycloak then asks for your own password and to register your passkey or security key.
This password works only until that first sign-in. Recorded in $RECORD.
EOF
    ;;

  *) die "usage: $0 [shell|rotate|first-password]" ;;
esac
