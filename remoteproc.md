# J2 Pro (j2y18lte) remoteproc bring-up: modem, BAM-DMUX, memshare, Venus

This documents enabling the MSM8917 remote processors and their supporting
nodes on `msm8917-samsung-j2y18lte.dts` / `msm8917_defconfig`, and what was
verified on the physical phone. Reference DTS: udaravima's
`j2y18lte-7.1.3` tree.

`sdhc_1` (internal eMMC) is intentionally **left disabled**; everything else
below was brought up.

---

## 1. DTS changes

The board DTS used to keep the modem and Venus firmware regions as anonymous
`no-map` carveouts. These are replaced by the real memory-region nodes so the
drivers can own them (`arch/arm64/boot/dts/qcom/msm8917-samsung-j2y18lte.dts`):

```dts
/* Modem (MSS) and the BAM DMUX channel it exposes. */
&modem {
	mss-supply = <&pm8937_s1>;
	pll-supply = <&pm8937_l7>;
	status = "okay";
};

&mpss_mem {
	reg = <0x0 0x86800000 0x0 0x05a00000>;
	status = "okay";
};

&mba_mem   { status = "okay"; };
&gps_mem   { status = "okay"; };
&memshare  { status = "okay"; };
&bam_dmux  { status = "okay"; };
&bam_dmux_dma { status = "okay"; };

/* Video decode block. */
&venus {
	status = "okay";
};

&venus_mem {
	reg = <0x0 0x8fc00000 0x0 0x00400000>;
	/delete-property/ size;
	/delete-property/ alignment;
	/delete-property/ alloc-ranges;
	status = "okay";
};
```

The removed nodes were `modem-fw@86800000` and `venus-fw@8fc00000`; the fixed
addresses are preserved above.

### Reserved-memory map

| Region | Address | Size | Notes |
| --- | --- | --- | --- |
| `mpss_mem` | `0x86800000` | `0x05a00000` | modem firmware, fixed |
| `adsp_mem` | `0x8c200000` | `0x01800000` | fixed, after mpss |
| `wcnss_mem` | `0x8da00000` | `0x00700000` | fixed |
| `mba_mem` | dynamic | `0x00100000` | alloc-range from `0x86800000` |
| `gps_mem` | dynamic | `0x00200000` | alloc-range from `0x86800000` |
| `venus_mem` | `0x8fc00000` | `0x00400000` | fixed Venus firmware |

Boot log confirms e.g. `OF: reserved mem: 0x8e500000..0x8e5fffff ... mba` and
`0x8fc00000..0x8fffffff ... venus`.

---

## 2. Kernel config

Added to `arch/arm64/configs/msm8917_defconfig`:

```
CONFIG_QCOM_Q6V5_MSS=y
CONFIG_QCOM_MEMSHARE_QMI_SERVICE=y
CONFIG_WWAN=y
CONFIG_QCOM_BAM_DMUX=y
CONFIG_V4L_MEM2MEM_DRIVERS=y
CONFIG_VIDEO_QCOM_VENUS=y
```

`VIDEO_QCOM_VENUS` selects `VIDEOBUF2_DMA_CONTIG` / `V4L2_MEM2MEM_DEV`;
`QCOM_Q6V5_MSS` selects `QCOM_Q6V5_COMMON`, `QCOM_MDT_LOADER`, `QCOM_SCM`,
`QCOM_PIL_INFO`. All dependencies were already present.

---

## 3. Firmware — use the phone's own partitions

**Do not load `modem.*` / `mba.mbn` / `adsp.*` from the Samsung CP tarball.**
The only CP on hand is `J250FDXU2ASG1`, while the AP/BL are `J250FDXS2ASH2`.
Mixing a CP from a different build makes the modem boot MBA/mpss and then hit
its own watchdog in a ~40 s crash loop:

```
qcom-q6v5-mss 4080000.remoteproc: fatal error received:
  dog.c:1531:Watchdog detects stalled initialization
... MBA booted without debug policy, loading mpss ... is now up
(repeats forever)
```

The signed, board-specific images are already on the phone. This is exactly
what udaravima's `j2y18lte-linux` does (`pmos/j2y-remoteproc`):

| Partition | Device node | Contents |
| --- | --- | --- |
| `modem` | `/dev/disk/by-partlabel/modem` (p42) | `image/adsp.*`, `image/modem.*`, `image/mba.mbn` |
| `apnhlos` | `/dev/disk/by-partlabel/apnhlos` (p43) | `image/wcnss.*`, `image/venus.*` |

Mount them read-only and symlink the files into `/lib/firmware`:

```sh
sudo mkdir -p /mnt/modem /mnt/apnhlos
MODEM=$(readlink -f /dev/disk/by-partlabel/modem   || echo /dev/mmcblk0p42)
APNHLOS=$(readlink -f /dev/disk/by-partlabel/apnhlos || echo /dev/mmcblk0p43)
sudo mount -t vfat -o ro "$MODEM"   /mnt/modem
sudo mount -t vfat -o ro "$APNHLOS" /mnt/apnhlos
sudo sh -c 'for f in /mnt/modem/image/*;      do ln -sf "$f" /lib/firmware/; done'
sudo sh -c 'for f in /mnt/apnhlos/image/venus.*; do ln -sf "$f" /lib/firmware/; done'
```

This replaces the wrong CP-derived `modem.*` / `mba.mbn` (and any Venus copies)
with symlinks to the on-device originals. The `firmware/venus/` set checked in
here came from the BL `NON-HLOS.bin`, which is the same content as `apnhlos`;
it remains a valid fallback. Venus is in `NON-HLOS.bin` / `apnhlos`, **not** in
the CP `modem.bin`.

---

## 4. Verification (physical device, kernel `#17`)

```sh
for r in /sys/class/remoteproc/*; do
	echo "$(cat $r/name): $(cat $r/state)";
done
```

Observed:

- `adsp: running`, `a204000.remoteproc: running`.
- `4080000.remoteproc` binds to `qcom-q6v5-mss` and comes up as `offline`;
  start it manually:

  ```sh
  echo start | sudo tee /sys/class/remoteproc/remoteproc2/state
  ```

  dmesg shows `Booting fw image mba.mbn`, `MBA booted ... loading mpss`, and
  `remote processor 4080000.remoteproc is now up`.
- **With the CP-extracted firmware this is not stable**: ~40 s after "is now
  up" the modem watchdog fires (`dog.c:1531:Watchdog detects stalled
  initialization`) and the rproc is recovered, forever. Switching
  `modem.*`/`mba.mbn` to the on-device `modem` partition (section 3) is the
  fix; re-check that the crash loop is gone before moving on to userspace.
- `memshare` binds to `qcom-memshare`; on modem boot it logs requests
  (`Got a request from unknown client ... size=...`). The `id=3` requests are
  the CP RAM-logging client; they are informational and not fatal.
- `bam-dmux` binds to the `bam-dmux` driver and the `bam-dma-engine` controller;
  no `wwan` netdev appears until the modem opens data channels on demand.
- `1d00000.venus` matches `qcom-venus` but probe fails until the firmware is
  installed: `Direct firmware load for venus.mdt failed with error -2`,
  `fail to load video firmware`, `probe ... failed with error -22`.

### Userspace needed for calls/data (udaravima's stack)

Booting the rproc only gives you `qrtr0`; a usable phone needs:

| Component | Why |
| --- | --- |
| `rmtfs` | serves the modem's EFS/NV files over QRTR; must run before ModemManager |
| `modemmanager` | `mmcli -L`, SIM/network registration, data |
| `qrtr-tools` | `qrtr-lookup` debugging (`qrtr://0`) |
| `q6voiced` | pmOS daemon that starts the modem on demand (optional if the rproc is auto-started) |

On postmarketOS these are `rmtfs`, `msm-modem-uim-selection`,
`msm-modem-wwan-port`, `modemmanager` and `q6voiced`. On a Debian/systemd
rootfs, install `modemmanager`, `libqmi-utils`, `qrtr-tools` and `rmtfs`, and
auto-start the rproc with the unit below.

### Auto-start (systemd)

`/usr/local/sbin/j2y-remoteproc`:

```sh
#!/bin/sh
mkdir -p /mnt/modem /mnt/apnhlos
MODEM=$(readlink -f /dev/disk/by-partlabel/modem   || echo /dev/mmcblk0p42)
APNHLOS=$(readlink -f /dev/disk/by-partlabel/apnhlos || echo /dev/mmcblk0p43)
mountpoint -q /mnt/modem   || mount -t vfat -o ro "$MODEM"   /mnt/modem
mountpoint -q /mnt/apnhlos || mount -t vfat -o ro "$APNHLOS" /mnt/apnhlos
for f in /mnt/modem/image/*;        do [ -f "$f" ] && ln -sf "$f" /lib/firmware/; done
for f in /mnt/apnhlos/image/venus.*; do [ -f "$f" ] && ln -sf "$f" /lib/firmware/; done
for r in /sys/class/remoteproc/remoteproc*; do
	[ -f "$r/state" ] || continue
	[ "$(cat "$r/state")" = offline ] && echo start > "$r/state"
done
```

`/etc/systemd/system/j2y-remoteproc.service`:

```ini
[Unit]
Description=J2Y18LTE firmware mounts + remoteproc boot
After=local-fs.target
Before=ModemManager.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/j2y-remoteproc

[Install]
WantedBy=multi-user.target
```

Also add the two read-only mounts to `/etc/fstab` (or keep them in the script).

### Notes

- Starting MSS logs a benign `qcom-wcnss-pil ... unexpected response to sysmon
  event`; Wi-Fi stays up.
- Venus details: see `vpu.md`.

---

## 5. Troubleshooting

- **Modem crash-loops every ~40 s** (`dog.c:1531:Watchdog detects stalled
  initialization`): you are using modem/adsp/mba firmware from a CP build that
  does not match the AP/BL. Use the on-device `modem` partition (section 3).
- **Modem never boots / `remoteproc2` stays offline**: it is not auto-started;
  echo `start` as above. If `mba.mbn` is missing you get `request_firmware
  failed: -2`.
- **`mpss_mem`/`mba_mem` overlap or allocation failure**: keep `mpss_mem`,
  `adsp_mem`, `wcnss_mem` and `venus_mem` fixed at the addresses above, and let
  only `mba_mem`/`gps_mem` allocate from `0x86800000`.
- **Modem boots but no network / no SIM**: `rmtfs` is not running, or
  ModemManager is not installed/started.
- **No `wwan` interface**: expected until the modem opens a data channel via
  QMI/AT; BAM-DMUX creates interfaces lazily.
- **Venus `-22` at probe**: install `venus.{mdt,b0*}` into `/lib/firmware/`.
