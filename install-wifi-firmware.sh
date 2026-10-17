#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
[[ $EUID == 0 ]] || { echo 'Run manually: sudo bash ./install-wifi-firmware.sh /mnt/j2-rootfs'; exit 1; }
[[ $# == 1 ]] || { echo 'Specify the mounted phone rootfs directory.'; exit 1; }
TARGET=$(realpath -- "$1")
[[ "$TARGET" != / && -f "$TARGET/etc/debian_version" ]] || { echo 'Target must be a Debian rootfs directory, not the host root.'; exit 1; }
SOURCE=firmware
CORE=firmware/wcnss
[[ -f "$CORE/wcnss.mdt" ]] || { echo "Extract Samsung stock WCNSS firmware first."; exit 1; }
# Preserve any existing firmware before replacing it.
BACKUP="$TARGET/var/backups/wcnss-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP" "$TARGET/lib/firmware/wlan/prima"
for f in "$CORE"/wcnss.*; do
  name=${f##*/}
  if [[ -e "$TARGET/lib/firmware/$name" ]]; then
    cp -a "$TARGET/lib/firmware/$name" "$BACKUP/"
  fi
  install -m 0644 "$f" "$TARGET/lib/firmware/$name"
done
for name in WCNSS_cfg.dat WCNSS_qcom_cfg.ini WCNSS_qcom_wlan_nv.bin; do
  if [[ -e "$TARGET/lib/firmware/wlan/prima/$name" ]]; then
    cp -a "$TARGET/lib/firmware/wlan/prima/$name" "$BACKUP/"
  fi
  install -m 0644 "$SOURCE/wlan/prima/$name" "$TARGET/lib/firmware/wlan/prima/$name"
done
install -m 0644 firmware/README.md "$BACKUP/firmware-provenance.md"
sync
echo 'Installed Samsung stock WCNSS core and Samsung J2 NV/config. Reboot the phone to test.'
echo "Existing files, if any, were backed up to $BACKUP"
