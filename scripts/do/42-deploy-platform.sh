#!/usr/bin/env bash
# 42-deploy-platform.sh  [CHANGES THE CLUSTER]
# Points Argo CD at the platform and your deployment: creates or updates the root Application
# (deployment.name in your settings file, K8OR_DEPLOY in do.env). It reads two sources:
#   - this repository's platform/apps, at the branch this repository is on
#   - your deployment's settings file, at the branch your deployment repository is on; its
#     secrets and its applications that live in the same repository follow that branch too
# Deploy from branches, test, merge, then run this again on main in both repositories.
# Checks first that both branches are pushed and that every image comes from our mirror.
# Refuses to touch a root that still reads one repository (the layout before the deployment
# had its own settings file): moving that one needs pruning paused first.
# Then waits until every Application is Synced and Healthy, with a timer.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd git
need_cmd jq
need_cmd python3
load_versions
load_env
use_cluster
kubectl get crd applications.argoproj.io >/dev/null 2>&1 || die "Argo CD is not installed. Run: bash scripts/do/40-install-argocd.sh"
if ls "$SECRETS_DIR"/*.sops.yaml >/dev/null 2>&1; then
  kubectl -n sops-secrets-operator get secret sops-age-key >/dev/null 2>&1 \
    || die "encrypted secrets need the age key in the cluster. Run: bash scripts/do/60-setup-sops.sh"
else
  kubectl -n external-dns get secret digitalocean-dns >/dev/null 2>&1 || die "DNS secret missing. Run: bash scripts/do/41-create-dns-secret.sh"
fi

# branch_of DIR [BRANCH] -> "branch sha" of DIR, after checking it is pushed as it is here
branch_of() {
  local dir="$1" rev local_sha remote
  rev="${2:-$(git -C "$dir" branch --show-current)}"
  [ -n "$rev" ] || die "$(basename "$dir") is not on a branch. Check out the branch to deploy."
  [ -z "$(git -C "$dir" status --porcelain -- . ':!*.sops.yaml')" ] || warn "$(basename "$dir") has uncommitted changes; Argo CD deploys only what is pushed." >&2
  git -C "$dir" fetch --quiet origin "$rev" || die "branch $rev of $(basename "$dir") is not on GitHub. Push it first: git push"
  local_sha="$(git -C "$dir" rev-parse HEAD)"; remote="$(git -C "$dir" rev-parse FETCH_HEAD)"
  [ "$local_sha" = "$remote" ] || die "$(basename "$dir") and GitHub differ on $rev. Push (or pull) first, so Argo CD deploys what you tested."
  printf '%s %s\n' "$rev" "$local_sha"
}

say "Checking the branches (read-only)"
PLATFORM_REF="$(branch_of "$REPO_DIR" "${K8OR_PLATFORM_REVISION:-}")"
DEPLOY_REF="$(branch_of "$DEPLOY_DIR" "${K8OR_DEPLOY_REVISION:-}")"
read -r PLATFORM_REV PLATFORM_SHA <<<"$PLATFORM_REF"
read -r DEPLOY_REV DEPLOY_SHA <<<"$DEPLOY_REF"
ok "platform: $(basename "$REPO_DIR") $PLATFORM_REV at ${PLATFORM_SHA:0:7}"
ok "deployment: $(basename "$DEPLOY_DIR") $DEPLOY_REV at ${DEPLOY_SHA:0:7}"

say "Checking images (read-only)"
K8OR_DEPLOY="$DEPLOY_VALUES" PC_CLOUD="do" bash "$REPO_DIR/scripts/mirror/check-images.sh" >/dev/null 2>&1 \
  || die "image check failed. Run bash scripts/mirror/check-images.sh to see why (mirror first?)."
ok "every image comes from the mirror"

# The root Application, built from the platform's values and the deployment's settings. Its own
# values override only which branch each source is deployed from, and only where that differs from
# the settings file: everything else (paths, secrets, applications, sites) is read from the file,
# so a change to the settings takes effect on push, with nothing kept here that could go stale.
ROOT_JSON="$(python3 - "$REPO_DIR/platform/apps/values.yaml" "$DEPLOY_VALUES" "${DEPLOY_VALUES#"$DEPLOY_DIR"/}" \
  "$PLATFORM_REV" "$DEPLOY_REV" "$ROOT_APP" <<'PY'
import json, sys, yaml
platform_values, deploy_file, deploy_rel, prev, drev, name = sys.argv[1:]
pv = yaml.safe_load(open(platform_values))
dep = yaml.safe_load(open(deploy_file))
mine = dep["deployment"]["repoURL"]
over = {"git": {"revision": prev}}
sec = dep.get("secrets") or {}
if sec.get("repoURL") == mine and sec.get("revision", "main") != drev:
    over["secrets"] = {"revision": drev}
apps, changed = [], False
for a in dep.get("applications") or []:
    a = json.loads(json.dumps(a))
    if a.get("repoURL") == mine and a.get("revision", "main") != drev:
        a["revision"] = drev
        if isinstance(a.get("valuesObject", {}).get("git"), dict):
            a["valuesObject"]["git"]["revision"] = drev
        changed = True
    apps.append(a)
if changed:   # a list is replaced whole, so only then the full list, with the branch set
    over["applications"] = apps
print(json.dumps({
    "apiVersion": "argoproj.io/v1alpha1", "kind": "Application",
    "metadata": {"name": name, "namespace": "argocd"},
    "spec": {
        "project": "default",
        "destination": {"server": "https://kubernetes.default.svc", "namespace": "argocd"},
        "sources": [
            {"repoURL": pv["git"]["repoURL"], "targetRevision": prev, "path": "platform/apps",
             "helm": {"valueFiles": [f"$values/{deploy_rel}"], "valuesObject": over}},
            {"repoURL": mine, "targetRevision": drev, "ref": "values"},
        ],
        "syncPolicy": {"automated": {"prune": True, "selfHeal": True}},
    }}))
PY
)"

CURRENT="$(kubectl -n argocd get application "$ROOT_APP" -o json 2>/dev/null || true)"
if [ -n "$CURRENT" ]; then
  jq -e '.spec.sources' <<<"$CURRENT" >/dev/null \
    || die "the root Application $ROOT_APP still reads one repository. Moving it needs pruning paused first, or Argo CD would delete the applications it no longer lists."
  kubectl -n argocd annotate application "$ROOT_APP" argocd.argoproj.io/refresh=hard --overwrite >/dev/null
  sleep 5
  PENDING="$(kubectl -n argocd get application "$ROOT_APP" -o json | jq -r '[.status.resources[]? | select(.requiresPruning) | "\(.kind)/\(.name)"] | join(", ")')"
  [ -z "$PENDING" ] || die "the root $ROOT_APP would delete: $PENDING. Nothing changed."
fi
cat <<EOF

This will CHANGE the cluster $CLUSTER_NAME:
  - root Application $ROOT_APP: the platform from $(apps_value git.repoURL) platform/apps at $PLATFORM_REV,
    settings from $(deploy_value deployment.repoURL) ${DEPLOY_VALUES#"$DEPLOY_DIR"/} at $DEPLOY_REV, domain $PC_DOMAIN
Argo CD then installs or updates every platform part and your applications, Argo CD itself included.
The first run creates a DigitalOcean load balancer (monthly charge).
EOF
confirm "Deploy?" || { echo "Aborted, nothing changed."; exit 0; }

if [ -n "$CURRENT" ]; then
  # a merge patch, so Argo CD updating the object meanwhile cannot make it fail: sets what the root
  # reads and how it syncs, removes a single-repository source and an old kubectl apply record
  # a merge patch keeps keys it does not mention, so the root's sources are replaced whole (a list),
  # which also drops any older copy of the settings from its values
  PATCH="$(jq -c '{metadata: {annotations: {"kubectl.kubernetes.io/last-applied-configuration": null}},
       spec: (.spec + {source: null})}' <<<"$ROOT_JSON")"
  kubectl -n argocd patch application "$ROOT_APP" --type=merge -p "$PATCH" >/dev/null
else
  kubectl create -f - >/dev/null <<<"$ROOT_JSON"
fi
ok "$ROOT_APP follows the platform at $PLATFORM_REV and the deployment at $DEPLOY_REV"

# Argo CD keeps a cached copy of each repository and reports "Synced" against it, so without this
# it can look done before it has seen the latest push. Ask every application to fetch now, and
# again once the root has the new commits (the others follow the root).
refresh_all() {
  kubectl -n argocd get applications -o name 2>/dev/null \
    | xargs -r -I{} kubectl -n argocd annotate {} argocd.argoproj.io/refresh=hard --overwrite >/dev/null 2>&1 || true
}
refresh_all
REFRESHED_AFTER_ROOT=0
WANT="[\"$PLATFORM_SHA\",\"$DEPLOY_SHA\"]"

say "Waiting for every Application to be Synced and Healthy at ${PLATFORM_SHA:0:7} and ${DEPLOY_SHA:0:7} (up to 20 minutes)"
SECONDS=0
while :; do
  # the API server drops a connection now and then; just try again next round
  if ! json="$(kubectl -n argocd get applications -o json 2>/dev/null)"; then
    timer "API not answering, retrying" "$SECONDS"; sleep 10; continue
  fi
  total="$(jq '.items | length' <<<"$json")"
  good="$(jq '[.items[] | select(.status.sync.status=="Synced" and .status.health.status=="Healthy")] | length' <<<"$json")"
  at_head="$(jq --arg n "$ROOT_APP" --argjson w "$WANT" '[.items[] | select(.metadata.name==$n) | (.status.sync.revisions // [])[0:2] == $w] | any' <<<"$json")"
  missing="$(jq --arg n "$ROOT_APP" '([.items[].metadata.name]) as $have
    | [.items[] | select(.metadata.name==$n) | .status.resources[]? | select(.kind=="Application") | .name
       | select(. as $x | $have | index($x) | not)] | length' <<<"$json")"
  if [ "$at_head" = true ] && [ "$REFRESHED_AFTER_ROOT" = 0 ]; then
    refresh_all; REFRESHED_AFTER_ROOT=1; sleep 10; continue
  fi
  [ "$at_head" = true ] && [ "$missing" = 0 ] && [ "$good" -eq "$total" ] && break
  [ "$SECONDS" -ge 1200 ] && { echo; kubectl -n argocd get applications; die "not all Applications are healthy after 20 minutes."; }
  timer "$good of $total healthy" "$SECONDS"
  sleep 10
done
printf '\n'
kubectl -n argocd get applications
echo
echo "Deployed: the platform from $PLATFORM_REV, the deployment from $DEPLOY_REV. Next: bash scripts/do/50-verify-platform.sh"
