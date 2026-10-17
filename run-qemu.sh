#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
mkdir -p output
# Writable overlay preserves the deployable image during tests.
if [[ ! -f output/qemu-test.qcow2 ]]; then
  qemu-img create -f qcow2 -F raw -b "$PWD/output/debian-arm64-xfce.ext4" output/qemu-test.qcow2
fi
exec qemu-system-aarch64 \
  -machine virt -cpu cortex-a53 -accel tcg,thread=multi -smp 4 -m 2048 \
  -kernel output/vmlinuz -initrd output/initrd.img \
  -append 'root=/dev/vda rw rootwait console=ttyAMA0 console=tty0' \
  -drive file=output/qemu-test.qcow2,format=qcow2,if=virtio \
  -device virtio-gpu-pci -device qemu-xhci -device usb-tablet -device usb-kbd \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-:22 -device virtio-net-pci,netdev=net0 \
  -vnc 127.0.0.1:1 -monitor unix:output/monitor.sock,server=on,wait=off \
  -serial file:output/serial.log -display none "$@"
