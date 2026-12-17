#!/usr/bin/env bash
# argocd-ui.sh  [READ-ONLY]
# Opens the private Argo CD web page through a tunnel and prints the admin password.
# Argo CD has no public address until single sign-on arrives in Phase 3.
#   On this server:  bash scripts/do/argocd-ui.sh        (leave it running; Ctrl+C to stop)
#   On your PC:      ssh -L 8080:127.0.0.1:8080 <you>@<this server>
#   In your browser: http://localhost:8080
# From Phase 3 Argo CD is also at https://deploy.<domain> (argocd.<domain> until Phase 6.2) with Keycloak sign-in; this tunnel is the way in
# if sign-in ever breaks.
set -euo pipefail
# shellcheck disable=SC2034  # read by lib.sh
PC_NO_LOG=1   # prints the admin password: never written to a log
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
load_versions
load_env
use_cluster

PASS="$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)"
echo
echo "Argo CD user: admin"
if [ -n "$PASS" ]; then echo "Password:     $PASS"
else echo "Password:     (initial password removed; use the one you set)"; fi
echo
echo "From your PC:  ssh -L 8080:127.0.0.1:8080 $(whoami)@$(hostname -I | awk '{print $1}')"
echo "Then open:     http://localhost:8080"
echo
kubectl -n argocd port-forward --address 127.0.0.1 svc/argocd-server 8080:80
