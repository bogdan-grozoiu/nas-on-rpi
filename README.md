# nas-on-rpi

Have the RPi serve as a backup NAS for the UniFi NAS (`NL-FL0-INT-UNAS`, 192.168.5.6).

## How it works

```
UNAS ──(UniFi Drive backup task, SMB push)──▶ Pi: \\<pi>\unas-backup ──▶ /srv/backup/data
```

- The **UNAS starts the backup** and writes it to an SMB share on the Pi. The Pi never connects to the UNAS.
- The share `unas-backup` accepts two accounts: `backupwriter` (read/write, used by the UNAS) and `backupreader` (**read-only**, for browsing and restores). Guests and other users are refused.
- The Pi is the **last-resort copy** for data recovery. It takes **no snapshots**: snapshots and versioning are the UNAS's job. The Pi only stores what the UNAS pushes.

## Hardware

| Item | Value |
|---|---|
| Board | Raspberry Pi 4 Model B, 4 GB, Debian 12 (bookworm), hostname `NL-FL2-INT-RPi` (pretty name `NL - FL2 - INT - RPi`), mDNS `NL-FL2-INT-RPi.local`, IP 192.168.5.5/29 (same subnet as the UNAS) |
| Backup disk | Seagate ST3000DM008 3 TB (2.7 TiB) over USB (ASM1153), btrfs, label `backup`, mounted at `/srv/backup` |

## Files

| Path | Purpose |
|---|---|
| `format-disk.sh` | One-time, **destructive**: erase the disk and create the btrfs filesystem |
| `setup.sh` | Idempotent setup on the Pi: packages, fstab, `data` subvolume, `backupwriter` + `backupreader` accounts, Samba |
| `deploy.sh` | From a workstation: copy the repo to the Pi and run `setup.sh` |
| `pi/etc/samba/smb.conf` | Samba config (one share, `unas-backup`) |

## Deploy / change config

Edit files in this repo, then run:

```sh
./deploy.sh                 # defaults to NL-FL2-INT-RPi.local
./deploy.sh <pi-ip>         # if mDNS doesn't resolve
```

New disk (one time, erases it):

```sh
ssh <pi> 'sudo bash nas-on-rpi/format-disk.sh /dev/disk/by-id/ata-<model>_<serial> --yes-erase'
```

## Configure the backup on the UNAS

1. The UNAS must reach the Pi on **TCP 445**. Verified 2026-12-03 at the Pi's old address (192.168.3.37). At the new address 192.168.5.5 the Pi is on the UNAS's subnet, so no firewall rule is needed: the task's **Connect** succeeded on 2026-12-03.
2. Get the SMB password (it stays on the Pi and is never stored in git):
   ```sh
   ssh <pi> 'sudo cat /root/backupwriter-smb-password'
   ```
3. In UniFi Drive, create a backup task of type **Off-Site Backup**:
   - Source: **Select Data to Back Up**: the shares to back up (must fit in **2.7 TiB**; the UNAS currently holds ~5.0 TiB in total)
   - Destination → Server Type: **CIFS/SMB Server** (not "Remote NAS", which is for another UniFi NAS)
   - Server: the Pi's IP, Share: `unas-backup`, User: `backupwriter`, Password: the value from step 2
   - Backup Mode: **Update from Source**: new and changed files are copied, and files deleted on the UNAS **stay** on the Pi. This suits a last-resort copy. Don't use "Mirror Source", which also deletes on the Pi.
   - **Schedule**: tick it and choose e.g. nightly

   The UNAS creates one folder per task under `/srv/backup/data`, e.g. `NL - FL0 - INT - UNAS_FL2 - UNAS to RPi/`.
   First run measured at ~111 MiB/s (gigabit line rate), so roughly 2.5 h per TiB.

   With "Update from Source", the Pi only ever grows, so check free space now and then (see Checks).
   Files that change on the UNAS are overwritten on the Pi; older versions only exist in the UNAS snapshots.

## Restore

- **From Finder:** Go → Connect to Server → `smb://<pi>/unas-backup`, user `backupreader`, password from
  `ssh <pi> 'sudo cat /root/backupreader-smb-password'`. The share is hidden from network browsing, so type its name.
  `backupreader` is read-only: any write or delete is refused.
- On the Pi itself, the copy is at `/srv/backup/data` (owned by `backupwriter`, so read it with `sudo`).
- To copy something back to a workstation: `ssh <pi> 'sudo tar -C /srv/backup/data -cf - <path>' | tar -xf -`

## Checks

```sh
ssh <pi> 'df -h /srv/backup; sudo btrfs filesystem usage /srv/backup | head -8'
ssh <pi> 'sudo smartctl -d sat -H /dev/sda'
```

## Status (2026-12-03)

- Working end to end at the old address 192.168.3.37: an Off-Site Backup task (Update from Source, one share) backed up `pve_images` (5 files, 4.8 GiB) at ~111 MiB/s.
- The Pi is moved to its rack location. New IP: **192.168.5.5/29**, same subnet as the UNAS (192.168.5.6). Checked 2026-12-03: SSH works, `NL-FL2-INT-RPi.local` resolves to it, smbd is active, TCP 445 is open.
- The backup disk is mounted at `/srv/backup` after a reboot, SMART health PASSED, and the first backup's folder is intact (4.9 GiB used).
- The disk must be powered on **before** the Pi boots: the fstab entry is `nofail`, so a disk switched on later is not mounted until a reboot (or `sudo mount /srv/backup`). Samba refuses the share while `/srv/backup/data` is missing, so nothing is written to the SD card.
- The UNAS backup task points at 192.168.5.5; **Connect** succeeded on 2026-12-03. The move is complete.
- The share holds one task folder, `NL - FL0 - INT - UNAS_FL2 - UNAS to RPi` (`pve_images`, 4.8 GiB). The old test folder `..._OFFSITE - UNAS to RPi` was deleted on 2026-12-03 after its files were checksum-matched against the FL2 copy.

## Open decisions

- **Which UNAS shares to back up.** Postponed. The disk is 2.7 TiB and the UNAS uses ~5.0 TiB.
- **Samba is not restricted by IP** (`hosts allow`), because the Pi is moving subnets. Once the addresses are final, consider limiting it to the UNAS's IP.
