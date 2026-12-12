#!/usr/bin/env bash
# 02-harden-server.sh  [CHANGES THIS SERVER]
# Run once, as your development account:  sudo bash 02-harden-server.sh [username]
# Turns off root login and password login over SSH, allows only your account to log in
# over SSH, turns on the firewall (SSH only), turns on automatic security updates, sets the
# hostname and time zone, and adds swap on small droplets. Checks first that your own key
# login and sudo work, so you cannot lock yourself out. Shows every change and asks first.
set -euo pipefail

USERNAME="${1:-${SUDO_USER:-rajmarsmarni}}"
NEW_HOSTNAME="${NEW_HOSTNAME:-polyclave-admin}"
TIMEZONE="${TIMEZONE:-America/Los_Angeles}"

die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
ok()  { printf '    ok    %s\n' "$*"; }
[ "$(id -u)" -eq 0 ] || die "run with sudo:  sudo bash $0"
grep -qi ubuntu /etc/os-release || die "this script is written for Ubuntu."

echo "==> Safety checks (read-only)"
id "$USERNAME" >/dev/null 2>&1 || die "user $USERNAME does not exist. Run 01-create-dev-user.sh first."
id -nG "$USERNAME" | tr ' ' '\n' | grep -qx sudo || die "$USERNAME is not in the sudo group."
ok "$USERNAME exists and is in the sudo group"
[ -s "/home/$USERNAME/.ssh/authorized_keys" ] || die "$USERNAME has no SSH key; you would be locked out."
ok "$USERNAME has an SSH key"
[ "$(passwd -S "$USERNAME" | awk '{print $2}')" = "P" ] || die "$USERNAME has no password, so sudo would not work. Run: passwd $USERNAME"
ok "$USERNAME has a sudo password"
if [ "${SUDO_USER:-}" != "$USERNAME" ]; then
  echo "    WARN  you are not running this as $USERNAME. Best practice: log in as $USERNAME first to prove the key works."
  read -r -p "    Continue anyway? [y/N] " a
  [[ "$a" =~ ^[Yy]$ ]] || exit 0
else
  ok "you are logged in as $USERNAME, so key login works"
fi

MEM_MB="$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)"
ADD_SWAP=no
if [ "$MEM_MB" -lt 2048 ] && [ -z "$(swapon --show)" ]; then ADD_SWAP=yes; fi

cat <<MSG

This will CHANGE this server:
  - SSH: no root login, no password login, only $USERNAME may log in (key only)
    (file /etc/ssh/sshd_config.d/10-polyclave.conf; your open session stays connected)
  - firewall (ufw): allow SSH, block all other incoming traffic
  - automatic security updates (unattended-upgrades)
  - hostname: $NEW_HOSTNAME, time zone: $TIMEZONE
MSG
[ "$ADD_SWAP" = yes ] && echo "  - 2 GB swap file (this droplet has ${MEM_MB} MB of memory and no swap)"
echo
read -r -p "Go ahead? [y/N] " a
[[ "$a" =~ ^[Yy]$ ]] || { echo "Aborted, nothing changed."; exit 0; }

echo "==> SSH"
cat > /etc/ssh/sshd_config.d/10-polyclave.conf <<CONF
# Polyclave admin server. Loaded before 50-cloud-init.conf, so these settings win.
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowUsers $USERNAME
CONF
sshd -t || { rm -f /etc/ssh/sshd_config.d/10-polyclave.conf; die "SSH settings failed the test and were removed. Nothing else changed."; }
systemctl restart ssh
ok "root and password login off, only $USERNAME allowed"

echo "==> Firewall"
ufw allow OpenSSH >/dev/null
ufw --force enable >/dev/null
ok "$(ufw status | head -1)"

echo "==> Automatic security updates (takes a minute)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq unattended-upgrades >/dev/null
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
ok "on"

echo "==> Hostname and time zone"
hostnamectl set-hostname "$NEW_HOSTNAME"
grep -q "$NEW_HOSTNAME" /etc/hosts || echo "127.0.1.1 $NEW_HOSTNAME" >> /etc/hosts
timedatectl set-timezone "$TIMEZONE"
ok "$NEW_HOSTNAME, $(date +%Z)"

if [ "$ADD_SWAP" = yes ]; then
  echo "==> Swap"
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile >/dev/null && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  ok "2 GB swap on"
fi

IP="$(hostname -I | awk '{print $1}')"
cat <<MSG

Done. Before closing this window, check in a NEW terminal on your PC:
  ssh $USERNAME@$IP     should work
  ssh root@$IP          should be refused
If you are ever locked out, use the Recovery Console in the DigitalOcean control panel.
MSG
