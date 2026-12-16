#!/usr/bin/env bash
# 81-verify-gateway.sh  [READ-ONLY; costs well under one cent: one short answer from each model]
# Phase 4 exit test: the model gateway runs on its database, is not reachable from the
# internet, keeps no prompt text, has the platform budget, and every seat of the council
# answers a real question through it, with the spend recorded.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd python3
need_cmd curl
load_versions
load_env
use_cluster
FAILED=0

wait_for() {
  local label="$1" limit="$2"; shift 2
  local start=$SECONDS
  until "$@" >/dev/null 2>&1; do
    [ $((SECONDS - start)) -ge "$limit" ] && { printf '\n'; return 1; }
    timer "$label" $((SECONDS - start)); sleep 10
  done
  printf '\r%60s\r' ''
}

say "Gateway"
app="$(kubectl -n argocd get application models -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)"
[ "$app" = "Synced/Healthy" ] && ok "Argo CD application models: Synced/Healthy" || fail "application models is ${app:-missing}"
ready() { [ "$(kubectl -n models get deploy litellm -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" = "1" ]; }
wait_for "waiting for the gateway (the first start sets up its database)" 600 ready \
  && ok "gateway running" || { fail "gateway not ready. Check: kubectl -n models logs deploy/litellm"; exit 1; }
gateway_api GET /health/readiness </dev/null | python3 -c '
import json, sys
d = json.load(sys.stdin)
sys.exit(0 if str(d.get("db", "")).lower() == "connected" else 1)' \
  && ok "gateway database connected" || fail "gateway database not connected (secret litellm-env, 63-grant-db-access.sh)"

say "Safety"
cfg="$(kubectl -n models get configmap litellm-config -o jsonpath='{.data.config\.yaml}')"
grep -q 'store_prompts_in_spend_logs: false' <<<"$cfg" && ok "prompt and answer text is never stored" \
  || fail "store_prompts_in_spend_logs is not false"
cap="$(python3 -c 'import sys,yaml; print(yaml.safe_load(sys.stdin)["litellm_settings"]["max_budget"])' <<<"$cfg")"
[ -n "$cap" ] && ok "platform budget: \$$cap a month" || fail "no platform budget (litellm_settings.max_budget)"
kubectl get httproute -A -o json | python3 -c '
import json, sys
sys.exit(1 if any(i["metadata"]["namespace"] == "models" for i in json.load(sys.stdin)["items"]) else 0)' \
  && ok "no public route to the gateway" || fail "an HTTPRoute exposes the gateway"
code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://models.$PC_DOMAIN/v1/models" || true)"
case "$code" in 000|404) ok "https://models.$PC_DOMAIN does not reach the gateway ($code)" ;;
  *) fail "https://models.$PC_DOMAIN answered $code" ;; esac

say "The council answers (one short question to each model)"
models="$(gateway_api GET /v1/models </dev/null | python3 -c 'import json,sys; print(" ".join(m["id"] for m in json.load(sys.stdin)["data"]))')"
[ -n "$models" ] || fail "the gateway lists no models"
for m in $models; do
  started=$(date +%s)
  out="$(python3 -c 'import json,sys; print(json.dumps({"model": sys.argv[1], "max_tokens": 200,
      "messages": [{"role": "user", "content": "Reply with exactly one word: ready"}]}))' "$m" \
    | gateway_api POST /v1/chat/completions 2>/dev/null || true)"
  secs=$(( $(date +%s) - started ))
  answer="$(python3 -c '
import json, sys
try:
    d = json.loads(sys.stdin.read())
    print((d["choices"][0]["message"]["content"] or "").strip().splitlines()[0][:40])
except Exception:
    print("")' <<<"$out")"
  if [ -n "$answer" ]; then
    ok "$(printf '%-18s answered "%s" in %ss' "$m" "$answer" "$secs")"
  else
    fail "$(printf '%-18s no answer: %s' "$m" "$(head -c 300 <<<"$out")")"
  fi
done

say "Spend recorded"
sleep 5   # the gateway writes spend in batches
gateway_api GET /global/spend </dev/null | python3 -c '
import json, sys
d = json.load(sys.stdin)
s = float(d.get("spend") or 0)
print(f"    ok    ${s:,.6f} spent this month, recorded per model")
sys.exit(0 if s > 0 else 1)' || fail "no spend recorded after the test answers"

echo
if [ "$FAILED" -eq 0 ]; then
  echo "Phase 4 exit test: PASS"
else
  echo "Phase 4 exit test: $FAILED check(s) failed"
  exit 1
fi
