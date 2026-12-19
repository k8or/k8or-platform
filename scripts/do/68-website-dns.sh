#!/usr/bin/env bash
# 68-website-dns.sh [--check]  [CHANGES DigitalOcean DNS; --check is READ-ONLY]
# Phase 7.3: points <domain> and www.<domain> at the platform's Gateway (ADR 0025).
#   <domain> (the "@" record): one A record with the Gateway's load balancer address. An existing
#            A record is updated in place (no gap), extra ones and AAAA records are removed.
#   www:     its own A, AAAA or CNAME records are removed, so the wildcard record *.<domain>
#            (kept by external-dns) answers for it; the Gateway sends www to <domain>.
# Mail (MX), TXT, NS, CAA and every other name are never touched.
# The apex record is kept by this script, not by external-dns: external-dns writes its ownership
# record at "extdns-<name>", which for the bare domain would fall outside the zone.
# Before any change, the zone's records are saved to ~/.polyclave/dns-<domain>-<time>.json.
# Prints a plan first and asks. Safe to run again: when everything already points here, it changes nothing.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd doctl
need_cmd jq
load_versions
load_env
CHECK=0; [ "${1:-}" = "--check" ] && CHECK=1
LB_NAME="$(python3 -c 'import sys,yaml;print(yaml.safe_load(open(sys.argv[1]))["do"]["loadBalancerName"])' "$REPO_DIR/platform/charts/gateway/values.yaml")"

say "The Gateway's address (read-only)"
IP="$(doctl compute load-balancer list -o json | jq -r --arg n "$LB_NAME" '.[] | select(.name==$n) | .ip')"
[ -n "$IP" ] && [ "$IP" != "null" ] || die "no load balancer named $LB_NAME with an address"
ok "$LB_NAME at $IP"

say "Records for $PC_DOMAIN now (read-only)"
REC="$(doctl compute domain records list "$PC_DOMAIN" -o json)"
jq -r '.[] | select(.name=="@" or .name=="www" or .name=="*") | select(.type!="NS" and .type!="SOA")
  | "    \(.type)\t\(.name)\t\(.data)\tttl \(.ttl)"' <<<"$REC"
jq -e --arg ip "$IP" '[.[] | select(.type=="A" and .name=="*" and .data==$ip)] | length == 1' <<<"$REC" >/dev/null \
  || die "the wildcard record *.$PC_DOMAIN does not point at $IP. It is kept by external-dns (Phase 6.3): deploy the platform and check it first; www depends on it."
ok "the wildcard *.$PC_DOMAIN points at the Gateway"

# The plan: what to change, as lines "update ID", "create", "delete ID"
PLAN="$(jq -r --arg ip "$IP" '
  ([.[] | select(.type=="A" and .name=="@")] | sort_by(if .data==$ip then 0 else 1 end)) as $a
  | (if ($a|length)==0 then ["create"]
     elif $a[0].data==$ip then []
     else ["update \($a[0].id) \($a[0].data)"] end)
  + [$a[1:][] | "delete \(.id) A @ \(.data)"]
  + [.[] | select(.type=="AAAA" and .name=="@") | "delete \(.id) AAAA @ \(.data)"]
  + [.[] | select((.type=="A" or .type=="AAAA" or .type=="CNAME") and .name=="www") | "delete \(.id) \(.type) www \(.data)"]
  | .[]' <<<"$REC")"

if [ -z "$PLAN" ]; then
  ok "$PC_DOMAIN points only at the Gateway, and www has no record of its own: nothing to change"
  echo
  echo "Website DNS: done (nothing to change)."
  exit 0
fi

say "Changes needed"
while read -r act id rest; do
  case "$act" in
    create) echo "    add     A @ $IP" ;;
    update) echo "    change  A @ from $rest to $IP (in place)" ;;
    delete) echo "    remove  $rest (record $id)" ;;
  esac
done <<<"$PLAN"
if [ "$CHECK" = 1 ]; then
  echo
  echo "Website DNS: changes needed (this was --check; nothing changed)."
  exit 0
fi

cat <<EOF

This will CHANGE DigitalOcean DNS for $PC_DOMAIN as listed. Mail and every other name stay as they are.
Visitors move to the cluster as their DNS caches expire (the records' TTL, usually minutes).
EOF
confirm "Change the DNS records?" || { echo "Aborted, nothing changed."; exit 0; }

BACKUP="$PC_HOME/dns-$PC_DOMAIN-$(date -u +%Y%m%dT%H%M%SZ).json"
umask 077
printf '%s\n' "$REC" > "$BACKUP"
ok "saved the records as they were: $BACKUP"

say "Changing"
while read -r act id rest; do
  case "$act" in
    create) doctl compute domain records create "$PC_DOMAIN" --record-type A --record-name @ --record-data "$IP" --record-ttl 300 >/dev/null
            ok "added A @ $IP" ;;
    update) doctl compute domain records update "$PC_DOMAIN" --record-id "$id" --record-data "$IP" >/dev/null
            ok "changed A @ to $IP" ;;
    delete) doctl compute domain records delete "$PC_DOMAIN" "$id" --force >/dev/null
            ok "removed $rest" ;;
  esac
done <<<"$PLAN"

say "Records for $PC_DOMAIN now"
doctl compute domain records list "$PC_DOMAIN" -o json \
  | jq -r '.[] | select(.name=="@" or .name=="www" or .name=="*") | select(.type!="NS" and .type!="SOA")
      | "    \(.type)\t\(.name)\t\(.data)\tttl \(.ttl)"'
echo
echo "Website DNS: done. To undo, the earlier records are in $BACKUP."
