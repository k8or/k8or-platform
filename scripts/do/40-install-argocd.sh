#!/usr/bin/env bash
# 40-install-argocd.sh  [CHANGES THE CLUSTER]
# Installs Argo CD into the cluster once, from our chart mirror, with platform/values/argocd.yaml.
# From then on Argo CD installs everything else from Git, including its own upgrades, so this
# script is run only once per cluster. Shows what it will do and asks first; AUTO_APPROVE=1 skips that.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd helm
need_cmd kubectl
load_versions
load_env
use_cluster

VERSION="$(apps_value charts.argocd.version)"
REGISTRY="$(apps_value chartRegistry)"
VALUES=(-f "$REPO_DIR/platform/values/argocd.yaml")
[ -f "$REPO_DIR/platform/values/do/argocd.yaml" ] && VALUES+=(-f "$REPO_DIR/platform/values/do/argocd.yaml")

if helm status argocd -n argocd >/dev/null 2>&1; then
  echo "Argo CD is already installed (it now upgrades itself from Git). Nothing to do."
  echo "Next: bash scripts/do/41-create-dns-secret.sh"
  exit 0
fi

cat <<EOF

This will CHANGE the cluster $CLUSTER_NAME:
  - create namespace argocd
  - install Argo CD from oci://$REGISTRY/argo-cd version $VERSION (images from our mirror)
Its web page stays private: reach it with scripts/do/argocd-ui.sh.
EOF
confirm "Install Argo CD?" || { echo "Aborted, nothing changed."; exit 0; }

run_with_timer "installing Argo CD (2 to 4 minutes)" \
  helm install argocd "oci://$REGISTRY/argo-cd" --version "$VERSION" \
    --namespace argocd --create-namespace "${VALUES[@]}" --wait --timeout 10m

kubectl -n argocd get pods
echo
echo "Argo CD is running. Next: bash scripts/do/41-create-dns-secret.sh"
