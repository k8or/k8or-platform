#!/usr/bin/env bash
# 60-setup-sops.sh  [CHANGES THE CLUSTER and ONE REPO FILE]
# Sets up encrypted secrets in Git (SOPS with an age key):
#   - creates your age key at ~/.polyclave/age.key if you have none (the private half never leaves
#     this server and your password manager)
#   - writes .sops.yaml in the repo: which files are encrypted, and with which public key
#   - puts the private key into the cluster as the secret sops-age-key, so sops-secrets-operator
#     can decrypt platform/secrets/<cloud>/ inside the cluster
# Shows what it will do and asks first; AUTO_APPROVE=1 skips that. Safe to re-run.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd age-keygen
need_cmd sops
need_cmd kubectl
load_versions
load_env
use_cluster

AGE_KEY="$PC_HOME/age.key"
SOPS_CONFIG="$REPO_DIR/.sops.yaml"
NEW_KEY=no
[ -f "$AGE_KEY" ] || NEW_KEY=yes

cat <<EOF

This will CHANGE:
EOF
[ "$NEW_KEY" = yes ] && echo "  - this server: create a new age key at $AGE_KEY (readable only by you)"
cat <<EOF
  - the repo: write .sops.yaml (commit it on your branch)
  - the cluster $CLUSTER_NAME: create namespace sops-secrets-operator and the secret sops-age-key
EOF
confirm "Go ahead?" || { echo "Aborted, nothing changed."; exit 0; }

if [ "$NEW_KEY" = yes ]; then
  (umask 077; age-keygen -o "$AGE_KEY" 2>/dev/null)
  ok "created $AGE_KEY"
else
  ok "using your existing key $AGE_KEY"
fi
PUBLIC_KEY="$(age-keygen -y "$AGE_KEY")"

cat > "$SOPS_CONFIG" <<EOF
# SOPS settings: every file named *.sops.yaml under platform/secrets/ is encrypted for this
# age public key. Only the values under data and stringData are encrypted, so names and
# structure stay readable in reviews. The private key is never in Git (scripts/do/60-setup-sops.sh).
creation_rules:
  - path_regex: platform/secrets/.*\.sops\.yaml$
    encrypted_regex: ^(data|stringData)$
    age: $PUBLIC_KEY
EOF
ok "wrote .sops.yaml (public key ${PUBLIC_KEY:0:16}...)"

kubectl create namespace sops-secrets-operator --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n sops-secrets-operator create secret generic sops-age-key --from-file=keys.txt="$AGE_KEY" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
ok "secret sops-age-key in namespace sops-secrets-operator"

cat <<EOF

Do this now: save the whole content of $AGE_KEY in your password manager (cat it to see it).
Without it, nobody can read or change the encrypted secrets, and a new cluster cannot decrypt them.

Next: bash scripts/do/61-write-secrets.sh
EOF
