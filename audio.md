# J2 Pro (j2y18lte) Audio Bring-up

The speaker path on this phone is the internal Qualcomm audio DSP (ADSP) plus
the on-SoC LPASS digital codec and the PM8937 (PM8916-compatible) analog codec:

```
MultiMedia1 (FE) -> Primary MI2S RX (BE)
  -> msm8916-wcd-digital-codec (c0f0000)
  -> I2S RX1 -> RX3 MIX1 -> PDM_RX3
  -> pm8916-wcd-analog-codec (200f000.spmi)
  -> SPK DAC -> SPK PA -> SPK_OUT -> Speaker
```

Audio only works after the ADSP firmware is loaded. The ADSP `remoteproc`
probes before the rootfs is mounted, so the firmware load fails at boot and the
DSP is left `offline`. The service below starts the ADSP after
`local-fs.target` and configures the mixer.

---

## 1. Blobs to copy

Only the **ADSP firmware set** is required for audio. It is 16 files:

| File | Size (bytes) |
|------|-------------:|
| `adsp.mdt` | 38236 |
| `adsp.b00` | 564 |
| `adsp.b01` | 37672 |
| `adsp.b02` | 8105 |
| `adsp.b03` | 379612 |
| `adsp.b04` | 7529061 |
| `adsp.b05` | 1516408 |
| `adsp.b06` | 6152 |
| `adsp.b07` | 175476 |
| `adsp.b08` | 76868 |
| `adsp.b09` | 32488 |
| `adsp.b10` | 1052004 |
| `adsp.b11` | 15756 |
| `adsp.b12` | 15868 |
| `adsp.b13` | 63463 |
| `adsp.b14` | 82228 |

Destination: **`/lib/firmware/`** (flat, not in a subdirectory), mode `0644`.

### Where they come from

Use the full stock ROM, CP (modem) package:

```
CP_J250FDXU2ASG1_CP13280055_CL16429379_QB24783732_REV00_user_low_ship_MULTI_CERT.tar.md5
  -> modem.bin            (FAT16 filesystem)
  -> image/adsp.mdt
  -> image/adsp.b00 ... image/adsp.b14
```

> The BL package's `NON-HLOS.bin` does **not** contain the ADSP firmware on this
> device (it only has `wcnss`, `venus`, etc.). Use the CP `modem.bin`, or dump
> the phone's `modem` partition directly (see below).

### Extract from the CP package (host)

```sh
# 1. Unpack the CP tar
tar -xf CP_J250FDXU2ASG1_CP13280055_CL16429379_QB24783732_REV00_user_low_ship_MULTI_CERT.tar.md5
# -> adspso.bin  modem.bin

# 2. Mount the FAT16 modem image
sudo mkdir -p /mnt/j2-modem
sudo mount -o loop,ro modem.bin /mnt/j2-modem

# 3. Copy the ADSP set into a clean rootfs
sudo install -m 0644 /mnt/j2-modem/image/adsp.* "$ROOTFS/lib/firmware/"

sudo umount /mnt/j2-modem
```

If loop-mounting is not available, use mtools instead:

```sh
mdir -i modem.bin ::/image
mkdir -p /tmp/j2-adsp
mcopy -i modem.bin "::/image/adsp.*" /tmp/j2-adsp/
sudo install -m 0644 /tmp/j2-adsp/adsp.* "$ROOTFS/lib/firmware/"
```

The same `modem.bin` also holds `modem.*`, `mba.mbn`, and `modem_pr/`. Copying
the whole modem partition into `/lib/firmware/` is harmless and is what the
phone's `modem` partition contains. Do **not** overwrite the `wcnss.*` files
from the BL package; keep those from `firmware/wcnss/`.

### Install from this repo (pre-extracted)

The 16 files are already stored in `firmware/adsp/`. Install them into a mounted
clean rootfs with:

```sh
sudo bash ./install-adsp-firmware.sh /mnt/j2-rootfs
```

This backs up any existing `/lib/firmware/adsp.*` to
`/var/backups/adsp-<timestamp>/` and installs the set with mode `0644`, the same
way `install-wifi-firmware.sh` handles the WCNSS blobs.

### Alternative: dump from the phone with TWRP

If you have no stock ROM files, boot TWRP on the phone, mount the `modem`
partition, and copy everything in it to the rootfs:

```sh
# inside TWRP terminal
mkdir -p /tmp/modem
mount /dev/block/bootdevice/by-name/modem /tmp/modem
# then adb pull /tmp/modem/image/* and install into $ROOTFS/lib/firmware/
```

---

## 2. Kernel and DTS prerequisites

These are already set in this tree, but a clean kernel needs them.

`arch/arm64/configs/msm8917_defconfig`:

```
CONFIG_SOUND=y
CONFIG_SND=y
CONFIG_SND_SOC=y
CONFIG_SND_SOC_APQ8016_SBC=y
CONFIG_SND_SOC_MSM8916_WCD_ANALOG=y
CONFIG_SND_SOC_MSM8916_WCD_DIGITAL=y
CONFIG_SND_SOC_QDSP6=y
CONFIG_QCOM_Q6V5_PAS=y
CONFIG_QCOM_APR=y
```

`arch/arm64/boot/dts/qcom/msm8917-samsung-j2y18lte.dts`:

```dts
&adsp {
	status = "okay";
};

&apr {
	status = "okay";
};

/* LPASS digital codec (codec@c0f0000) */
&lpass_codec {
	status = "okay";
};

/* PMIC analog codec */
&wcd_codec {
	status = "okay";
};

&sound {
	status = "okay";
};

/* ADSP carveout must be reserved at 0x8c200000, 24 MiB */
&adsp_mem {
	reg = <0x0 0x8c200000 0x0 0x01800000>;
	/delete-property/ size;
	/delete-property/ alignment;
	/delete-property/ alloc-ranges;
	status = "okay";
};
```

The ADSP node (`remoteproc@c200000`, `qcom,msm8996-adsp-pil`) needs
`memory-region = <&adsp_mem>`; the board DTS must not define a second
`adsp_mem@8c200000` node.

---

## 3. Speaker mixer routing

This is what the service applies after the card appears:

```sh
amixer -c 0 sset 'RX3 MIX1 INP1' RX1      # 2-channel BE feeds I2S RX1, not RX3
amixer -c 0 sset 'RX3 MIX1 INP2' ZERO
amixer -c 0 sset 'RX3 MIX1 INP3' ZERO
amixer -c 0 sset 'RX3 Mute' off           # some kernels: 'RX3 Mute Switch'
amixer -c 0 sset 'RX3 DCB' on             # some kernels: 'RX3 DCB Switch'
amixer -c 0 sset 'RX3 Digital' 84         # 0 dB; some kernels: 'RX3 Digital Volume' 0
amixer -c 0 sset 'SPK DAC' on
amixer -c 0 sset 'Speaker' on
amixer -c 0 sset 'PRI_MI2S_RX Audio Mixer MultiMedia1' on
```

`RX3 MIX1 INP1` must be `RX1` (or `RX2`). The BE fixup forces 2 channels, so the
third AIF channel (`I2S RX3`) carries no data; selecting `RX3` gives silence.

---

## 3.1 Headphone jack

The J2 detects jack insertion on `tlmm` GPIO 61 (active-low: high = unplugged,
low = plugged) and routes headphone audio through the PM8937 analog codec:

```
PDM_RX1 -> HPHL DAC -> HPHL -> HPHL PA -> HPH_L -> Headphone Jack (left)
PDM_RX2 -> RDAC2 MUX -> HPHR DAC -> HPHR -> HPHR PA -> HPH_R -> Headphone Jack (right)
```

DTS changes (already in `4af54698d`):

```dts
&tlmm {
	earjack_det_default: earjack-det-default-state {
		pins = "gpio61";
		function = "gpio";
		drive-strength = <2>;
		bias-disable;
	};
};

&wcd_codec {
	jack-gpios = <&tlmm 61 GPIO_ACTIVE_LOW>;
	pinctrl-names = "default";
	pinctrl-0 = <&earjack_det_default>;
};

&sound {
	audio-routing =
		"Speaker", "SPK_OUT",
		"Headphone Jack", "HPH_L",
		"Headphone Jack", "HPH_R",
		/* ... */
};
```

Manual headphone routing (speaker muted for the test):

```sh
amixer -c 0 sset 'RX1 MIX1 INP1' RX1
amixer -c 0 sset 'RX2 MIX1 INP1' RX2
amixer -c 0 sset 'RDAC2 MUX' RX2      # right channel from PDM_RX2
amixer -c 0 sset 'HPHL' Switch
amixer -c 0 sset 'HPHR' Switch
amixer -c 0 sset 'Speaker' off
```

### Is speaker/headphone switching automatic?

Not by itself. The kernel only **reports** the jack state; it does not re-route
audio. With the new DTB the `Headphone Jack` ALSA card control and the
`samsung-j2y18lte Headset Jack` input device (`/dev/input/event5`) change on
insert/remove, and the `Headphone Jack` DAPM widget is powered by jack
insertion. The speaker path stays enabled, so both outputs can play at once.

PulseAudio (installed on the rootfs) exposes the card as
`output:stereo-fallback` with `analog-output-speaker` and
`analog-output-headphones` ports. Once the DTB reports the jack, the headphone
port becomes available and `module-switch-on-port-available` can switch to it;
the stock `analog-output-headphones.conf` then mutes `Speaker`. However, the
stock path does **not** know the codec-specific muxes (`HPHL`, `HPHR`,
`RDAC2 MUX`, `RX1/RX2 MIX1 INP1`), so those must be set beforehand (boot
service or a jack handler). There is no UCM profile for this card.

To make it fully automatic, either:

1. Pre-set the headphone muxes in the boot service and let PulseAudio switch
   the speaker/headphone ports on jack events (requires the new DTB), or
2. Run a small jack-event service that watches `/dev/input/event5` (or polls the
   `Headphone Jack` card control) and toggles `Speaker` off/on plus the
   headphone muxes on insert/remove.

Current status: the running DTB still lacks `jack-gpios` (rebuild and flash
`msm8917-samsung-j2y18lte.dtb`), and the boot service only sets the speaker
path, so switching is not automatic yet.

---

## 4. Install the service from a clean rootfs

Create `/usr/local/sbin/adsp-audio-init.sh` (mode `0755`):

```sh
#!/bin/sh
# Start the ADSP remoteproc and configure the MSM8916 speaker path.
set -u

log() { echo "adsp-audio: $*"; }

# Wait for the remoteproc device to be registered.
n=0
while [ ! -e /sys/class/remoteproc/remoteproc0/state ]; do
	n=$((n + 1))
	if [ "$n" -gt 120 ]; then
		log "remoteproc0 did not appear"
		exit 1
	fi
	sleep 0.5
done

# Firmware load at probe time fails because the rootfs is not mounted yet.
# Start the DSP now that /lib/firmware is available.
state=$(cat /sys/class/remoteproc/remoteproc0/state)
if [ "$state" != "running" ]; then
	log "starting ADSP (state=$state)"
	echo start > /sys/class/remoteproc/remoteproc0/state || exit 1
fi

# Wait for the sound card exposed by the QDSP6/APR stack.
n=0
while [ ! -e /dev/snd/controlC0 ]; do
	n=$((n + 1))
	if [ "$n" -gt 150 ]; then
		log "sound card did not appear"
		exit 1
	fi
	sleep 0.2
done

# Speaker path: MI2S RX -> I2S RX1 -> RX3 MIX1 -> PDM_RX3 -> SPK DAC -> SPK PA.
amixer -c 0 sset 'RX3 MIX1 INP1' RX1 >/dev/null
amixer -c 0 sset 'RX3 MIX1 INP2' ZERO >/dev/null
amixer -c 0 sset 'RX3 MIX1 INP3' ZERO >/dev/null

# Control names differ between kernel revisions; accept either spelling.
if ! amixer -c 0 sset 'RX3 Mute Switch' off >/dev/null 2>&1; then
	amixer -c 0 sset 'RX3 Mute' off >/dev/null
fi
if ! amixer -c 0 sset 'RX3 DCB Switch' on >/dev/null 2>&1; then
	amixer -c 0 sset 'RX3 DCB' on >/dev/null
fi
if ! amixer -c 0 sset 'RX3 Digital Volume' 0 >/dev/null 2>&1; then
	amixer -c 0 sset 'RX3 Digital' 84 >/dev/null
fi

amixer -c 0 sset 'SPK DAC' on >/dev/null
amixer -c 0 sset 'Speaker' on >/dev/null
amixer -c 0 sset 'PRI_MI2S_RX Audio Mixer MultiMedia1' on >/dev/null

log "speaker path configured"
```

Create `/etc/systemd/system/adsp-audio.service` (mode `0644`):

```ini
[Unit]
Description=Start ADSP and configure MSM8916 audio
After=local-fs.target
Wants=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/adsp-audio-init.sh
RemainAfterExit=yes
TimeoutStartSec=120

[Install]
WantedBy=multi-user.target
```

Install into a mounted clean rootfs (not the host root):

```sh
sudo install -m 0755 adsp-audio-init.sh "$ROOTFS/usr/local/sbin/adsp-audio-init.sh"
sudo install -m 0644 adsp-audio.service "$ROOTFS/etc/systemd/system/adsp-audio.service"
sudo systemctl --root="$ROOTFS" enable adsp-audio.service
```

If `systemctl --root` is unavailable, create the symlink directly:

```sh
sudo mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants"
sudo ln -sf ../adsp-audio.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/adsp-audio.service"
```

On an already-booted phone, the equivalent is:

```sh
sudo install -m 0755 adsp-audio-init.sh /usr/local/sbin/adsp-audio-init.sh
sudo install -m 0644 adsp-audio.service /etc/systemd/system/adsp-audio.service
sudo systemctl daemon-reload
sudo systemctl enable --now adsp-audio.service
```

---

## 5. Verify

```sh
cat /sys/class/remoteproc/remoteproc0/state     # expect: running
systemctl status adsp-audio.service
journalctl -u adsp-audio.service -b
aplay -l                                        # expect card 0, MultiMedia1
speaker-test -D hw:0,0 -c 2 -t sine -f 440 -l 1
```

Expected journal line:

```
adsp-audio: speaker path configured
```

---

## 6. Troubleshooting

- **ADSP stays `offline` / no sound card**: the service did not run or could not
  find the firmware. Check `journalctl -u adsp-audio.service -b` and that the
  `adsp.*` files are in `/lib/firmware/` with mode `0644`.
- **`Direct firmware load for adsp.mdt failed with error -2` at boot**: expected;
  the rootfs is not mounted yet when `remoteproc` probes. The service starts it
  again after `local-fs.target`.
- **`no backend DAIs enabled for MultiMedia1`**: the FE->BE mixer was not set
  before playback. The service sets
  `PRI_MI2S_RX Audio Mixer MultiMedia1` on.
- **Silence with the card present**: make sure `RX3 MIX1 INP1` is `RX1`, not
  `RX3`, and that `SPK DAC` and `Speaker` are on.
- **Control not found**: kernel revisions name some controls differently
  (`RX3 Digital` vs `RX3 Digital Volume`, `RX3 DCB` vs `RX3 DCB Switch`,
  `RX3 Mute` vs `RX3 Mute Switch`). The service tries both.
