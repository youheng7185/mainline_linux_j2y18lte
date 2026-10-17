#!/usr/bin/env bash
set -Eeuo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
[[ $EUID == 0 ]] || { echo 'Run manually: sudo bash ./build-rootfs.sh'; exit 1; }
BASE=$PWD
ROOT=$BASE/rootfs
OUT=$BASE/output
mkdir -p "$ROOT" "$OUT"
exec > >(tee -a "$BASE/build.log") 2>&1
cleanup() {
  for p in dev/pts dev proc sys; do
    if mountpoint -q "$ROOT/$p"; then umount -R "$ROOT/$p"; fi
  done
}
trap cleanup EXIT
# Register ARM64 execution only when the host has no working handler.
if ! test -f /proc/sys/fs/binfmt_misc/register; then
  mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc
fi
if [[ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 && ! -f /proc/sys/fs/binfmt_misc/debian-rootfs-aarch64 ]]; then
  printf ':debian-rootfs-aarch64:M::\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-aarch64-static:CF\n' > /proc/sys/fs/binfmt_misc/register
fi
if [[ ! -f "$ROOT/etc/debian_version" ]]; then
  debootstrap --arch=arm64 --foreign --variant=minbase --include=ca-certificates trixie "$ROOT" https://deb.debian.org/debian
fi
if [[ ! -f "$ROOT/.second-stage-complete" ]]; then
  cp /usr/bin/qemu-aarch64-static "$ROOT/usr/bin/"
  chroot "$ROOT" /debootstrap/debootstrap --second-stage
  touch "$ROOT/.second-stage-complete"
fi
cp -L /etc/resolv.conf "$ROOT/etc/resolv.conf"
mountpoint -q "$ROOT/dev" || mount --rbind /dev "$ROOT/dev"
mount --make-rslave "$ROOT/dev"
mountpoint -q "$ROOT/proc" || mount -t proc proc "$ROOT/proc"
mountpoint -q "$ROOT/sys" || mount -t sysfs sysfs "$ROOT/sys"
mount --make-rslave "$ROOT/sys"
cat > "$ROOT/etc/apt/sources.list" <<'SOURCES'
deb https://deb.debian.org/debian trixie main contrib non-free-firmware
deb https://deb.debian.org/debian trixie-updates main contrib non-free-firmware
deb https://security.debian.org/debian-security trixie-security main contrib non-free-firmware
SOURCES
cp configure-rootfs.sh "$ROOT/tmp/configure-rootfs.sh"
chroot "$ROOT" /bin/bash /tmp/configure-rootfs.sh
install -m 0755 init-xfce "$ROOT/init"
bash ./install-wifi-firmware.sh "$ROOT"
cleanup
cp -L "$ROOT"/boot/vmlinuz-* "$OUT/vmlinuz"
cp -L "$ROOT"/boot/initrd.img-* "$OUT/initrd.img"
# Outputs are regular files; this never writes a physical disk.
if [[ -e "$OUT/debian-arm64-xfce.ext4" ]]; then
  echo 'Output image exists. Move it aside before rebuilding.'
  exit 1
fi
truncate -s 10G "$OUT/debian-arm64-xfce.ext4"
mkfs.ext4 -F -L debian-rootfs -d "$ROOT" "$OUT/debian-arm64-xfce.ext4"
tar --numeric-owner --xattrs --acls -C "$ROOT" -cpf "$OUT/debian-arm64-xfce.tar" .
sha256sum "$OUT"/debian-arm64-xfce.* > "$OUT/SHA256SUMS"
if [[ -n ${SUDO_UID:-} && -n ${SUDO_GID:-} ]]; then
  chown -R "$SUDO_UID:$SUDO_GID" "$OUT"
fi
echo 'Build finished. QEMU desktop and keyboard verification is still required.'
