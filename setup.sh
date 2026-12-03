#!/usr/bin/env bash
# Idempotent setup of the Pi as an SMB backup target for the UniFi NAS.
# Run on the Pi as root from a checkout/copy of this repo (deploy.sh does this).
# Expects a btrfs filesystem labelled "backup" (see format-disk.sh).
set -euo pipefail
cd "$(dirname "$0")"

apt-get install -y -qq samba btrfs-progs smartmontools parted

# Hostname, following the UNAS convention ("NL - FL0 - INT - UNAS" / NL-FL0-INT-UNAS)
if [[ $(hostnamectl --pretty) != "NL - FL2 - INT - RPi" || $(hostname) != NL-FL2-INT-RPi ]]; then
  hostnamectl set-hostname --static NL-FL2-INT-RPi
  hostnamectl set-hostname --pretty "NL - FL2 - INT - RPi"
  sed -i 's/^127\.0\.1\.1\s.*/127.0.1.1\tNL-FL2-INT-RPi/' /etc/hosts
  systemctl restart avahi-daemon   # Avahi reads the hostname only at start
fi

# Mount the backup disk
uuid=$(blkid -L backup | xargs blkid -s UUID -o value)
mkdir -p /srv/backup
if ! grep -q "UUID=$uuid" /etc/fstab; then
  echo "UUID=$uuid /srv/backup btrfs noatime,nofail,x-systemd.device-timeout=30s 0 0" >> /etc/fstab
  systemctl daemon-reload
fi
mountpoint -q /srv/backup || mount /srv/backup

# Data written by the UNAS over SMB
[[ -d /srv/backup/data ]] || btrfs subvolume create /srv/backup/data

# SMB accounts (no shell login). The generated password is kept in /root/<user>-smb-password.
ensure_smb_user() {
  local user=$1 pwfile=/root/$1-smb-password pw
  id "$user" &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin "$user"
  if ! pdbedit -L | grep -q "^$user:"; then
    pw=$(openssl rand -base64 24)
    printf '%s\n%s\n' "$pw" "$pw" | smbpasswd -s -a "$user"
    install -m 600 /dev/null "$pwfile"
    echo "$pw" > "$pwfile"
  fi
}
ensure_smb_user backupwriter   # the UNAS writes backups as this account
ensure_smb_user backupreader   # read-only access for browsing/restoring
chown backupwriter:backupwriter /srv/backup/data
chmod 750 /srv/backup/data

# Config files
install -m 644 pi/etc/samba/smb.conf /etc/samba/smb.conf
testparm -s >/dev/null

systemctl disable --now nmbd 2>/dev/null || true
systemctl enable smbd
systemctl restart smbd
