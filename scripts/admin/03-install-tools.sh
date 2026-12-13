#!/usr/bin/env bash
# 03-install-tools.sh  [CHANGES THIS SERVER]
# Installs the pinned tools for developing and deploying Polyclave, for every user of this
# server: git, gh, OpenTofu, doctl, kubectl, helm, argocd, sops, age, plus shellcheck,
# yamllint, jq, tmux and shell completion. Every download is checked against the checksum
# its project publishes. Safe to re-run: a tool already at its pinned version is skipped.
# Run as your development account:  sudo bash 03-install-tools.sh
set -euo pipefail

# ------------------------------------------------------------------ pinned versions
# Kept in step with versions.lock in the repo. Change on a branch, test, merge.
TOFU_VERSION=1.13.11
DOCTL_VERSION=2.17.0
KUBECTL_VERSION=1.36.8      # within one minor of the cluster (K8S_MINOR_DO)
HELM_VERSION=4.3.3
ARGOCD_VERSION=3.6.6
SOPS_VERSION=3.13.3
GH_VERSION=2.107.0
CRANE_VERSION=0.22.1      # copies container images into our mirror
K9S_VERSION=0.60.0        # terminal dashboard for the cluster

die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
ok()  { printf '    ok    %s\n' "$*"; }
[ "$(id -u)" -eq 0 ] || die "run with sudo:  sudo bash $0"
[ "$(uname -m)" = "x86_64" ] || die "written for x86_64 (amd64) servers."
grep -qi ubuntu /etc/os-release || die "this script is written for Ubuntu."

cat <<MSG
This will CHANGE this server:
  - install from Ubuntu: git curl unzip jq make tmux shellcheck yamllint age python3-yaml bash-completion
  - install into /usr/local/bin, checksum-verified:
      OpenTofu $TOFU_VERSION, doctl $DOCTL_VERSION, kubectl $KUBECTL_VERSION, helm $HELM_VERSION,
      argocd $ARGOCD_VERSION, sops $SOPS_VERSION, gh $GH_VERSION, crane $CRANE_VERSION,
      k9s $K9S_VERSION
  - add shell completion for kubectl, helm, doctl, gh and argocd
Tools already at these versions are left alone.
MSG
read -r -p "Go ahead? [y/N] " a
[[ "$a" =~ ^[Yy]$ ]] || { echo "Aborted, nothing changed."; exit 0; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"

# fetch URL -> downloads to a file named after the URL's last part (curl shows a progress bar)
fetch() { curl -fL --progress-bar -o "$(basename "$1")" "$1" || die "download failed: $1"; }

# verify FILE CHECKSUM_FILE -> checks FILE against its line in a published checksum list
verify() {
  grep -E "[[:space:]]\*?$1\$" "$2" | sha256sum -c --quiet - || die "checksum mismatch for $1. Nothing installed from it."
}

# have NAME VERSION COMMAND... -> true when NAME is installed and its version output contains VERSION
have() {
  local name="$1" ver="$2"; shift 2
  if command -v "$name" >/dev/null 2>&1 && "$@" 2>/dev/null | grep -q "$ver"; then
    ok "$name $ver already installed"; return 0
  fi
  return 1
}

echo "==> Ubuntu packages (takes a minute)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq git curl unzip jq make tmux shellcheck yamllint age python3-yaml bash-completion ca-certificates >/dev/null
ok "git $(git --version | awk '{print $3}'), age $(age --version), shellcheck, yamllint, jq, tmux"

echo "==> OpenTofu $TOFU_VERSION"
if ! have tofu "v$TOFU_VERSION" tofu version; then
  f="tofu_${TOFU_VERSION}_linux_amd64.tar.gz"
  fetch "https://github.com/opentofu/opentofu/releases/download/v$TOFU_VERSION/$f"
  fetch "https://github.com/opentofu/opentofu/releases/download/v$TOFU_VERSION/tofu_${TOFU_VERSION}_SHA256SUMS"
  verify "$f" "tofu_${TOFU_VERSION}_SHA256SUMS"
  tar xzf "$f" tofu && install -m 755 tofu /usr/local/bin/tofu
  ok "installed"
fi

echo "==> doctl $DOCTL_VERSION"
if ! have doctl "$DOCTL_VERSION" doctl version; then
  f="doctl-${DOCTL_VERSION}-linux-amd64.tar.gz"
  fetch "https://github.com/digitalocean/doctl/releases/download/v$DOCTL_VERSION/$f"
  fetch "https://github.com/digitalocean/doctl/releases/download/v$DOCTL_VERSION/doctl-${DOCTL_VERSION}-checksums.sha256"
  verify "$f" "doctl-${DOCTL_VERSION}-checksums.sha256"
  tar xzf "$f" doctl && install -m 755 doctl /usr/local/bin/doctl
  ok "installed"
fi

echo "==> kubectl $KUBECTL_VERSION"
if ! have kubectl "v$KUBECTL_VERSION" kubectl version --client; then
  fetch "https://dl.k8s.io/release/v$KUBECTL_VERSION/bin/linux/amd64/kubectl"
  fetch "https://dl.k8s.io/release/v$KUBECTL_VERSION/bin/linux/amd64/kubectl.sha256"
  echo "$(cat kubectl.sha256)  kubectl" | sha256sum -c --quiet - || die "checksum mismatch for kubectl."
  install -m 755 kubectl /usr/local/bin/kubectl
  ok "installed"
fi

echo "==> helm $HELM_VERSION"
if ! have helm "v$HELM_VERSION" helm version --short; then
  f="helm-v${HELM_VERSION}-linux-amd64.tar.gz"
  fetch "https://get.helm.sh/$f"
  fetch "https://get.helm.sh/$f.sha256sum"
  verify "$f" "$f.sha256sum"
  tar xzf "$f" linux-amd64/helm && install -m 755 linux-amd64/helm /usr/local/bin/helm
  ok "installed"
fi

echo "==> argocd $ARGOCD_VERSION"
if ! have argocd "v$ARGOCD_VERSION" argocd version --client --short; then
  fetch "https://github.com/argoproj/argo-cd/releases/download/v$ARGOCD_VERSION/argocd-linux-amd64"
  fetch "https://github.com/argoproj/argo-cd/releases/download/v$ARGOCD_VERSION/cli_checksums.txt"
  verify argocd-linux-amd64 cli_checksums.txt
  install -m 755 argocd-linux-amd64 /usr/local/bin/argocd
  ok "installed"
fi

echo "==> sops $SOPS_VERSION"
if ! have sops "$SOPS_VERSION" sops --version; then
  f="sops-v${SOPS_VERSION}.linux.amd64"
  fetch "https://github.com/getsops/sops/releases/download/v$SOPS_VERSION/$f"
  fetch "https://github.com/getsops/sops/releases/download/v$SOPS_VERSION/sops-v${SOPS_VERSION}.checksums.txt"
  verify "$f" "sops-v${SOPS_VERSION}.checksums.txt"
  install -m 755 "$f" /usr/local/bin/sops
  ok "installed"
fi

echo "==> gh $GH_VERSION"
if ! have gh "$GH_VERSION" gh --version; then
  f="gh_${GH_VERSION}_linux_amd64.tar.gz"
  fetch "https://github.com/cli/cli/releases/download/v$GH_VERSION/$f"
  fetch "https://github.com/cli/cli/releases/download/v$GH_VERSION/gh_${GH_VERSION}_checksums.txt"
  verify "$f" "gh_${GH_VERSION}_checksums.txt"
  tar xzf "$f" "gh_${GH_VERSION}_linux_amd64/bin/gh" && install -m 755 "gh_${GH_VERSION}_linux_amd64/bin/gh" /usr/local/bin/gh
  ok "installed"
fi

echo "==> crane $CRANE_VERSION"
if ! have crane "$CRANE_VERSION" crane version; then
  f="go-containerregistry_Linux_x86_64.tar.gz"
  fetch "https://github.com/google/go-containerregistry/releases/download/v$CRANE_VERSION/$f"
  fetch "https://github.com/google/go-containerregistry/releases/download/v$CRANE_VERSION/checksums.txt"
  verify "$f" checksums.txt
  tar xzf "$f" crane && install -m 755 crane /usr/local/bin/crane
  ok "installed"
fi

echo "==> k9s $K9S_VERSION"
if ! have k9s "$K9S_VERSION" k9s version --short; then
  f="k9s_Linux_amd64.tar.gz"
  fetch "https://github.com/derailed/k9s/releases/download/v$K9S_VERSION/$f"
  fetch "https://github.com/derailed/k9s/releases/download/v$K9S_VERSION/checksums.sha256"
  verify "$f" checksums.sha256
  tar xzf "$f" k9s && install -m 755 k9s /usr/local/bin/k9s
  ok "installed"
fi

echo "==> Shell completion"
for t in kubectl helm doctl gh argocd; do
  case "$t" in
    doctl) doctl completion bash > "/etc/bash_completion.d/$t" ;;
    gh)    gh completion -s bash > "/etc/bash_completion.d/$t" ;;
    *)     "$t" completion bash > "/etc/bash_completion.d/$t" ;;
  esac
done
ok "kubectl helm doctl gh argocd (active in new logins)"

cat <<MSG

Installed versions:
  $(tofu version | head -1)
  doctl $(doctl version | head -1 | awk '{print $3}')
  kubectl $(kubectl version --client 2>/dev/null | head -1 | awk '{print $3}')
  helm $(helm version --short)
  $(argocd version --client --short 2>/dev/null | head -1)
  $(sops --version 2>/dev/null | head -1)
  $(gh --version | head -1)
  crane $(crane version)
  k9s $(k9s version --short 2>/dev/null | grep -i version | awk '{print $2}')

Next, as yourself (no sudo):  bash 04-setup-github.sh
MSG
