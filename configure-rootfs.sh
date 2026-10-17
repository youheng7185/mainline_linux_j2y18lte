#!/bin/bash
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
# Services must start on boot, never inside the build chroot.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod +x /usr/sbin/policy-rc.d
apt-get update
apt-get install -y --no-install-recommends \
  systemd-sysv udev dbus dbus-x11 dconf-cli locales ca-certificates sudo \
  linux-image-arm64 initramfs-tools \
  xfce4 xfce4-terminal lightdm lightdm-gtk-greeter xserver-xorg \
  xserver-xorg-video-fbdev xserver-xorg-input-libinput onboard at-spi2-core \
  fonts-dejavu mousepad adwaita-icon-theme \
  network-manager wpasupplicant wireless-regdb iw rfkill iproute2 iputils-ping \
  bluez alsa-utils pulseaudio pulseaudio-module-bluetooth pavucontrol \
  evtest libinput-tools i2c-tools usbutils pciutils v4l-utils \
  mesa-utils kmscube libdrm-tests brightnessctl iio-sensor-proxy \
  curl wget less nano file procps psmisc openssh-server \
  python3 python3-gi python3-pyatspi gir1.2-gtk-3.0 x11-utils x11-xserver-utils xdotool
printf 'en_US.UTF-8 UTF-8\n' > /etc/locale.gen
locale-gen
printf 'LANG=en_US.UTF-8\n' > /etc/default/locale
printf 'j2-debian\n' > /etc/hostname
printf '127.0.0.1 localhost\n127.0.1.1 j2-debian\n::1 localhost ip6-localhost ip6-loopback\n' > /etc/hosts
if ! id user >/dev/null 2>&1; then useradd -m -s /bin/bash -G sudo,audio,video,input,render,netdev,bluetooth user; fi
printf 'user:changeme\n' | chpasswd
mkdir -p /etc/lightdm/lightdm.conf.d
cat > /etc/lightdm/lightdm.conf.d/50-phone.conf <<'CONF'
[Seat:*]
autologin-user=user
autologin-user-timeout=0
user-session=xfce
CONF
mkdir -p /home/user/.config/autostart /home/user/Desktop
cat > /home/user/.config/autostart/onboard.desktop <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Touch Keyboard
Exec=onboard
OnlyShowIn=XFCE;
X-GNOME-Autostart-enabled=true
DESKTOP
cp /usr/share/applications/onboard.desktop /home/user/Desktop/
chmod +x /home/user/Desktop/onboard.desktop
# Onboard uses X11 input injection; keep the XFCE session on Xorg.
mkdir -p /etc/dconf/db/local.d /etc/dconf/profile
printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
cat > /etc/dconf/db/local.d/00-phone <<'DCONF'
[org/onboard]
layout='Compact'
[org/onboard/window]
force-to-top=true
[org/gnome/desktop/interface]
toolkit-accessibility=true
DCONF
dconf update
chown -R user:user /home/user
printf 'LABEL=debian-rootfs / ext4 defaults,noatime 0 1\n' > /etc/fstab
printf 'MODULES=most\n' > /etc/initramfs-tools/conf.d/phone
update-initramfs -u -k all
systemctl enable lightdm NetworkManager bluetooth ssh
systemctl set-default graphical.target
systemctl enable serial-getty@ttyAMA0.service
rm /usr/sbin/policy-rc.d
apt-get clean
# Generate unique identity and SSH host keys on first boot.
rm -f /etc/ssh/ssh_host_*
cat > /etc/systemd/system/ssh-host-keys.service <<'UNIT'
[Unit]
Description=Generate SSH host keys
Before=ssh.service
[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A
[Install]
WantedBy=multi-user.target
UNIT
systemctl enable ssh-host-keys.service
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
ln -s /etc/machine-id /var/lib/dbus/machine-id
rm -f /usr/bin/qemu-aarch64-static /tmp/configure-rootfs.sh
