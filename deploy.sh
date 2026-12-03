#!/usr/bin/env bash
# Push this repo to the Pi and apply it.  Usage: ./deploy.sh [pi-host]
set -euo pipefail
host=${1:-NL-FL2-INT-RPi.local}
cd "$(dirname "$0")"
rsync -a --delete --exclude .git ./ "$host:nas-on-rpi/"
ssh "$host" 'sudo bash nas-on-rpi/setup.sh'
