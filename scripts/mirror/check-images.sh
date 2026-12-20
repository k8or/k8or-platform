#!/usr/bin/env bash
# check-images.sh  [READ-ONLY]
# Renders every platform chart from our registry with our values, exactly as Argo CD will,
# and checks that every container image it would run comes from our mirror and is listed
# in mirror/images.txt. Catches a chart upgrade that brings in an image we have not mirrored.
# With a deployment (K8OR_DEPLOY, see lib-mirror.sh), its own charts and images are checked too.
# Pulls charts anonymously, like the cluster does. Changes nothing anywhere.
set -euo pipefail
# shellcheck source=lib-mirror.sh
. "$(dirname "$0")/lib-mirror.sh"
for c in helm kubectl python3 crane; do need_cmd "$c"; done
FAILED=0
CLOUD="${PC_CLOUD:-do}"
VALUES="$REPO_DIR/platform/values"

# chart key -> app name used for its values files: camelCase to kebab-case
# (envoyGateway -> envoy-gateway, sopsSecretsOperator -> sops-secrets-operator)
app_name() { printf '%s\n' "$1" | sed -E 's/([A-Z])/-\L\1/g'; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
EXPECTED="$WORK/expected"
while read -r src; do mirror_of "$src"; done < <(images) | sort -u > "$EXPECTED"

say "Rendering charts (read-only)"
while read -r key chart version _upstream; do
  vals="$VALUES"
  case "$key" in deploy:*) key="${key#deploy:}"; vals="$DEPLOY_DIR/$(deploy_mirror values)" ;; esac
  app="$(app_name "$key")"
  args=(-f "$vals/$app.yaml")
  [ -f "$vals/$CLOUD/$app.yaml" ] && args+=(-f "$vals/$CLOUD/$app.yaml")
  [ "$app" = "external-dns" ] && args+=(--set "domainFilters[0]=example.com")
  # --skip-tests: Argo CD never runs Helm test hooks, so their images are not ours to mirror
  if anon helm template "$app" "oci://$CHART_REPO/$chart" --version "$version" "${args[@]}" --skip-tests > "$WORK/$app.yaml" 2>"$WORK/$app.err"; then
    ok "$chart $version"
  else
    fail "$chart $version did not render: $(tail -1 "$WORK/$app.err")"
  fi
done < <(charts)
# the platform's own charts, then the deployment's
while read -r dir; do
  [ -n "$dir" ] || continue
  name="$(basename "$dir")"
  helm template "$name" "$dir" --set cloud="$CLOUD" > "$WORK/local-$name.yaml" \
    && ok "${dir#"$(dirname "$REPO_DIR")"/}" || fail "${dir#"$(dirname "$REPO_DIR")"/} did not render"
done < <(for c in cluster-console gateway hello identity models ratelimit; do echo "$REPO_DIR/platform/charts/$c"; done
         deploy_mirror localCharts | sed "s|^|$DEPLOY_DIR/|")

for kz in "$REPO_DIR"/platform/vendor/*/kustomization.yaml; do
  d="$(dirname "$kz")"
  kubectl kustomize "$d" > "$WORK/vendor-$(basename "$d").yaml" \
    && ok "platform/vendor/$(basename "$d")" || fail "platform/vendor/$(basename "$d") did not build"
done

say "Images the platform would run"
# image: lines in manifests, plus the Envoy proxy image inside Envoy Gateway's config
grep -hoE '^[[:space:]-]*image:[[:space:]]*"?[^"[:space:]]+' "$WORK"/*.yaml \
  | sed -E 's/.*image:[[:space:]]*"?//' > "$WORK/found.raw"
# images named in operator settings (for example the Keycloak image the operator starts)
grep -hoE '(value|image):[[:space:]]*"?(quay\.io|docker\.io|ghcr\.io|registry\.k8s\.io|public\.ecr\.aws|ecr-public\.aws\.com)/[^"[:space:]]+:[^"[:space:]]+' "$WORK"/*.yaml \
  | sed -E 's/^(value|image):[[:space:]]*"?//' >> "$WORK/found.raw"
sort -u "$WORK/found.raw" > "$WORK/found"
while read -r img; do
  # images we build ourselves: ghcr.io/<org>/<app>:<apps/<app>/VERSION>, published by CI
  # (apps/ in this repository or in the deployment's)
  own="${img#ghcr.io/$MIRROR_ORG/}"; own_app="${own%%:*}"; own_tag="${own#*:}"
  ver=""
  for d in "$REPO_DIR/apps" ${DEPLOY_DIR:+"$DEPLOY_DIR/apps"} ${DEPLOY_APPS:+"$DEPLOY_DIR/$DEPLOY_APPS"}; do
    [ -f "$d/$own_app/VERSION" ] && { ver="$d/$own_app/VERSION"; break; }
  done
  if [[ "$img" == "ghcr.io/$MIRROR_ORG/"* && "$own_app" != mirror/* && -n "$ver" ]]; then
    if [ "$own_tag" != "$(cat "$ver")" ]; then
      fail "$img does not match apps/$own_app/VERSION ($(cat "$ver"))"
    elif anon crane digest "$img" >/dev/null 2>&1; then
      ok "$img (built from apps/$own_app, published and public)"
    else
      fail "$img is not published or not public yet (CI: .github/workflows/$own_app-image.yml)"
    fi
  elif [[ "$img" != "$IMAGE_PREFIX/"* ]]; then
    fail "$img does not come from our mirror"
  elif ! grep -qx "$img" "$EXPECTED"; then
    fail "$img is not in mirror/images.txt${DEPLOY_IMAGES:+ or in the deployment list $DEPLOY_IMAGES}"
  else
    ok "$img"
  fi
done < "$WORK/found"

echo
[ "$FAILED" -eq 0 ] && echo "Every image comes from the mirror and is listed." || die "$FAILED problem(s) found."
