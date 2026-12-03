#!/usr/bin/env bash
# ONE-TIME, DESTRUCTIVE: erase the backup disk and create a btrfs filesystem labelled "backup".
# Run on the Pi:  sudo ./format-disk.sh /dev/disk/by-id/ata-ST3000DM008-2DM166_Z505CM6P --yes-erase
set -euo pipefail

disk=${1:?usage: $0 /dev/disk/by-id/<disk> --yes-erase}
[[ ${2:-} == --yes-erase ]] || { echo "refusing without --yes-erase" >&2; exit 1; }
[[ $disk == /dev/disk/by-id/* ]] || { echo "pass the disk by /dev/disk/by-id/ path" >&2; exit 1; }
if lsblk -no MOUNTPOINT "$disk" | grep -q .; then
  echo "$disk has mounted partitions; unmount first" >&2; exit 1
fi

wipefs --all "$disk"
parted --script "$disk" mklabel gpt mkpart backup btrfs 1MiB 100%
partprobe "$disk"
udevadm settle
mkfs.btrfs -f -L backup "${disk}-part1"
