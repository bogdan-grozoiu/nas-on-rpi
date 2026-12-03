#!/usr/bin/env bash
# Idempotent setup of the Pi as an SMB backup target for the UniFi NAS.
# Run on the Pi as root from a checkout/copy of this repo (deploy.sh does this).
# Expects a btrfs filesystem labelled "backup" (see format-disk.sh).
set -euo pipefail
cd "$(dirname "$0")"

apt-get install -y -qq samba btrfs-progs smartmontools parted

# Mount the backup disk
uuid=$(blkid -L backup | xargs blkid -s UUID -o value)
mkdir -p /srv/backup
if ! grep -q "UUID=$uuid" /etc/fstab; then
  echo "UUID=$uuid /srv/backup btrfs noatime,nofail,x-systemd.device-timeout=30s 0 0" >> /etc/fstab
  systemctl daemon-reload
fi
mountpoint -q /srv/backup || mount /srv/backup

# Layout: data (written by the UNAS over SMB) and snapshots (read-only history)
[[ -d /srv/backup/data ]] || btrfs subvolume create /srv/backup/data
mkdir -p /srv/backup/snapshots
chmod 700 /srv/backup/snapshots

# Service account the UNAS logs in as
id unasbackup &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin unasbackup
chown unasbackup:unasbackup /srv/backup/data
chmod 750 /srv/backup/data
if ! pdbedit -L | grep -q '^unasbackup:'; then
  pw=$(openssl rand -base64 24)
  printf '%s\n%s\n' "$pw" "$pw" | smbpasswd -s -a unasbackup
  install -m 600 /dev/null /root/unas-backup-smb-password
  echo "$pw" > /root/unas-backup-smb-password
fi

# Config files
install -m 644 pi/etc/samba/smb.conf /etc/samba/smb.conf
install -m 755 pi/usr/local/sbin/backup-snapshot /usr/local/sbin/backup-snapshot
install -m 644 pi/etc/systemd/system/backup-snapshot.service pi/etc/systemd/system/backup-snapshot.timer /etc/systemd/system/
testparm -s >/dev/null

systemctl daemon-reload
systemctl disable --now nmbd 2>/dev/null || true
systemctl enable smbd
systemctl restart smbd
systemctl enable --now backup-snapshot.timer
