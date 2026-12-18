#!/usr/bin/env bash
# 67-website-repo-key.sh  [CHANGES: a key file in ~/.polyclave, a deploy key on GitHub, a repo file]
# Phase 7.3: lets Argo CD read the private website repository (ADR 0025), read-only.
# 1. Makes an SSH key for it once: ~/.polyclave/website-deploy-key (chmod 600). Kept on later runs.
# 2. Adds its public half to the website repository on GitHub as a read-only deploy key,
#    unless that key is already there.
# 3. Writes platform/secrets/do/argocd-repo-website.sops.yaml (encrypted), the repository secret
#    Argo CD reads; sops-secrets-operator decrypts it in the cluster. Rewritten only when it changes.
# Never prints the private key. Safe to run again: a second run changes nothing.
# To replace the key on purpose: remove the deploy key on GitHub and the two key files, then run again.
set -euo pipefail
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"
need_cmd gh
need_cmd ssh-keygen
need_cmd sops
need_cmd python3
load_versions
load_env
[ -f "$REPO_DIR/.sops.yaml" ] || die "no .sops.yaml. Run: bash scripts/do/60-setup-sops.sh"
[ -f "$PC_HOME/age.key" ] || die "no age key at $PC_HOME/age.key. Run: bash scripts/do/60-setup-sops.sh"
export SOPS_AGE_KEY_FILE="$PC_HOME/age.key"

URL="$(apps_value website.repoURL)"
case "$URL" in
  git@github.com:*.git) REPO="${URL#git@github.com:}"; REPO="${REPO%.git}" ;;
  *) die "website.repoURL in platform/apps/values.yaml must look like git@github.com:<owner>/<name>.git (it is $URL)" ;;
esac
KEY="$PC_HOME/website-deploy-key"
OUT="platform/secrets/do/argocd-repo-website.sops.yaml"
TITLE="argocd (read-only)"

say "Checking (read-only)"
gh repo view "$REPO" --json visibility -q .visibility | grep -qx PRIVATE \
  || die "$REPO is not a private repository on GitHub (or gh cannot see it). Create it private first."
ok "$REPO is private"
if [ -f "$KEY" ]; then ok "key file there: $(ssh-keygen -lf "$KEY.pub" | awk '{print $2}')"; else echo "    the key file is not there yet: it will be made"; fi

cat <<EOF

This will CHANGE:
  - $KEY (made once, chmod 600), if it is not there
  - GitHub: a read-only deploy key "$TITLE" on $REPO, if it is not there
  - $OUT (encrypted; commit it on your branch), if its content changes
Nothing in the cluster changes until you deploy.
EOF
confirm "Go ahead?" || { echo "Aborted, nothing changed."; exit 0; }

say "The key"
if [ ! -f "$KEY" ]; then
  umask 077
  ssh-keygen -q -t ed25519 -N "" -C "argocd-read-only@$REPO" -f "$KEY"
  ok "made $KEY"
else
  ok "kept $KEY"
fi
chmod 600 "$KEY"
PUB="$(awk '{print $1" "$2}' "$KEY.pub")"

say "The deploy key on GitHub"
if gh api "repos/$REPO/keys" --paginate -q '.[].key' | grep -qxF "$PUB"; then
  ok "already on $REPO"
else
  gh repo deploy-key add "$KEY.pub" -R "$REPO" -t "$TITLE" >/dev/null
  ok "added to $REPO, read-only"
fi
gh api "repos/$REPO/keys" --paginate -q '.[] | select(.read_only == false) | .title' | grep -q . \
  && warn "$REPO has a deploy key with write access; Argo CD needs only read"

say "The repository secret for Argo CD"
cd "$REPO_DIR"
KEY="$KEY" URL="$URL" OUT="$OUT" python3 - <<'PY'
import os, subprocess, sys, tempfile, yaml
out, url = os.environ["OUT"], os.environ["URL"]
doc = {"apiVersion": "isindir.github.com/v1alpha3", "kind": "SopsSecret",
       "metadata": {"name": "repo-polyclave-website", "namespace": "argocd"},
       "spec": {"secretTemplates": [{
           "name": "repo-polyclave-website",
           "labels": {"argocd.argoproj.io/secret-type": "repository"},
           "stringData": {"type": "git", "url": url,
                          "sshPrivateKey": open(os.environ["KEY"]).read()}}]}}
if os.path.exists(out):
    old = subprocess.run(["sops", "--decrypt", out], capture_output=True, text=True)
    if old.returncode == 0:
        o = yaml.safe_load(old.stdout); o.pop("sops", None)
        if o == doc:
            print(f"    ok    {out} unchanged"); sys.exit(0)
fd, plain = tempfile.mkstemp(suffix=".yaml")
try:
    with os.fdopen(fd, "w") as f:
        yaml.safe_dump(doc, f, sort_keys=False)
    enc = subprocess.run(["sops", "--encrypt", "--filename-override", out,
                          "--input-type", "yaml", "--output-type", "yaml", plain],
                         capture_output=True, text=True)
    if enc.returncode != 0:
        sys.exit(f"sops failed for {out}: {enc.stderr.strip()}")
    header = "# Encrypted with SOPS (age). Written by scripts/do/67-website-repo-key.sh; do not edit by hand.\n"
    existed = os.path.exists(out)
    open(out, "w").write(header + enc.stdout)
    print(f"    ok    {out} {'updated' if existed else 'created'}")
finally:
    os.remove(plain)
d = yaml.safe_load(open(out))
for k, v in d["spec"]["secretTemplates"][0]["stringData"].items():
    if not str(v).startswith("ENC["):
        sys.exit(f"    FAIL  {out}: {k} is not encrypted. Do not commit; check .sops.yaml.")
print(f"    ok    {out} fully encrypted")
PY

echo
echo "Website repository key: done. Commit $OUT on your branch, then deploy."
