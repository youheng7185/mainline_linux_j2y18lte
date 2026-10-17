# Samsung Galaxy J2 2018 (J2Y18LTE) mainline Debian

ARM64 Debian 13 (trixie), XFCE on Xorg, Onboard touch keyboard, and Samsung
WCNSS Wi-Fi firmware for peripheral bring-up on the MSM8917 J2.

The desktop and Onboard were verified in ARM64 QEMU: clicking Onboard keys
entered `j2 touch works` into a GTK text field. [Screenshot](docs/keyboard-verified.png).
On the physical J2, Samsung WCNSS firmware plus a valid MAC allowed Wi-Fi
connection and `apt update`. GPU acceleration and other peripherals are not
established by these tests. The initial display uses simpledrm.

## Source repositories and boot chain

| Component | Source | Configuration |
| --- | --- | --- |
| Phone kernel | [youheng7185/linux_j2y18lte](https://github.com/youheng7185/linux_j2y18lte/tree/msm89x7/7.1.3) | `arch/arm64/configs/msm8917_defconfig` |
| U-Boot | [youheng7185/u-boot](https://github.com/youheng7185/u-boot) | `configs/msm8917_j2y18lte_defconfig` |
| Samsung boot wrapper | [youheng7185/j2y18lte_baremetal](https://github.com/youheng7185/j2y18lte_baremetal/tree/bootloader) | `build3.sh`; wraps U-Boot for the Samsung boot image |
| lk2nd upstream | [msm8916-mainline/lk2nd](https://github.com/msm8916-mainline/lk2nd) | Related bootloader source; not required by the SD layout below |

Current SD boot path: Samsung bootloader → J2 boot wrapper → U-Boot → phone
`Image` + DTB on SD partition 1 → Debian on SD partition 2 → `/init` → systemd
→ LightDM → XFCE + Onboard. Keep the known-working boot wrapper installed.
This repository does not flash or replace the phone's bootloader.

## Build the rootfs

On Fedora, install build dependencies manually:

```sh
sudo dnf install debootstrap qemu-user-static qemu-system-aarch64 e2fsprogs tar
```

Clone this repository, then run:

```sh
git clone https://github.com/youheng7185/mainline_linux_j2y18lte.git
cd mainline_linux_j2y18lte
sudo bash ./build-rootfs.sh
```

Allow roughly 15 GiB or more of working space. The script uses debootstrap's
foreign ARM64 bootstrap, registers binfmt if necessary, and runs the second
stage and package installation through QEMU user emulation. Root privileges
are needed for chroot, mounts, ownership, and device files. Build output is
logged in `build.log`. Temporary chroot mounts are cleaned up on exit.

It installs XFCE, LightDM, Onboard, NetworkManager, OpenSSH, and tools including
evtest, libinput, ALSA, I2C, V4L2, DRM, Bluetooth, and networking utilities.
It also installs `/init` and the bundled Samsung firmware before packaging.

Outputs:

- `output/debian-arm64-xfce.tar`: rootfs with numeric owners, ACLs and xattrs.
- `output/debian-arm64-xfce.ext4`: 10 GiB sparse ext4 filesystem image.
- `output/vmlinuz`, `output/initrd.img`: Debian kernel/initramfs for QEMU.
- `output/SHA256SUMS`: artifact checksums.

The build refuses to overwrite an existing ext4 output. Move old output files
aside before rebuilding. The Debian QEMU kernel is not the phone kernel.

The test account is `user`, password `changeme`; sudo and desktop autologin are
enabled. Change the password with `passwd`. Onboard starts automatically and
has a Desktop launcher.

## Kernel requirements and SD boot files

Build the phone kernel using its `build.sh`. Ensure its defconfig includes:

```text
CONFIG_NET=y
CONFIG_UNIX=y
CONFIG_INET=y
CONFIG_PACKET=y
CONFIG_IPV6=y
CONFIG_CGROUPS=y
CONFIG_CGROUP_PIDS=y
CONFIG_AUTOFS_FS=y
CONFIG_FHANDLE=y
CONFIG_DEVTMPFS=y
CONFIG_DEVTMPFS_MOUNT=y
CONFIG_TMPFS=y
CONFIG_TMPFS_POSIX_ACL=y
CONFIG_TMPFS_XATTR=y
CONFIG_UNIX98_PTYS=y
CONFIG_EXT4_FS=y
CONFIG_VFAT_FS=y
CONFIG_QRTR=y
CONFIG_QRTR_SMD=y
CONFIG_RPMSG_QCOM_SMD=y
CONFIG_QCOM_WCNSS_PIL=y
CONFIG_QCOM_WCNSS_CTRL=y
CONFIG_QCOM_SYSMON=y
CONFIG_WCN36XX=y
CONFIG_RFKILL=y
```

Kernel dependency resolution determines the final `.config`; inspect it after
`make ARCH=arm64 msm8917_defconfig`. Editing only `.config` is insufficient
because `build.sh` regenerates it from the defconfig.

The working U-Boot configuration loads these files from FAT SD partition 1:

```text
Image
msm8917-samsung-j2y18lte.dtb
```

Copy them from `arch/arm64/boot/Image` and
`arch/arm64/boot/dts/qcom/msm8917-samsung-j2y18lte.dtb` in the phone kernel tree.
Use the phone's matching `/lib/modules/<kernel-release>` if any drivers are
built as modules. Do not copy the Debian QEMU kernel to the phone's FAT boot
partition.

The U-Boot boot command uses:

```text
root=/dev/mmcblk0p2 rootwait rootfstype=ext4 rw init=/init console=tty0 clk_ignore_unused pd_ignore_unused
```

Confirm the phone's actual SD numbering. `/dev/sdc2` below is an example host
path and is not the same numbering as `/dev/mmcblk0p2` on the phone.

## Install to SD partition 2

**Formatting destroys all data on the selected partition.** Check the card
with `lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS` first. Preserve partition 1
and its boot files. These commands assume partition 2 already exists:

```sh
sudo umount /dev/sdc2
# If it says "not mounted", continue.
sudo mkfs.ext4 -L debian-rootfs /dev/sdc2
sudo mkdir -p /mnt/j2-rootfs
sudo mount /dev/sdc2 /mnt/j2-rootfs
sudo tar --numeric-owner --xattrs --acls -xpf output/debian-arm64-xfce.tar -C /mnt/j2-rootfs
sudo install -m 0755 ./init-xfce /mnt/j2-rootfs/init
sudo bash ./install-wifi-firmware.sh /mnt/j2-rootfs
sync
sudo umount /mnt/j2-rootfs
```

The last two installation steps also update an older rootfs without rebuilding
it. The firmware installer backs up existing files under `/var/backups/`.
Install any matching phone kernel modules before unmounting.

## Wi-Fi

Stock firmware provenance is documented in [firmware/README.md](firmware/README.md).
The core files must be directly under `/lib/firmware/wcnss.*`; WLAN configuration
files belong under `/lib/firmware/wlan/prima/`. Keep all core segments matched.
The Redmi 5A reference image failed secure initialization with `-22`; the
Samsung BL package's `NON-HLOS.bin` supplied the working firmware.

`init-xfce` creates a runtime systemd service that starts an offline WCNSS
remoteproc after the real rootfs is available, waits for the wireless interface,
and replaces an all-zero MAC with the tested locally administered address
`02:25:00:18:00:01` before NetworkManager starts. It disables scan MAC
randomization and defaults to preserving the interface MAC. The integrated
startup service still needs a reboot test on the phone; the equivalent manual
startup and MAC assignment were verified. Set a distinct address for each phone,
ideally using its original Wi-Fi MAC, before using multiple devices together.

On the phone:

```sh
nmcli device wifi list
nmcli --ask device wifi connect "YOUR_SSID"
```

The connection is saved and reconnects automatically. No SSID or Wi-Fi password
is stored in this repository. To diagnose startup without typing pipes:

```sh
systemctl status j2-wifi --no-pager
sudo journalctl -b -u j2-wifi -u NetworkManager -n 80 --no-pager
sudo dmesg -T
```

`-2` means a firmware file was not found; early requests can occur before the SD
rootfs is available. `error -22 initializing firmware` with the reference blob
came from secure firmware initialization. A successful scan alone does not
prove connection setup; also verify a valid interface MAC and successful DHCP.

## SSH and clock setup

OpenSSH is included and enabled. On the phone:

```sh
passwd
sudo ssh-keygen -A
sudo systemctl enable --now ssh
hostname -I
```

From another computer on the same Wi-Fi: `ssh user@PHONE_IP`.
If the clock is too old for HTTPS/apt, first set the current local date manually,
then perform a one-time synchronization:

```sh
sudo env TZ=Asia/Kuala_Lumpur date -s 'YYYY-MM-DD HH:MM:SS'
sudo apt update
sudo apt install ntpsec-ntpdate
sudo ntpdate -u pool.ntp.org
```

Replace the date placeholder with the actual current time. For persistent NTP,
install and enable a time synchronization service separately.

## QEMU desktop verification

Run as your normal user:

```sh
./run-qemu.sh
```

It uses ARM64 software emulation, creates a writable qcow2 overlay, and leaves
the deployable ext4 image unchanged. Connect a VNC viewer to `127.0.0.1:1`.
Guest SSH is forwarded to `127.0.0.1:2222`; serial output is in
`output/serial.log`. Confirm XFCE and Onboard start, then click Onboard keys
and verify text enters an application. `keyboard-test.py` provides a GTK input
field and records its received text under the guest user's home directory.
QEMU verifies desktop userspace, not the phone's hardware or Wi-Fi radio.
