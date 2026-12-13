#!/usr/bin/env bash
# check-images.sh  [READ-ONLY]
# Renders every platform chart from our registry with our values, exactly as Argo CD will,
# and checks that every container image it would run comes from our mirror and is listed
# in mirror/images.txt. Catches a chart upgrade that brings in an image we have not mirrored.
# Pulls charts anonymously, like the cluster does. Changes nothing anywhere.
set -euo pipefail
# shellcheck source=lib-mirror.sh
. "$(dirname "$0")/lib-mirror.sh"
for c in helm python3; do need_cmd "$c"; done
FAILED=0
CLOUD="${PC_CLOUD:-do}"
VALUES="$REPO_DIR/platform/values"

# chart key -> app name used for its values files
app_name() {
  case "$1" in
    argocd) echo argocd ;; envoyGateway) echo envoy-gateway ;;
    certManager) echo cert-manager ;; externalDns) echo external-dns ;;
    *) echo "$1" ;;
  esac
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
EXPECTED="$WORK/expected"
while read -r src; do mirror_of "$src"; done < <(images) | sort -u > "$EXPECTED"

say "Rendering charts (read-only)"
while read -r key chart version _upstream; do
  app="$(app_name "$key")"
  args=(-f "$VALUES/$app.yaml")
  [ -f "$VALUES/$CLOUD/$app.yaml" ] && args+=(-f "$VALUES/$CLOUD/$app.yaml")
  [ "$app" = "external-dns" ] && args+=(--set "domainFilters[0]=example.com")
  if anon helm template "$app" "oci://$CHART_REPO/$chart" --version "$version" "${args[@]}" > "$WORK/$app.yaml" 2>"$WORK/$app.err"; then
    ok "$chart $version"
  else
    fail "$chart $version did not render: $(tail -1 "$WORK/$app.err")"
  fi
done < <(charts)
for local_chart in gateway hello; do
  helm template "$local_chart" "$REPO_DIR/platform/charts/$local_chart" --set cloud="$CLOUD" > "$WORK/$local_chart.yaml" \
    && ok "platform/charts/$local_chart" || fail "platform/charts/$local_chart did not render"
done

say "Images the platform would run"
# image: lines in manifests, plus the Envoy proxy image inside Envoy Gateway's config
grep -hoE '^[[:space:]-]*image:[[:space:]]*"?[^"[:space:]]+' "$WORK"/*.yaml \
  | sed -E 's/.*image:[[:space:]]*"?//' | sort -u > "$WORK/found"
while read -r img; do
  if [[ "$img" != "$IMAGE_PREFIX/"* ]]; then
    fail "$img does not come from our mirror"
  elif ! grep -qx "$img" "$EXPECTED"; then
    fail "$img is not in mirror/images.txt"
  else
    ok "$img"
  fi
done < "$WORK/found"

echo
[ "$FAILED" -eq 0 ] && echo "Every image comes from the mirror and is listed." || die "$FAILED problem(s) found."
