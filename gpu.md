## GPU Hardware Acceleration

Mainline Linux uses the upstream `msm` DRM kernel driver and Mesa's **Freedreno** userspace driver for OpenGL/GLES hardware acceleration. The kernel requires the Adreno 300-series PM4 and PFP microcode blobs to initialize the GPU.

### 1. Install Mesa Userspace Drivers
Install the Mesa DRI/EGL/GLES libraries and verification tools:

```
sudo apt update
sudo apt install -y libgl1-mesa-dri libegl-mesa0 libgbm1 libdrm-freedreno1 mesa-utils
```

```
sudo mkdir -p /lib/firmware/qcom
sudo wget -O /lib/firmware/qcom/a300_pm4.fw https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/qcom/a300_pm4.fw
sudo wget -O /lib/firmware/qcom/a300_pfp.fw https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/qcom/a300_pfp.fw
```

### 2. Reboot and verify

```
dmesg | grep -i adreno
DISPLAY=:0 glxinfo -B | grep "OpenGL renderer"
```

Expected output:

```
OpenGL renderer string: FD306A
```