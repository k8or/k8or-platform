#!/usr/bin/env bash
# 01-create-dev-user.sh  [CHANGES THIS SERVER]
# Run once as root on the new admin server. Creates your development account with its
# own group and sudo rights, sets its sudo password, and installs your SSH key for it.
# Changes nothing else; root login stays on until you run 02-harden-server.sh.
# Usage: bash 01-create-dev-user.sh [username]      (default: rajmarsmarni)
set -euo pipefail

USERNAME="${1:-rajmarsmarni}"

die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "run this as root."
grep -qi ubuntu /etc/os-release || die "this script is written for Ubuntu."

# Where the key for the new account comes from: root's own keys if the droplet was
# created with an SSH key, otherwise a key you paste in.
KEY_SOURCE=""
if [ -s /root/.ssh/authorized_keys ]; then
  KEY_SOURCE="root's authorized_keys ($(grep -c '^ssh-\|^ecdsa-' /root/.ssh/authorized_keys) key(s))"
else
  echo "Root has no SSH key. Paste your PUBLIC key (one line starting with ssh-ed25519 or ssh-rsa):"
  read -r PASTED_KEY
  case "$PASTED_KEY" in ssh-ed25519\ *|ssh-rsa\ *|ecdsa-sha2-*) KEY_SOURCE="the key you pasted" ;; *) die "that does not look like a public key." ;; esac
fi

cat <<MSG

This will CHANGE this server:
  - create user $USERNAME with home /home/$USERNAME, shell bash, and its own group $USERNAME
    (skipped if the user already exists)
  - add $USERNAME to the sudo group
  - ask you to set the password $USERNAME will type for sudo
  - install SSH login for $USERNAME from $KEY_SOURCE
Nothing else is changed. Root login keeps working.
MSG
read -r -p "Go ahead? [y/N] " a
[[ "$a" =~ ^[Yy]$ ]] || { echo "Aborted, nothing changed."; exit 0; }

if id "$USERNAME" >/dev/null 2>&1; then
  echo "User $USERNAME already exists, keeping it."
else
  adduser --disabled-password --gecos "Raj Mars Marni" "$USERNAME"
fi
usermod -aG sudo "$USERNAME"

echo
echo "Set the sudo password for $USERNAME (you type it when you run sudo; SSH login uses your key):"
passwd "$USERNAME"

install -d -m 700 -o "$USERNAME" -g "$USERNAME" "/home/$USERNAME/.ssh"
AUTH="/home/$USERNAME/.ssh/authorized_keys"
if [ -s /root/.ssh/authorized_keys ]; then
  cp /root/.ssh/authorized_keys "$AUTH"
else
  printf '%s\n' "$PASTED_KEY" >> "$AUTH"
fi
chown "$USERNAME:$USERNAME" "$AUTH"
chmod 600 "$AUTH"

IP="$(hostname -I | awk '{print $1}')"
cat <<MSG

Done. $USERNAME: groups $(id -nG "$USERNAME" | tr ' ' ',').

Now TEST before closing this root window:
  1. In a NEW terminal on your PC:   ssh $USERNAME@$IP
  2. On the server, as $USERNAME:    sudo -v      (type the sudo password; no error = sudo works)
When both work, copy 02-harden-server.sh to the server and run it as $USERNAME:
  sudo bash 02-harden-server.sh
MSG
