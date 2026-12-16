#!/usr/bin/env bash
# 30-verify-cluster.sh  [READ-ONLY in DigitalOcean; writes ~/.polyclave/kubeconfig-do on this machine]
# Phase 1 exit test: every node Ready, on the pinned Kubernetes minor, and PostgreSQL online.
# Leaves your usual ~/.kube/config untouched.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd doctl
need_cmd kubectl
load_versions
load_env
FAILED=0
CLUSTER="$CLUSTER_NAME"
MIN_NODES="$PC_NODE_MIN"
WAIT_LIMIT=900   # seconds

say "Cluster credentials"
doctl kubernetes cluster get "$CLUSTER" --format Name --no-header >/dev/null 2>&1 \
  || die "cluster $CLUSTER not found. Run 20-plan-cluster.sh and 21-apply-cluster.sh first."
KUBECONFIG="$KUBECONFIG_DO" doctl kubernetes cluster kubeconfig save "$CLUSTER" --set-current-context --type token >/dev/null  # token sign-in, also when cluster SSO is on
chmod 600 "$KUBECONFIG_DO" 2>/dev/null || true
export KUBECONFIG="$KUBECONFIG_DO"
ok "saved to $KUBECONFIG_DO (it signs in through doctl, so it does not expire)"

say "Waiting for at least $MIN_NODES nodes to be Ready (up to $((WAIT_LIMIT / 60)) minutes)"
SECONDS=0
while :; do
  ready="$(kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"' | wc -l | tr -d ' ')"
  [ "$ready" -ge "$MIN_NODES" ] && break
  [ "$SECONDS" -ge "$WAIT_LIMIT" ] && { echo; die "only $ready node(s) Ready after $((WAIT_LIMIT / 60)) minutes."; }
  timer "$ready of $MIN_NODES Ready" "$SECONDS"
  sleep 5
done
printf '\n'
kubectl get nodes -o wide
echo

say "Exit test"
not_ready="$(kubectl get nodes --no-headers | awk '$2!="Ready"' | wc -l | tr -d ' ')"
[ "$not_ready" -eq 0 ] && ok "every node is Ready" || fail "$not_ready node(s) not Ready"

server="$(kubectl get nodes -o jsonpath='{.items[0].status.nodeInfo.kubeletVersion}' | sed -E 's/^v([0-9]+\.[0-9]+).*/\1/')"
[ "$server" = "$K8S_MINOR_DO" ] && ok "Kubernetes $server matches K8S_MINOR_DO" || fail "Kubernetes is $server, versions.lock says $K8S_MINOR_DO"

bad_pods="$(kubectl get pods -n kube-system --no-headers | awk '$3!="Running" && $3!="Completed"' | wc -l | tr -d ' ')"
[ "$bad_pods" -eq 0 ] && ok "all kube-system pods are Running" || fail "$bad_pods kube-system pod(s) not Running"

pg="$(doctl databases list --format Name,Status --no-header | awk -v n="$PG_NAME" '$1==n{print $2}')"
[ "$pg" = "online" ] && ok "PostgreSQL $PG_NAME is online" || fail "PostgreSQL $PG_NAME status: ${pg:-not found}"
mongo="$(doctl databases list --format Name,Status --no-header | awk -v n="$MONGO_NAME" '$1==n{print $2}')"
[ "$mongo" = "online" ] && ok "MongoDB $MONGO_NAME is online" || fail "MongoDB $MONGO_NAME status: ${mongo:-not found}"

echo
if [ "$FAILED" -eq 0 ]; then
  echo "Phase 1 exit test: PASS"
  echo "To use kubectl yourself in this shell: source scripts/do/use-cluster.sh"
else
  die "Phase 1 exit test: $FAILED check(s) failed."
fi
