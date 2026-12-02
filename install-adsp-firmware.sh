#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
[[ $EUID == 0 ]] || { echo 'Run manually: sudo bash ./install-adsp-firmware.sh /mnt/j2-rootfs'; exit 1; }
[[ $# == 1 ]] || { echo 'Specify the mounted phone rootfs directory.'; exit 1; }
TARGET=$(realpath -- "$1")
[[ "$TARGET" != / && -f "$TARGET/etc/debian_version" ]] || { echo 'Target must be a Debian rootfs directory, not the host root.'; exit 1; }
SOURCE=firmware/adsp
[[ -f "$SOURCE/adsp.mdt" ]] || { echo "Extract the Samsung stock ADSP firmware first."; exit 1; }
# Preserve any existing firmware before replacing it.
BACKUP="$TARGET/var/backups/adsp-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP" "$TARGET/lib/firmware"
for f in "$SOURCE"/adsp.*; do
  name=${f##*/}
  if [[ -e "$TARGET/lib/firmware/$name" ]]; then
    cp -a "$TARGET/lib/firmware/$name" "$BACKUP/"
  fi
  install -m 0644 "$f" "$TARGET/lib/firmware/$name"
done
install -m 0644 "$SOURCE/README.md" "$BACKUP/firmware-provenance.md"
sync
echo 'Installed Samsung stock ADSP firmware. Reboot the phone to test audio.'
echo "Existing files, if any, were backed up to $BACKUP"
