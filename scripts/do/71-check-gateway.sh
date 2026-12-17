#!/usr/bin/env bash
# 71-check-gateway.sh  [READ-ONLY]
# Checks the path from the internet to the Gateway, for when https://<name>.<domain> fails
# (connection reset, timeouts). Shows the Argo CD state, both sides of the PROXY protocol
# (the load balancer must send it exactly when Envoy expects it; Polyclave uses it on neither
# side), what the load balancer forwards, answers from this server, and recent Envoy logs.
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
LB_NAME="$(python3 -c 'import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))["do"]["loadBalancerName"])' "$REPO_DIR/platform/charts/gateway/values.yaml")"

say "Argo CD applications"
kubectl -n argocd get applications -o json \
  | jq -r '.items[] | "    \(.metadata.name)  \(.status.sync.status)/\(.status.health.status)",
      (.status.conditions // [] | .[] | "      \(.type): \(.message | .[0:300])")'

say "Envoy side (what Envoy expects)"
ctp="$(kubectl -n polyclave-gateway get clienttrafficpolicy polyclave-client-address -o json 2>/dev/null || true)"
if [ -n "$ctp" ]; then
  printf '%s' "$ctp" | jq -r '"    policy present; proxyProtocol = \(.spec.proxyProtocol // "none" | tostring)"'
  printf '%s' "$ctp" | jq -r '.status.ancestors[]?.conditions[]? | "    status: \(.type)=\(.status) \(.message // "")"'
else
  echo "    no PROXY protocol policy: Envoy does not expect it (correct for Polyclave)"
fi

say "Kubernetes side (the Service that asks DigitalOcean for the load balancer)"
svc="$(kubectl -n envoy-gateway-system get svc -o json | jq -c '[.items[] | select(.spec.type=="LoadBalancer")][0]')"
[ "$svc" != "null" ] || die "no LoadBalancer Service in envoy-gateway-system"
printf '%s' "$svc" | jq -r '"    service \(.metadata.name)",
  "    proxy-protocol annotation = \(.metadata.annotations["service.beta.kubernetes.io/do-loadbalancer-enable-proxy-protocol"] // "none")",
  "    address = \(.status.loadBalancer.ingress // [] | map(.ip // .hostname) | join(","))"'
kubectl -n envoy-gateway-system get events --field-selector "involvedObject.name=$(printf '%s' "$svc" | jq -r .metadata.name)" \
  --sort-by=.lastTimestamp 2>/dev/null | tail -5 | sed 's/^/    /'

say "DigitalOcean side (what the load balancer sends)"
lb="$(doctl compute load-balancer list -o json | jq -c --arg n "$LB_NAME" '.[] | select(.name==$n)')"
if [ -n "$lb" ]; then
  printf '%s' "$lb" | jq -r '"    \(.name)  ip \(.ip)  status \(.status)",
    "    enable_proxy_protocol = \(.enable_proxy_protocol)",
    "    forwarding: \([.forwarding_rules[] | "\(.entry_protocol):\(.entry_port)->\(.target_protocol):\(.target_port)"] | join(" "))"'
else
  fail "no load balancer named $LB_NAME"
fi

say "From this server"
for host in "deploy.$PC_DOMAIN" "auth.$PC_DOMAIN" "app.$PC_DOMAIN"; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$host/" || true)"
  case "$code" in
    000) fail "https://$host/ no answer (connection reset or timeout)" ;;
    *)   ok "https://$host/ answered $code" ;;
  esac
done

say "Envoy log, last lines"
kubectl -n envoy-gateway-system logs -l gateway.envoyproxy.io/owning-gateway-name=polyclave -c envoy --tail=15 2>/dev/null \
  | sed 's/^/    /' || echo "    (no Envoy pods found)"

echo
[ "$FAILED" -eq 0 ] || echo "$FAILED check(s) failed."
echo "Send the whole output if anything above looks wrong. Nothing was changed."
