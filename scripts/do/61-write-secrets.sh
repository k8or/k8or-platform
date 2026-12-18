#!/usr/bin/env bash
# 61-write-secrets.sh  [CHANGES REPO FILES, READ-ONLY elsewhere]
# Writes the platform's secrets for DigitalOcean as encrypted files in platform/secrets/do/,
# ready to commit. Each file is a SopsSecret that sops-secrets-operator turns into Kubernetes
# Secrets inside the cluster. Never prints a secret value.
#   do-dns-token          DO_DNS_TOKEN from do.env, for external-dns and cert-manager
#   keycloak-db           PostgreSQL host, user and password for Keycloak (read from OpenTofu)
#   keycloak-bootstrap-admin  Keycloak's own admin login (generated once)
#   keycloak-realm        the Argo CD, workspace and council front end client secrets and your first sign-in
#                         password (generated once)
#   argocd-oidc           the same client secret, for Argo CD
#   litellm-env           the model gateway (Phase 4): its master and salt keys (generated once),
#                         its database login (from OpenTofu), and the provider keys
#                         DO_INFERENCE_KEY and GEMINI_API_KEY from do.env (skipped until both are set)
#   librechat-credentials-env  the workspace (Phase 5): LibreChat's own keys and its gateway key
#                         (generated once), the workspace client secret, and its MongoDB login
#                         (from OpenTofu; skipped until the MongoDB cluster exists)
#   cluster-console-oidc  the cluster console's front door at the Gateway (Phase 6.2): the secret of
#                         the Keycloak client cluster-console (generated once), namespace headlamp
#   council-web-env       the council front end (Phase 6.1): its Keycloak client secret, the key that
#                         signs its session cookie, the council, library and catalog keys (all generated once)
#   council-env           the council service (Phase 5): the key the workspace presents to it, its
#                         own gateway key (both generated once; the workspace gets the first one
#                         too), the library and catalog keys, and its database login (from OpenTofu; skipped until it exists)
#   library-env           the library service (Phase 7.1): the key the council and the front end present
#                         to it (generated once) and its database login (from OpenTofu; skipped until it exists)
#   catalog-env           the catalog service (Phase 7.1): the key the council and the front end present to
#                         it, its own gateway key (both generated once) and its database login (from OpenTofu)
# Generated values are kept on re-runs; a file is rewritten only when its content changes.
# To replace a generated value on purpose, name it in ROTATE, for example:
#   ROTATE=keycloak-bootstrap-admin.password bash scripts/do/61-write-secrets.sh
# (used by 62-keycloak-breakglass.sh rotate; see docs/admin/README.md)
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd sops
need_cmd tofu
need_cmd python3
load_versions
load_env
set_tofu_vars
[ -f "$REPO_DIR/.sops.yaml" ] || die "no .sops.yaml. Run: bash scripts/do/60-setup-sops.sh"
[ -f "$PC_HOME/age.key" ] || die "no age key at $PC_HOME/age.key. Run: bash scripts/do/60-setup-sops.sh"
[ -n "${DO_DNS_TOKEN:-}" ] || die "DO_DNS_TOKEN is empty in $ENV_FILE."
if [ -n "${DO_INFERENCE_KEY:-}" ] && [ -n "${GEMINI_API_KEY:-}" ]; then
  export DO_INFERENCE_KEY GEMINI_API_KEY
else
  warn "DO_INFERENCE_KEY or GEMINI_API_KEY is empty in $ENV_FILE: the model gateway's secret is skipped (Phase 4)"
  unset DO_INFERENCE_KEY GEMINI_API_KEY
fi
export SOPS_AGE_KEY_FILE="$PC_HOME/age.key"

say "Reading database details from OpenTofu (read-only)"
DIR="$TOFU_DO_DIR/cluster"
tofu -chdir="$DIR" init -input=false -reconfigure -backend-config="$(write_backend_config)" >/dev/null
TOFU_JSON="$(mktemp)"; chmod 600 "$TOFU_JSON"
trap 'rm -f "$TOFU_JSON"' EXIT
tofu -chdir="$DIR" output -json > "$TOFU_JSON"
ok "read outputs of the cluster stack"

cat <<EOF

This will CHANGE files in the repo: create or update platform/secrets/do/*.sops.yaml
(encrypted; commit them on your branch). Nothing in the cluster or the cloud changes.
EOF
confirm "Write the encrypted secrets?" || { echo "Aborted, nothing changed."; exit 0; }

cd "$REPO_DIR"
TOFU_JSON="$TOFU_JSON" python3 - <<'PY'
import json, os, secrets, string, subprocess, sys, tempfile, yaml

out_dir = "platform/secrets/do"
os.makedirs(out_dir, exist_ok=True)
tofu = json.load(open(os.environ["TOFU_JSON"]))

def gen(n=32):
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(n))

def existing(path):
    """Decrypted content of an existing file, or None."""
    if not os.path.exists(path):
        return None
    r = subprocess.run(["sops", "--decrypt", path], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"cannot decrypt {path}: {r.stderr.strip()}")
    return yaml.safe_load(r.stdout)

ROTATE = {x.strip() for x in os.environ.get("ROTATE", "").split(",") if x.strip()}

def keep(old, secret_name, key, fresh):
    """Reuse a generated value from the existing file, unless it is named in ROTATE."""
    if f"{secret_name}.{key}" in ROTATE:
        print(f"    ok    {secret_name}.{key}: new value (ROTATE)")
        return fresh
    if old:
        for t in old["spec"]["secretTemplates"]:
            if t["name"] == secret_name and key in t.get("stringData", {}):
                return t["stringData"][key]
    return fresh

def sops_secret(name, namespace, templates):
    return {"apiVersion": "isindir.github.com/v1alpha3", "kind": "SopsSecret",
            "metadata": {"name": name, "namespace": namespace},
            "spec": {"secretTemplates": templates}}

def write(filename, doc):
    path = f"{out_dir}/{filename}"
    old = existing(path)
    if old is not None:
        old.pop("sops", None)
        if old == doc:
            print(f"    ok    {path} unchanged")
            return
    fd, plain = tempfile.mkstemp(suffix=".yaml")
    try:
        with os.fdopen(fd, "w") as f:
            yaml.safe_dump(doc, f, sort_keys=False)
        enc = subprocess.run(["sops", "--encrypt", "--filename-override", path,
                              "--input-type", "yaml", "--output-type", "yaml", plain],
                             capture_output=True, text=True)
        if enc.returncode != 0:
            sys.exit(f"sops failed for {path}: {enc.stderr.strip()}")
        header = "# Encrypted with SOPS (age). Written by scripts/do/61-write-secrets.sh; do not edit by hand.\n"
        open(path, "w").write(header + enc.stdout)
        print(f"    ok    {path} {'updated' if old is not None else 'created'}")
    finally:
        os.remove(plain)

dns = os.environ["DO_DNS_TOKEN"]
for ns in ("external-dns", "cert-manager"):
    write(f"dns-{ns}.sops.yaml", sops_secret("do-dns-token", ns, [
        {"name": "do-dns-token", "stringData": {"token": dns}}]))

kc_path = f"{out_dir}/keycloak.sops.yaml"
kc_old = existing(kc_path)
argocd_secret = keep(kc_old, "keycloak-realm", "argocd-client-secret", gen(40))
librechat_secret = keep(kc_old, "keycloak-realm", "librechat-client-secret", gen(40))
council_web_secret = keep(kc_old, "keycloak-realm", "council-web-client-secret", gen(40))
cluster_console_secret = keep(kc_old, "keycloak-realm", "cluster-console-client-secret", gen(40))
write("keycloak.sops.yaml", sops_secret("keycloak", "keycloak", [
    {"name": "keycloak-db", "stringData": {
        "host": tofu["postgres_private_host"]["value"],
        "username": "keycloak",
        "password": tofu["postgres_passwords"]["value"]["keycloak"]}},
    {"name": "keycloak-bootstrap-admin", "stringData": {
        "username": "admin",
        "password": keep(kc_old, "keycloak-bootstrap-admin", "password", gen(32))}},
    {"name": "keycloak-realm", "stringData": {
        "argocd-client-secret": argocd_secret,
        "librechat-client-secret": librechat_secret,
        "council-web-client-secret": council_web_secret,
        "cluster-console-client-secret": cluster_console_secret,
        "admin-first-password": keep(kc_old, "keycloak-realm", "admin-first-password", gen(20))}},
]))

write("argocd-oidc.sops.yaml", sops_secret("argocd-oidc", "argocd", [
    {"name": "argocd-oidc",
     "labels": {"app.kubernetes.io/part-of": "argocd"},
     "stringData": {"clientSecret": argocd_secret}}]))

if os.environ.get("DO_INFERENCE_KEY") and os.environ.get("GEMINI_API_KEY"):
    from urllib.parse import quote
    ll_path = f"{out_dir}/litellm.sops.yaml"
    ll_old = existing(ll_path)
    db_url = "postgresql://litellm:{}@{}:25060/litellm?sslmode=require".format(
        quote(tofu["postgres_passwords"]["value"]["litellm"], safe=""),
        tofu["postgres_private_host"]["value"])
    write("litellm.sops.yaml", sops_secret("litellm", "models", [
        {"name": "litellm-env", "stringData": {
            # the gateway's admin key: never given to an app; apps get their own keys
            "LITELLM_MASTER_KEY": keep(ll_old, "litellm-env", "LITELLM_MASTER_KEY", "sk-" + gen(40)),
            # encrypts provider keys stored in the gateway's database: never rotate it
            "LITELLM_SALT_KEY": keep(ll_old, "litellm-env", "LITELLM_SALT_KEY", "sk-" + gen(40)),
            "DATABASE_URL": db_url,
            "DO_INFERENCE_KEY": os.environ["DO_INFERENCE_KEY"],
            "GEMINI_API_KEY": os.environ["GEMINI_API_KEY"]}}]))

# The key the workspace presents to the council service: in both secrets, generated once.
co_path = f"{out_dir}/council.sops.yaml"
co_old = existing(co_path)
council_api_key = keep(co_old, "council-env", "COUNCIL_API_KEY",
                       keep(existing(f"{out_dir}/librechat.sops.yaml"), "librechat-credentials-env",
                            "COUNCIL_API_KEY", "sk-" + gen(40)))
write("headlamp.sops.yaml", sops_secret("headlamp", "headlamp", [
    # the Gateway's sign-in in front of the cluster console; Envoy Gateway reads "client-secret"
    {"name": "cluster-console-oidc", "stringData": {"client-secret": cluster_console_secret}}]))

# The key the council service and the front end present to the library service (ADR 0022):
# in all three secrets, generated once.
lb_old = existing(f"{out_dir}/library.sops.yaml")
library_api_key = keep(lb_old, "library-env", "LIBRARY_API_KEY", "sk-" + gen(40))
# The key the council service and the front end present to the catalog service (Phase 7.1).
ct_old = existing(f"{out_dir}/catalog.sops.yaml")
catalog_api_key = keep(ct_old, "catalog-env", "CATALOG_API_KEY", "sk-" + gen(40))

cw_old = existing(f"{out_dir}/council-web.sops.yaml")
write("council-web.sops.yaml", sops_secret("council-web", "council-web", [
    {"name": "council-web-env", "stringData": {
        "OIDC_CLIENT_SECRET": council_web_secret,
        # signs the session cookie: rotating it signs everyone out of the council front end
        "SESSION_SECRET": keep(cw_old, "council-web-env", "SESSION_SECRET", secrets.token_hex(32)),
        "COUNCIL_API_KEY": council_api_key,
        # the key the front end presents to the library service (folders, saved briefs; ADR 0022)
        "LIBRARY_API_KEY": library_api_key,
        # the key the front end presents to the catalog service (models, prices, the budget)
        "CATALOG_API_KEY": catalog_api_key}}]))

if "council" in tofu["postgres_passwords"]["value"]:
    from urllib.parse import quote
    write("council.sops.yaml", sops_secret("council", "council", [
        {"name": "council-env", "stringData": {
            "COUNCIL_API_KEY": council_api_key,
            # the council's own key to the model gateway, registered by 82-gateway-keys.sh
            "GATEWAY_KEY": keep(co_old, "council-env", "GATEWAY_KEY", "sk-" + gen(40)),
            "LIBRARY_API_KEY": library_api_key,
            "CATALOG_API_KEY": catalog_api_key,
            "DATABASE_URL": "postgresql://council:{}@{}:25060/council?sslmode=require".format(
                quote(tofu["postgres_passwords"]["value"]["council"], safe=""),
                tofu["postgres_private_host"]["value"])}}]))
else:
    print("    WARN  no council database in the OpenTofu outputs yet: the council's secret is skipped (Phase 5; run 20 and 21 first)")

if "library" in tofu["postgres_passwords"]["value"]:
    from urllib.parse import quote
    write("library.sops.yaml", sops_secret("library", "library", [
        {"name": "library-env", "stringData": {
            "LIBRARY_API_KEY": library_api_key,
            "DATABASE_URL": "postgresql://library:{}@{}:25060/library?sslmode=require".format(
                quote(tofu["postgres_passwords"]["value"]["library"], safe=""),
                tofu["postgres_private_host"]["value"])}}]))
else:
    print("    WARN  no library database in the OpenTofu outputs yet: the library's secret is skipped (Phase 7.1; run 20 and 21 first)")

if "catalog" in tofu["postgres_passwords"]["value"]:
    from urllib.parse import quote
    write("catalog.sops.yaml", sops_secret("catalog", "catalog", [
        {"name": "catalog-env", "stringData": {
            "CATALOG_API_KEY": catalog_api_key,
            # the catalog's own key to the model gateway (reads the model list), registered by 82-gateway-keys.sh
            "GATEWAY_KEY": keep(ct_old, "catalog-env", "GATEWAY_KEY", "sk-" + gen(40)),
            "DATABASE_URL": "postgresql://catalog:{}@{}:25060/catalog?sslmode=require".format(
                quote(tofu["postgres_passwords"]["value"]["catalog"], safe=""),
                tofu["postgres_private_host"]["value"])}}]))
else:
    print("    WARN  no catalog database in the OpenTofu outputs yet: the catalog's secret is skipped (Phase 7.1; run 20 and 21 first)")

if "mongo_private_uri" in tofu and "mongo_password" in tofu:
    from urllib.parse import quote, urlsplit, urlunsplit, parse_qsl, urlencode
    lc_path = f"{out_dir}/librechat.sops.yaml"
    lc_old = existing(lc_path)
    # The cluster's private connection string, with LibreChat's own login and its database.
    # TLS is required, and the driver verifies the server's certificate against the public
    # certificate authorities (DigitalOcean publishes no private CA for MongoDB clusters).
    u = urlsplit(tofu["mongo_private_uri"]["value"])
    query = dict(parse_qsl(u.query))
    for weak in ("tlsCAFile", "tlsInsecure", "tlsAllowInvalidCertificates", "tlsAllowInvalidHostnames", "ssl"):
        query.pop(weak, None)
    query.update({"tls": "true", "authSource": query.get("authSource", "admin")})
    netloc = "librechat:{}@{}".format(quote(tofu["mongo_password"]["value"], safe=""), u.netloc.rsplit("@", 1)[-1])
    mongo_uri = urlunsplit((u.scheme, netloc, "/LibreChat", urlencode(query, safe="/"), ""))
    hexkey = lambda n: secrets.token_hex(n)
    write("librechat.sops.yaml", sops_secret("librechat", "librechat", [
        {"name": "librechat-credentials-env", "stringData": {
            # encrypt stored credentials: never rotate (stored values could no longer be read)
            "CREDS_KEY": keep(lc_old, "librechat-credentials-env", "CREDS_KEY", hexkey(32)),
            "CREDS_IV": keep(lc_old, "librechat-credentials-env", "CREDS_IV", hexkey(16)),
            # sign LibreChat's sessions: rotating them signs everyone out
            "JWT_SECRET": keep(lc_old, "librechat-credentials-env", "JWT_SECRET", hexkey(32)),
            "JWT_REFRESH_SECRET": keep(lc_old, "librechat-credentials-env", "JWT_REFRESH_SECRET", hexkey(32)),
            "OPENID_SESSION_SECRET": keep(lc_old, "librechat-credentials-env", "OPENID_SESSION_SECRET", hexkey(32)),
            # search is off; the chart still expects the key to exist
            "MEILI_MASTER_KEY": keep(lc_old, "librechat-credentials-env", "MEILI_MASTER_KEY", gen(40)),
            "OPENID_CLIENT_SECRET": librechat_secret,
            "MONGO_URI": mongo_uri,
            # the workspace's own key to the model gateway, registered by 82-gateway-keys.sh
            "POLYCLAVE_GATEWAY_KEY": keep(lc_old, "librechat-credentials-env", "POLYCLAVE_GATEWAY_KEY", "sk-" + gen(40)),
            # the key LibreChat presents to the council service (the same value is in council-env)
            "COUNCIL_API_KEY": council_api_key}}]))
else:
    print("    WARN  no MongoDB cluster in the OpenTofu outputs yet: the workspace's secret is skipped (Phase 5; run 20 and 21 first)")
PY

say "Checking that no value is stored in plain text"
bad=0
for f in platform/secrets/do/*.sops.yaml; do
  python3 - "$f" <<'PY' || bad=1
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
for t in doc["spec"]["secretTemplates"]:
    for section in ("stringData", "data"):
        for k, v in (t.get(section) or {}).items():
            if not str(v).startswith("ENC["):
                sys.exit(f"    FAIL  {sys.argv[1]}: {t['name']}.{k} is not encrypted")
print(f"    ok    {sys.argv[1]} fully encrypted")
PY
done
[ "$bad" -eq 0 ] || die "a value is not encrypted. Do not commit; check .sops.yaml."

cat <<EOF

Commit on your branch:
  git add .sops.yaml platform/secrets/do
  git commit -m "Encrypted secrets"
  git push
Then: bash scripts/do/42-deploy-platform.sh
EOF
