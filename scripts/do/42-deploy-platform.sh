#!/usr/bin/env bash
# 42-deploy-platform.sh  [CHANGES THE CLUSTER]
# Points Argo CD at your current Git branch: creates or updates the root Application
# "polyclave-platform", which installs every platform component (platform/apps) from the
# branch you are on. Deploy from the branch, test, merge, then run this again on main.
# Checks first that the branch is pushed and that every image comes from our mirror.
# Then waits until every component is Synced and Healthy, with a timer.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd git
need_cmd jq
load_versions
load_env
use_cluster
kubectl get crd applications.argoproj.io >/dev/null 2>&1 || die "Argo CD is not installed. Run: bash scripts/do/40-install-argocd.sh"
if ls "$REPO_DIR"/platform/secrets/do/*.sops.yaml >/dev/null 2>&1; then
  kubectl -n sops-secrets-operator get secret sops-age-key >/dev/null 2>&1 \
    || die "encrypted secrets need the age key in the cluster. Run: bash scripts/do/60-setup-sops.sh"
else
  kubectl -n external-dns get secret digitalocean-dns >/dev/null 2>&1 || die "DNS secret missing. Run: bash scripts/do/41-create-dns-secret.sh"
fi

REPO_URL="$(apps_value git.repoURL)"
REVISION="${PC_GIT_REVISION:-$(git -C "$REPO_DIR" branch --show-current)}"
[ -n "$REVISION" ] || die "not on a branch. Check out the branch to deploy."

say "Checking the branch (read-only)"
[ -z "$(git -C "$REPO_DIR" status --porcelain)" ] || warn "you have uncommitted changes; Argo CD deploys only what is pushed."
git -C "$REPO_DIR" fetch --quiet origin "$REVISION" || die "branch $REVISION is not on GitHub. Push it first: git push"
LOCAL="$(git -C "$REPO_DIR" rev-parse HEAD)"
REMOTE="$(git -C "$REPO_DIR" rev-parse FETCH_HEAD)"
[ "$LOCAL" = "$REMOTE" ] || die "your branch and GitHub differ. Push (or pull) first, so Argo CD deploys what you tested."
ok "$REVISION is pushed at ${LOCAL:0:7}"

say "Checking images (read-only)"
PC_CLOUD="do" bash "$REPO_DIR/scripts/mirror/check-images.sh" >/dev/null 2>&1 \
  || die "image check failed. Run bash scripts/mirror/check-images.sh to see why (mirror first?)."
ok "every image comes from the mirror"

CURRENT="$(kubectl -n argocd get application polyclave-platform -o jsonpath='{.spec.source.targetRevision}' 2>/dev/null || true)"
cat <<EOF

This will CHANGE the cluster $CLUSTER_NAME:
  - root Application polyclave-platform: $REPO_URL, path platform/apps,
    revision $REVISION${CURRENT:+ (now: $CURRENT)}, cloud do, domain $PC_DOMAIN
Argo CD then installs or updates every component in platform/apps, argocd itself included. The first run creates a DigitalOcean load balancer (monthly charge).
EOF
confirm "Deploy?" || { echo "Aborted, nothing changed."; exit 0; }

kubectl apply -f - >/dev/null <<EOF
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: polyclave-platform
  namespace: argocd
spec:
  project: default
  destination:
    server: https://kubernetes.default.svc
    namespace: argocd
  source:
    repoURL: $REPO_URL
    targetRevision: $REVISION
    path: platform/apps
    helm:
      valuesObject:
        git:
          revision: $REVISION
        cloud: do
        domain: $PC_DOMAIN
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
EOF
ok "polyclave-platform now follows $REVISION"

# Argo CD keeps a cached copy of the repo and reports "Synced" against it, so without this it
# can look done before it has seen the latest push. Ask every application to fetch now, and
# again once the root has the new commit (the components follow the root).
SHA="$(git -C "$REPO_DIR" rev-parse HEAD)"
refresh_all() {
  kubectl -n argocd get applications -o name 2>/dev/null \
    | xargs -r -I{} kubectl -n argocd annotate {} argocd.argoproj.io/refresh=hard --overwrite >/dev/null 2>&1 || true
}
refresh_all
REFRESHED_AFTER_ROOT=0

say "Waiting for every component to be Synced and Healthy at ${SHA:0:7} (up to 20 minutes)"
SECONDS=0
while :; do
  # the API server drops a connection now and then; just try again next round
  if ! json="$(kubectl -n argocd get applications -o json 2>/dev/null)"; then
    timer "API not answering, retrying" "$SECONDS"; sleep 10; continue
  fi
  total="$(jq '.items | length' <<<"$json")"
  good="$(jq '[.items[] | select(.status.sync.status=="Synced" and .status.health.status=="Healthy")] | length' <<<"$json")"
  expected=$(( $(find "$REPO_DIR/platform/apps/templates" -name '*.yaml' | wc -l) + 1 ))
  root_rev="$(jq -r '.items[] | select(.metadata.name=="polyclave-platform") | .status.sync.revision // ""' <<<"$json")"
  if [ "$root_rev" = "$SHA" ] && [ "$REFRESHED_AFTER_ROOT" = 0 ]; then
    refresh_all; REFRESHED_AFTER_ROOT=1; sleep 10; continue
  fi
  [ "$root_rev" = "$SHA" ] && [ "$total" -ge "$expected" ] && [ "$good" -eq "$total" ] && break
  [ "$SECONDS" -ge 1200 ] && { echo; kubectl -n argocd get applications; die "not all components are healthy after 20 minutes."; }
  timer "$good of $total healthy" "$SECONDS"
  sleep 10
done
printf '\n'
kubectl -n argocd get applications
echo
echo "Platform deployed from $REVISION. Next: bash scripts/do/50-verify-platform.sh"
