#!/usr/bin/env bash
# 04-setup-github.sh  [CHANGES YOUR ACCOUNT ON THIS SERVER, READ-ONLY ON GITHUB]
# Run as yourself, without sudo:  bash 04-setup-github.sh
# Sets your Git identity, signs you in to GitHub with a one-time code you confirm in any
# browser (phone works), clones the Polyclave repo into ~/github/polyclave, and prepares
# ~/.polyclave for your DigitalOcean settings. Changes nothing on GitHub.
set -euo pipefail

GIT_NAME="Raj Mars Marni"
GITHUB_USER="rajmarsmarni"
REPO="polyclave/polyclave"
SRC_DIR="$HOME/github"
WORK_BRANCH="feat/phase-1-cluster"

die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
ok()  { printf '    ok    %s\n' "$*"; }
[ "$(id -u)" -ne 0 ] || die "run as yourself, not root or sudo."
command -v gh >/dev/null 2>&1 || die "gh not found. Run: sudo bash 03-install-tools.sh"

CURRENT_EMAIL="$(git config --global user.email || true)"
cat <<MSG
Which email should your commits carry? It is public on every commit in a public repo.
GitHub's private address keeps your real email off them; find it at
github.com/settings/emails (it looks like 12345678+$GITHUB_USER@users.noreply.github.com).
MSG
read -r -p "Commit email${CURRENT_EMAIL:+ [$CURRENT_EMAIL]}: " GIT_EMAIL
GIT_EMAIL="${GIT_EMAIL:-$CURRENT_EMAIL}"
[[ "$GIT_EMAIL" == *@* ]] || die "that is not an email address."

cat <<MSG

This will CHANGE your account on this server:
  - Git identity: $GIT_NAME <$GIT_EMAIL>, default branch main, Unix line endings,
    first push of a new branch sets its upstream
  - sign in to GitHub as $GITHUB_USER (you confirm a one-time code in a browser) with
    access to repos and workflow files, and let git use that sign-in
  - clone $REPO into $SRC_DIR/polyclave (skipped if it is already there)
  - create ~/.polyclave with a copy of the DigitalOcean settings template (skipped if present)
Nothing on GitHub is changed.
MSG
read -r -p "Go ahead? [y/N] " a
[[ "$a" =~ ^[Yy]$ ]] || { echo "Aborted, nothing changed."; exit 0; }

echo "==> Git identity"
git config --global user.name "$GIT_NAME"
git config --global user.email "$GIT_EMAIL"
git config --global init.defaultBranch main
git config --global core.autocrlf input
git config --global pull.rebase false
git config --global push.autoSetupRemote true
ok "$(git config --global user.name) <$(git config --global user.email)>"

echo "==> GitHub sign-in"
if gh auth status --hostname github.com >/dev/null 2>&1; then
  ok "already signed in"
else
  echo "    gh shows a code and a link. Open github.com/login/device on any device,"
  echo "    sign in as $GITHUB_USER, and enter the code. Ignore any 'failed to open browser' line."
  gh auth login --hostname github.com --git-protocol https --web --scopes workflow
fi
LOGIN="$(gh api user --jq .login)"
[ "$LOGIN" = "$GITHUB_USER" ] || die "signed in as $LOGIN, expected $GITHUB_USER. Run: gh auth logout, then this script again."
gh auth setup-git
ok "signed in as $LOGIN; git uses this sign-in for github.com"

echo "==> Repository"
mkdir -p "$SRC_DIR"
if [ -d "$SRC_DIR/polyclave/.git" ]; then
  ok "$SRC_DIR/polyclave already exists"
else
  git clone "https://github.com/$REPO.git" "$SRC_DIR/polyclave"
fi
cd "$SRC_DIR/polyclave"
git fetch --quiet origin
if git show-ref --verify --quiet "refs/remotes/origin/$WORK_BRANCH"; then
  git switch --quiet "$WORK_BRANCH" 2>/dev/null || git switch --quiet -c "$WORK_BRANCH" --track "origin/$WORK_BRANCH"
  ok "on branch $WORK_BRANCH"
else
  ok "on branch $(git branch --show-current)"
fi

echo "==> Settings folder"
install -d -m 700 "$HOME/.polyclave"
if [ -f "$HOME/.polyclave/do.env" ]; then
  ok "$HOME/.polyclave/do.env already exists, left alone"
elif [ -f scripts/do/do.env.example ]; then
  install -m 600 scripts/do/do.env.example "$HOME/.polyclave/do.env"
  ok "$HOME/.polyclave/do.env created from the template (fill it in next)"
else
  ok "$HOME/.polyclave created (the settings template arrives with the Phase 1 branch)"
fi

cat <<MSG

Done. Your project: $SRC_DIR/polyclave   (cd ~/github/polyclave)
Check:  git status    and    gh repo view $REPO
MSG
