#!/usr/bin/env bash
# 80-gateway.sh  [READ-ONLY except where marked]
# The administrator's tool for the model gateway (Phase 4). The gateway has no public address;
# this talks to it from inside its pod, with its master key, which never leaves the cluster.
#
#   bash scripts/do/80-gateway.sh status                 READ-ONLY: models, this month's spend, budget
#   bash scripts/do/80-gateway.sh keys                   READ-ONLY: the apps' gateway keys (names only)
#   bash scripts/do/80-gateway.sh ask MODEL "question"   COSTS A FEW CENTS AT MOST: one answer from one model
#   bash scripts/do/80-gateway.sh key NAME USD           CHANGES the gateway: a new key for an app, with its
#                                                        own monthly budget; shown once, never stored here
#   bash scripts/do/80-gateway.sh revoke NAME            CHANGES the gateway: deletes that app's key
#
# Procedures: docs/admin/README.md, "Model gateway".
set -euo pipefail
# shellcheck disable=SC2034  # read by lib.sh
PC_NO_LOG=1   # "key" prints a key once; the normal run log stays off for this tool
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd kubectl
need_cmd python3
load_versions
load_env
use_cluster
kubectl -n models get deploy litellm >/dev/null 2>&1 || die "the model gateway is not deployed (namespace models)."
MODE="${1:-status}"

case "$MODE" in
  status)
    say "Models"
    gateway_api GET /v1/models </dev/null | python3 -c '
import json, sys
for m in json.load(sys.stdin)["data"]:
    print("    " + m["id"])'
    say "Spend this month"
    gateway_api GET /global/spend </dev/null | python3 -c '
import json, sys
d = json.load(sys.stdin)
spend, cap = float(d.get("spend") or 0), d.get("max_budget")
print(f"    ${spend:,.4f} of ${float(cap):,.2f}" if cap else f"    ${spend:,.4f} (no platform budget set)")'
    ;;

  keys)
    say "App keys"
    gateway_api GET "/key/list?return_full_object=true" </dev/null | python3 -c '
import json, sys
d = json.load(sys.stdin)
keys = d.get("keys", d) if isinstance(d, dict) else d
if not keys:
    print("    (none)")
for k in keys:
    if isinstance(k, dict):
        print("    {:<24} spent ${:,.4f} of ${}".format(k.get("key_alias") or "(no name)",
              float(k.get("spend") or 0), k.get("max_budget")))'
    ;;

  ask)
    model="${2:?usage: $0 ask MODEL \"question\"}"
    question="${3:?usage: $0 ask MODEL \"question\"}"
    python3 -c 'import json,sys; print(json.dumps({"model": sys.argv[1], "max_tokens": 400,
        "messages": [{"role": "user", "content": sys.argv[2]}]}))' "$model" "$question" \
      | gateway_api POST /v1/chat/completions | python3 -c '
import json, sys
d = json.load(sys.stdin)
if "choices" not in d:
    sys.exit("    FAIL  " + json.dumps(d.get("error", d))[:400])
print(d["choices"][0]["message"]["content"])
u = d.get("usage", {})
print(f"\n    ({u.get(\"prompt_tokens\")} tokens in, {u.get(\"completion_tokens\")} out)")'
    ;;

  key)
    name="${2:?usage: $0 key NAME USD}"
    usd="${3:?usage: $0 key NAME USD}"
    [[ "$name" =~ ^[a-z0-9][a-z0-9-]{1,40}$ ]] || die "NAME: lower-case letters, digits and dashes, for example librechat"
    [[ "$usd" =~ ^[0-9]+([.][0-9]+)?$ ]] || die "USD: a number, for example 50"
    cat <<EOF

This will CHANGE the gateway: a new key "$name", allowed to spend \$$usd a month, within the
platform's own monthly budget. The key is shown once below; store it where the app needs it
(in Phase 5 that is an encrypted secret in Git). It is not kept on this server.
EOF
    confirm "Create the key?" || { echo "Aborted, nothing changed."; exit 0; }
    python3 -c 'import json,sys; print(json.dumps({"key_alias": sys.argv[1], "max_budget": float(sys.argv[2]),
        "budget_duration": "1mo", "metadata": {"created_by": "80-gateway.sh"}}))' "$name" "$usd" \
      | gateway_api POST /key/generate | python3 -c '
import json, sys
d = json.load(sys.stdin)
if "key" not in d:
    sys.exit("    FAIL  " + json.dumps(d)[:400])
print("\n    key for " + d.get("key_alias", "") + ":  " + d["key"] + "\n")'
    ;;

  revoke)
    name="${2:?usage: $0 revoke NAME}"
    confirm "This will CHANGE the gateway: delete the key \"$name\" (its app stops working). Go ahead?" \
      || { echo "Aborted, nothing changed."; exit 0; }
    python3 -c 'import json,sys; print(json.dumps({"key_aliases": [sys.argv[1]]}))' "$name" \
      | gateway_api POST /key/delete >/dev/null && ok "key \"$name\" deleted"
    ;;

  *) die "usage: $0 [status|keys|ask MODEL \"question\"|key NAME USD|revoke NAME]" ;;
esac
