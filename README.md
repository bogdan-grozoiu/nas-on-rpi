# nas-on-rpi

Have the RPi serve as a backup NAS for the UniFi NAS (`NL-FL0-INT-UNAS`, 192.168.5.6).

## How it works

```
UNAS ──(UniFi Drive backup task, SMB push)──▶ Pi: \\<pi>\unas-backup ──▶ /srv/backup/data
                                                       daily 07:00 ──▶ /srv/backup/snapshots/YYYY-MM-DD (read-only)
```

- The **UNAS starts the backup** and writes it to an SMB share on the Pi. The Pi never connects to the UNAS.
- The share `unas-backup` accepts only the `unasbackup` account. Guests and other users are refused.
- Every day at 07:00 the Pi takes a **read-only btrfs snapshot** of the backup. Snapshots can't be reached over SMB, so if a deletion or ransomware on the UNAS gets carried into the backup, older snapshots are still intact.
  Retention: the 14 most recent days, the newest snapshot of each of the last 8 weeks, and the newest of each of the last 6 months.

## Hardware

| Item | Value |
|---|---|
| Board | Raspberry Pi 4 Model B, 4 GB, Debian 12 (bookworm), hostname `raspberrypod` |
| Backup disk | Seagate ST3000DM008 3 TB (2.7 TiB) over USB (ASM1153), btrfs, label `backup`, mounted at `/srv/backup` |

## Files

| Path | Purpose |
|---|---|
| `format-disk.sh` | One-time, **destructive**: erase the disk and create the btrfs filesystem |
| `setup.sh` | Idempotent setup on the Pi: packages, fstab, subvolumes, `unasbackup` user, Samba, snapshot timer |
| `deploy.sh` | From a workstation: copy the repo to the Pi and run `setup.sh` |
| `pi/etc/samba/smb.conf` | Samba config (one share, `unas-backup`) |
| `pi/usr/local/sbin/backup-snapshot` | Snapshot + prune script |
| `pi/etc/systemd/system/backup-snapshot.{service,timer}` | Daily run at 07:00 |

## Deploy / change config

Edit files in this repo, then run:

```sh
./deploy.sh 192.168.3.37   # or the Pi's new address after it moves next to the UNAS
```

New disk (one time, erases it):

```sh
ssh <pi> 'sudo bash nas-on-rpi/format-disk.sh /dev/disk/by-id/ata-<model>_<serial> --yes-erase'
```

## Configure the backup on the UNAS

1. In the UniFi network, allow the UNAS to reach the Pi on **TCP 445**. Once the Pi moves next to the UNAS this is probably already allowed.
2. Get the SMB password (it stays on the Pi and is never stored in git):
   ```sh
   ssh <pi> 'sudo cat /root/unas-backup-smb-password'
   ```
3. In UniFi Drive: **Backup → Create backup task → SMB/CIFS server** (exact UI labels not verified)
   - Server: the Pi's IP
   - Share: `unas-backup`
   - User: `unasbackup`
   - Password: the value from step 2
   - Source: the shares to back up (must fit in **2.7 TiB**; the UNAS currently holds ~5.0 TiB in total)
   - Schedule: nightly, so that it **finishes before 07:00** (the time of the Pi's snapshot)

## Restore

- The current copy is at `/srv/backup/data`; older versions are at `/srv/backup/snapshots/<date>/`.
- To copy something back to a workstation: `rsync -a <pi>:/srv/backup/snapshots/<date>/<path> ./` (needs `sudo` on the Pi, or copy as root to a readable place first).

## Checks

```sh
ssh <pi> 'df -h /srv/backup; sudo btrfs filesystem usage /srv/backup | head -8'
ssh <pi> 'ls /srv/backup/snapshots; systemctl list-timers backup-snapshot.timer'
ssh <pi> 'journalctl -u backup-snapshot -n 20; sudo smartctl -d sat -H /dev/sda'
```

## Open decisions

- **Which UNAS shares to back up.** Postponed. The disk is 2.7 TiB and the UNAS uses ~5.0 TiB.
- **Serving the backup back over the network** (e.g. a read-only SMB share with the snapshots for browsing from Finder). Not set up yet.
- **Samba is not restricted by IP** (`hosts allow`), because the Pi is moving subnets. Once the addresses are final, consider limiting it to the UNAS's IP.
