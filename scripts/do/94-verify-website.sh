#!/usr/bin/env bash
# 94-verify-website.sh [--dns]  [READ-ONLY]
# Phase 7.3 exit test: the public website at <domain> runs on the platform (ADR 0025).
# - Argo CD deploys it from the private website repository: application Synced and Healthy,
#   its pods ready, nginx from our mirror
# - The Gateway has a listener and a certificate for <domain> itself (apex-tls), and the
#   wildcard certificate is still ready
# - Through the Gateway (asked directly, so this works before DNS points here): every page the
#   home page links to answers 200, clean addresses work (/about), any other address gets the
#   site's own "not found" page with 404, which never shows the address asked for; the security
#   headers are on every answer; plain HTTP and www.<domain> are sent to https://<domain>/
# - With --dns: the zone's own name server already gives the Gateway's address for <domain> and
#   www.<domain> (after scripts/do/68-website-dns.sh); without it, DNS is only reported. What a
#   public resolver still has cached is always only reported
# Prints checks only.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd doctl
need_cmd jq
need_cmd curl
load_versions
load_env
use_cluster
FAILED=0   # counted by fail() in lib.sh
WANT_DNS=0; [ "${1:-}" = "--dns" ] && WANT_DNS=1
D="$PC_DOMAIN"
LB_NAME="$(python3 -c 'import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))["do"]["loadBalancerName"])' "$REPO_DIR/platform/charts/gateway/values.yaml")"
IP="$(doctl compute load-balancer list -o json | jq -r --arg n "$LB_NAME" '.[] | select(.name==$n) | .ip')"
[ -n "$IP" ] && [ "$IP" != "null" ] || die "no load balancer named $LB_NAME with an address"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
# every request goes to the Gateway's address, whatever DNS says today
get() { curl -s --max-time 15 --resolve "$D:443:$IP" --resolve "$D:80:$IP" --resolve "www.$D:443:$IP" "$@"; }

say "Argo CD and the pods"
app="$(kubectl -n argocd get application website -o json 2>/dev/null || true)"
if [ -z "$app" ]; then
  fail "no Argo CD application 'website'"
else
  st="$(jq -r '"\(.status.sync.status)/\(.status.health.status)"' <<<"$app")"
  rev="$(jq -r '.status.sync.revision // "" | .[0:7]' <<<"$app")"
  [ "$st" = "Synced/Healthy" ] && ok "application website $st at $rev from $(jq -r .spec.source.repoURL <<<"$app")" \
    || fail "application website is $st: kubectl -n argocd get application website -o yaml"
fi
kubectl get secret -n argocd -l argocd.argoproj.io/secret-type=repository -o json \
  | jq -e --arg u "$(apps_value website.repoURL)" '[.items[] | select((.data.url // "" | @base64d) == $u)] | length == 1' >/dev/null \
  && ok "Argo CD has the website repository's read-only key" || fail "no Argo CD repository secret for $(apps_value website.repoURL) (scripts/do/67-website-repo-key.sh, then deploy)"
pods="$(kubectl -n website get pods -l app=website -o json 2>/dev/null || echo '{"items":[]}')"
ready="$(jq '[.items[] | select(.status.containerStatuses[0].ready == true)] | length' <<<"$pods")"
[ "$ready" -ge 1 ] && ok "$ready website pod(s) ready" || fail "no website pod is ready: kubectl -n website get pods"
img="$(jq -r '.items[0].spec.containers[0].image // ""' <<<"$pods")"
case "$img" in ghcr.io/polyclave/mirror/*) ok "nginx from our mirror" ;; *) fail "image not from our mirror: $img" ;; esac

say "The Gateway and the certificates"
for c in apex-tls wildcard-tls; do
  r="$(kubectl -n polyclave-gateway get certificate "$c" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)"
  [ "$r" = "True" ] && ok "certificate $c ready, until $(kubectl -n polyclave-gateway get certificate "$c" -o jsonpath='{.status.notAfter}' | cut -dT -f1)" \
    || fail "certificate $c not ready: kubectl -n polyclave-gateway describe certificate $c"
done
gw="$(kubectl -n polyclave-gateway get gateway polyclave -o json)"
for l in https-apex http-apex; do
  p="$(jq -r --arg l "$l" '.status.listeners[]? | select(.name==$l) | .conditions[] | select(.type=="Programmed") | .status' <<<"$gw")"
  [ "$p" = "True" ] && ok "listener $l programmed" || fail "listener $l not programmed"
done
acc="$(kubectl -n website get httproute website -o json 2>/dev/null | jq -r '[.status.parents[]?.conditions[]? | select(.type=="Accepted") | .status] | join(",")' || true)"
[ "$acc" = "True" ] && ok "route website accepted on https-apex" || fail "route website not accepted ($acc): kubectl -n website describe httproute website"

say "The site through the Gateway ($IP)"
code="$(get -o "$TMP/home" -D "$TMP/home.h" -w '%{http_code}' "https://$D/" || true)"
if [ "$code" = "200" ] && grep -q '<title>Polyclave</title>' "$TMP/home"; then ok "https://$D/ 200, the home page, certificate trusted"; else fail "https://$D/ answered $code"; fi
pages="$(grep -o 'href="[a-z]*\.html"' "$TMP/home" | sort -u | sed 's/href="//; s/"$//')"
n=0; bad=""
for p in $pages; do
  n=$((n + 1))
  c="$(get -o /dev/null -w '%{http_code}' "https://$D/$p" || true)"
  [ "$c" = "200" ] || bad="$bad $p($c)"
done
[ "$n" -ge 5 ] && [ -z "$bad" ] && ok "all $n pages the home page links to answer 200" || fail "pages: $n linked, failing:${bad:- none}"
c="$(get -o /dev/null -w '%{http_code}' "https://$D/about" || true)"
[ "$c" = "200" ] && ok "clean address /about answers 200" || fail "/about answered $c"
c="$(get -o /dev/null -w '%{http_code} %{content_type}' "https://$D/assets/site.css" || true)"
[[ "$c" == "200 text/css"* ]] && ok "the stylesheet answers 200 text/css" || fail "/assets/site.css answered $c"
probe="no-such-page-$RANDOM$RANDOM"
code="$(get -o "$TMP/nf" -w '%{http_code}' "https://$D/$probe/%3Cb%3Ex%3C/b%3E" || true)"
if [ "$code" = "404" ] && grep -q "This page isn't here" "$TMP/nf"; then ok "any other address: the site's own not-found page, 404"; else fail "a missing page answered $code without the not-found page"; fi
grep -q "$probe" "$TMP/nf" && fail "the not-found page shows the address asked for" || ok "the not-found page never shows the address asked for"
for h in "content-security-policy: default-src 'self'" "x-frame-options: DENY" "x-content-type-options: nosniff" "strict-transport-security: max-age=" "referrer-policy: strict-origin-when-cross-origin"; do
  grep -qi "^$h" "$TMP/home.h" && ok "header ${h%%:*}" || fail "header missing: $h"
done
get -o /dev/null -D "$TMP/nf.h" "https://$D/$probe" || true
grep -qi "^content-security-policy:" "$TMP/nf.h" && ok "the headers are on the not-found answer too" || fail "the not-found answer has no security headers"
grep -iE '^server: .*[0-9]+\.[0-9]+' "$TMP/home.h" >/dev/null && fail "the Server header shows a version" || ok "no software version shown"
loc="$(get -o /dev/null -w '%{http_code} %{redirect_url}' "http://$D/about" || true)"
[ "$loc" = "301 https://$D/about" ] && ok "http://$D/ goes to https (301)" || fail "http://$D/about answered: $loc"
loc="$(get -o /dev/null -w '%{http_code} %{redirect_url}' "https://www.$D/" || true)"
[ "$loc" = "301 https://$D/" ] && ok "https://www.$D/ goes to https://$D/ (301)" || fail "https://www.$D/ answered: $loc"

say "DNS"
if command -v dig >/dev/null 2>&1; then
  ns="$(dig +short NS "$D" @1.1.1.1 | head -1)"; ns="${ns:-ns1.digitalocean.com.}"
  for name in "$D" "www.$D"; do
    # the zone's own name server: what the world sees once caches expire
    got="$(dig +short A "$name" "@$ns" | tail -1)"
    if [ "$got" = "$IP" ]; then ok "$name -> $IP at ${ns%.} (the Gateway)"
    elif [ "$WANT_DNS" = 1 ]; then fail "$name -> ${got:-nothing} at ${ns%.}, not the Gateway ($IP): run scripts/do/68-website-dns.sh"
    else echo "    note  $name -> ${got:-nothing} at ${ns%.} (not the Gateway yet; scripts/do/68-website-dns.sh moves it)"; fi
    # a public resolver may still hold the old answer until its TTL runs out
    pub="$(dig +noall +answer A "$name" @1.1.1.1 | awk '$4=="A"{print $5" (cached "$2"s more)"}' | tail -1)"
    echo "    note  a public resolver (1.1.1.1) answers: ${pub:-nothing}"
  done
else
  if [ "$WANT_DNS" = 1 ]; then fail "dig is not installed (sudo apt-get install -y dnsutils)"; else echo "    note  dig is not installed: DNS not checked"; fi
fi

echo
if [ "$FAILED" -eq 0 ]; then
  echo "Website exit test: PASS"
else
  echo "Website exit test: $FAILED check(s) failed"
  exit 1
fi
