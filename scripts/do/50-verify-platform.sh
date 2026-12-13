#!/usr/bin/env bash
# 50-verify-platform.sh  [READ-ONLY]
# Phase 2 exit test: every component Synced and Healthy, the Gateway has a load balancer
# address, the *.<domain> certificate is issued, app.<domain> is in DNS, the test page
# loads over HTTPS with a certificate your machine trusts, and plain HTTP redirects to HTTPS.
# Waits (with a timer) for the certificate and DNS, which can take a few minutes the first time.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd jq
need_cmd curl
need_cmd doctl
load_versions
load_env
use_cluster
FAILED=0
HOST="app.$PC_DOMAIN"

# wait_for "label" seconds CMD... -> retries CMD every 10 s until it succeeds or time runs out
wait_for() {
  local label="$1" limit="$2"; shift 2
  local start=$SECONDS
  until "$@" >/dev/null 2>&1; do
    [ $((SECONDS - start)) -ge "$limit" ] && { printf '\n'; return 1; }
    timer "$label" $((SECONDS - start)); sleep 10
  done
  printf '\r%60s\r' ''
}

say "Components"
# Right after a push, Argo CD syncs every component to the new commit, and one can show
# OutOfSync for a minute while it does. Give that up to 3 minutes before judging.
apps_json() { kubectl -n argocd get applications -o json 2>/dev/null; }
all_good() { apps_json | jq -e '[.items[] | select(.status.sync.status!="Synced" or .status.health.status!="Healthy")] | length == 0' >/dev/null; }
wait_for "waiting for components to settle after a sync" 180 all_good || true
json="$(apps_json || { sleep 5; apps_json; })"
while read -r name sync health; do
  [ "$sync/$health" = "Synced/Healthy" ] && ok "$name" || fail "$name is $sync/$health"
done < <(jq -r '.items[] | "\(.metadata.name) \(.status.sync.status) \(.status.health.status)"' <<<"$json")

say "Gateway"
gw_ip() { kubectl -n polyclave-gateway get gateway polyclave -o jsonpath='{.status.addresses[0].value}'; }
gw_has_ip() { [ -n "$(gw_ip)" ]; }
if wait_for "waiting for the load balancer address" 600 gw_has_ip; then
  IP="$(gw_ip)"; ok "load balancer address $IP"
else
  die "the Gateway has no address after 10 minutes. Check: kubectl -n polyclave-gateway describe gateway polyclave"
fi

say "Certificate for *.$PC_DOMAIN"
cert_ready() { [ "$(kubectl -n polyclave-gateway get certificate wildcard-tls -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')" = "True" ]; }
if wait_for "waiting for Let's Encrypt (DNS-01, a few minutes)" 900 cert_ready; then
  ok "issued: $(kubectl -n polyclave-gateway get certificate wildcard-tls -o jsonpath='{.status.notAfter}' | cut -dT -f1) expiry"
else
  fail "certificate not ready. Check: kubectl -n polyclave-gateway describe certificate wildcard-tls"
fi

say "DNS record"
dns_ok() { doctl compute domain records list "$PC_DOMAIN" --format Type,Name,Data --no-header | awk -v ip="$IP" '$1=="A" && $2=="app" && $3==ip {f=1} END{exit !f}'; }
if wait_for "waiting for external-dns to write app.$PC_DOMAIN" 300 dns_ok; then
  ok "A record app.$PC_DOMAIN -> $IP in DigitalOcean DNS"
else
  fail "no A record app -> $IP. Check: kubectl -n external-dns logs deploy/external-dns"
fi

say "HTTPS"
page() { curl -fsS --max-time 10 --resolve "$HOST:443:$IP" "https://$HOST/"; }
if wait_for "waiting for the page" 180 page; then
  page | grep -q polyclave-phase-2-ok && ok "https://$HOST serves the test page with a trusted certificate" \
    || fail "https://$HOST answered, but not with the test page"
else
  fail "https://$HOST did not answer with a trusted certificate. Try: curl -v --resolve $HOST:443:$IP https://$HOST/"
fi
code="$(curl -s -o /dev/null -w '%{http_code} %{redirect_url}' --max-time 10 --resolve "$HOST:80:$IP" "http://$HOST/")"
[[ "$code" == "301 https://$HOST/"* ]] && ok "http://$HOST redirects to HTTPS" || fail "http://$HOST answered: $code"
if getent hosts "$HOST" | grep -q "$IP"; then ok "$HOST resolves to $IP from this machine"
else warn "$HOST does not resolve here yet (DNS caches); it will within minutes."; fi

echo
if [ "$FAILED" -eq 0 ]; then
  echo "Phase 2 exit test: PASS"
  echo "Open https://$HOST in your browser."
else
  die "Phase 2 exit test: $FAILED check(s) failed."
fi
