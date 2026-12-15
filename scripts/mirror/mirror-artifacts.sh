#!/usr/bin/env bash
# mirror-artifacts.sh  [CHANGES ghcr.io/polyclave]
# Copies every pinned platform chart (platform/apps/values.yaml) and container image
# (mirror/images.txt) into our registry: charts to ghcr.io/polyclave/charts, images to
# ghcr.io/polyclave/mirror. Shows what it will copy and asks first; AUTO_APPROVE=1 skips that.
# Never overwrites: if upstream later rebuilds a tag we already hold, our copy is kept and the
# script says so. A newer build comes in only through a new tag in mirror/images.txt.
# Safe to re-run: anything already copied is skipped. Then checks that every copy is public,
# because clusters pull without credentials.
# Changes nothing in any cluster or cloud account.
set -euo pipefail
# shellcheck source=lib-mirror.sh
. "$(dirname "$0")/lib-mirror.sh"
for c in helm crane gh python3; do need_cmd "$c"; done
python3 -c 'import yaml' 2>/dev/null || die "python3-yaml missing. Run: sudo bash scripts/admin/03-install-tools.sh"

say "Signing in to ghcr.io with your GitHub sign-in"
gh auth status --hostname github.com 2>&1 | grep -q "write:packages" \
  || die "your GitHub sign-in cannot write packages. Run: gh auth refresh --hostname github.com --scopes write:packages"
GH_USER="$(gh api user --jq .login)"
gh auth token | helm registry login ghcr.io --username "$GH_USER" --password-stdin >/dev/null 2>&1
gh auth token | crane auth login ghcr.io --username "$GH_USER" --password-stdin >/dev/null 2>&1
ok "signed in as $GH_USER"

say "Comparing with what is already mirrored (read-only)"
CHART_TODO=() IMAGE_TODO=()
while read -r _key chart version upstream; do
  if helm show chart "oci://$CHART_REPO/$chart" --version "$version" >/dev/null 2>&1; then
    ok "chart $chart $version already mirrored"
  else
    CHART_TODO+=("$chart|$version|$upstream")
    echo "    copy  chart $chart $version  from $upstream"
  fi
done < <(charts)

while read -r src; do
  dst="$(mirror_of "$src")"
  src_digest="$(crane digest "$src" 2>/dev/null)" || die "cannot read upstream image $src (wrong name or tag?)"
  if dst_digest="$(crane digest "$dst" 2>/dev/null)"; then
    if [ "$dst_digest" = "$src_digest" ]; then
      ok "image ${src#*/} already mirrored"
    else
      # Upstream rebuilt the same tag (common for security rebuilds). Our copy is the pinned,
      # tested one and stays as it is; a newer build is taken only through a new tag.
      warn "image ${src#*/} kept: upstream has since rebuilt this tag; our tested copy is unchanged"
    fi
  else
    IMAGE_TODO+=("$src")
    echo "    copy  image $src"
  fi
done < <(images)

if [ "${#CHART_TODO[@]}" -gt 0 ] || [ "${#IMAGE_TODO[@]}" -gt 0 ]; then
  cat <<EOF

This will CHANGE ghcr.io/$MIRROR_ORG: copy ${#CHART_TODO[@]} chart(s) and ${#IMAGE_TODO[@]} image(s) listed above.
Nothing existing is changed. Images are copied for every platform they publish (amd64, arm64, ...).
EOF
  if [ "${AUTO_APPROVE:-0}" != "1" ]; then
    read -r -p "Copy them? [y/N] " a
    [[ "$a" =~ ^[Yy]$ ]] || { echo "Aborted, nothing copied."; exit 0; }
  fi

  WORK="$(mktemp -d)"
  trap 'rm -rf "$WORK"' EXIT
  for item in "${CHART_TODO[@]}"; do
    IFS='|' read -r chart version upstream <<<"$item"
    say "chart $chart $version"
    if [[ "$upstream" == oci://* ]]; then
      helm pull "$upstream" --version "$version" --destination "$WORK" >/dev/null
    else
      helm pull "$chart" --repo "$upstream" --version "$version" --destination "$WORK" >/dev/null
    fi
    helm push "$WORK/$chart-$version.tgz" "oci://$CHART_REPO" >/dev/null 2>"$WORK/push.err" \
      || { cat "$WORK/push.err"; die "chart push failed: $chart $version"; }
    ok "pushed $CHART_REPO/$chart:$version"
  done
  for src in "${IMAGE_TODO[@]}"; do
    dst="$(mirror_of "$src")"
    say "image $src"
    SECONDS=0
    # registries drop connections now and then: try up to 3 times, then show crane's own error
    for attempt in 1 2 3; do
      if out="$(crane copy "$src" "$dst" 2>&1)"; then break; fi
      [ "$attempt" -lt 3 ] || { printf '%s\n' "$out" | tail -5; die "copy failed 3 times: $src"; }
      warn "attempt $attempt failed ($(printf '%s' "$out" | tail -1 | cut -c1-120)); retrying in 10 s"
      sleep 10
    done
    ok "copied to $dst in ${SECONDS}s"
  done
else
  echo
  echo "Everything is already mirrored."
fi

say "Checking that every copy is public (clusters pull without credentials)"
PRIVATE=()
while read -r _key chart version _upstream; do
  if anon helm show chart "oci://$CHART_REPO/$chart" --version "$version" >/dev/null 2>&1; then
    ok "charts/$chart is public"
  else
    PRIVATE+=("charts/$chart")
  fi
done < <(charts)
while read -r src; do
  dst="$(mirror_of "$src")"
  pkg="${dst#ghcr.io/"$MIRROR_ORG"/}"; pkg="${pkg%%:*}"
  if anon crane digest "$dst" >/dev/null 2>&1; then
    ok "$pkg is public"
  else
    PRIVATE+=("$pkg")
  fi
done < <(images)

if [ "${#PRIVATE[@]}" -gt 0 ]; then
  echo
  echo "These packages are private. New GitHub packages start private; make each one public once"
  echo "(open the link, Danger Zone > Change visibility > Public). Later versions keep the setting."
  for p in "${PRIVATE[@]}"; do
    echo "  $(package_settings_url "$p")"
  done
  die "${#PRIVATE[@]} package(s) still private. Change them, then run this script again to confirm."
fi
echo
echo "Mirror complete and public. Next: bash scripts/mirror/check-images.sh"
