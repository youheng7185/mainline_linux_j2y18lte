# J2 Pro (j2y18lte) Camera Bring-up

The Samsung Galaxy J2 Pro 2018 has two cameras:

- rear: Hynix HI-846, 8 MP, on CCI0 at `0x20`, CSIPHY0, 2 MIPI lanes.
- front: Samsung S5K5E3YX, 5 MP, on CCI1 at `0x10`, CSIPHY1, 2 MIPI lanes.

Both connect to the MSM8917 CAMSS block. Mainline `qcom-camss` exposes the raw
RDI path as a V4L2 video node; there is no ISP/3A pipeline in this setup, so
captures are raw Bayer frames.

```
HI-846 (0x20 on CCI0)          S5K5E3YX (0x10 on CCI1)
  -> CSIPHY0 (2 lanes)            -> CSIPHY1 (2 lanes)
  -> CSID0                        -> CSID1
  -> ISPIF0                       -> ISPIF1
  -> VFE0 RDI0                    -> VFE0 RDI1
  -> /dev/video0                  -> /dev/video1
```

The front sensor is routed through CSID1/ISPIF1 but must use VFE0 RDI1. VFE1
(`/dev/video3`) currently fails with `Failed to enable vfe outputs` because the
CAMSS driver's `vfe_get_ub_size()` returns 0 for VFE1; see section 5.4.

The rear sensor is mounted at 270 degrees and is powered from two board
regulators controlled by GPIO39 (1.8 V I/O) and GPIO92 (1.2 V digital). The
front sensor uses MCLK1, reset GPIO38 and the same rails.

The working kernel changes are:

- rear: commit `88e2e10d5` (`media: i2c: add rear HI-846 camera on j2y18lte`)
- front: commit `e9ea16df8` (`media: i2c: add Samsung S5K5E3YX driver and
  enable front camera on j2y18lte`)

both on branch `msm89x7/7.1.3`.

---

## 1. Kernel config

The camera drivers must be **modules**. Building them into the kernel (`=y`)
makes the kernel hang before userspace on this board because the CAMSS/CCI
probes run before their dependencies are ready. Keep them as `=m`:

```config
CONFIG_MEDIA_SUPPORT=y
CONFIG_MEDIA_CAMERA_SUPPORT=y
CONFIG_MEDIA_PLATFORM_SUPPORT=y
CONFIG_MEDIA_CONTROLLER=y
CONFIG_VIDEO_CAMERA_SENSOR=y
CONFIG_VIDEO_DEV=y
CONFIG_V4L_PLATFORM_DRIVERS=y
CONFIG_VIDEO_V4L2_SUBDEV_API=y
CONFIG_V4L2_FWNODE=y
CONFIG_VIDEOBUF2_DMA_SG=y
CONFIG_VIDEO_QCOM_CAMSS=m
CONFIG_I2C_QCOM_CCI=m
CONFIG_VIDEO_HI846=m
CONFIG_VIDEO_S5K5E3YX=m
```

`CONFIG_MEDIA_CAMERA_SUPPORT=y` is required. Without it, `VIDEO_HI846` and
`VIDEO_S5K5E3YX` are silently dropped from `.config` even though they are listed
in the defconfig. The front driver selects `V4L2_CCI_I2C`, so `v4l2-cci.ko` is
built as a dependency.

The config lives in `arch/arm64/configs/msm8917_defconfig`, because
`build.sh` runs `make msm8917_defconfig`, which overwrites `.config`.

---

## 2. Device tree

The camera nodes are in
`arch/arm64/boot/dts/qcom/msm8917-samsung-j2y18lte.dts`.

### 2.1 Regulators

```dts
reg_cam_vio: regulator-cam-vio {
	compatible = "regulator-fixed";
	regulator-name = "cam_vio";
	regulator-min-microvolt = <1800000>;
	regulator-max-microvolt = <1800000>;
	gpio = <&tlmm 39 GPIO_ACTIVE_HIGH>;
	enable-active-high;
	pinctrl-0 = <&cam_vio_en_default>;
	pinctrl-names = "default";
};

reg_cam_vdig: regulator-cam-vdig {
	compatible = "regulator-fixed";
	regulator-name = "cam_vdig";
	regulator-min-microvolt = <1200000>;
	regulator-max-microvolt = <1200000>;
	gpio = <&tlmm 92 GPIO_ACTIVE_HIGH>;
	enable-active-high;
	pinctrl-0 = <&cam_vdig_en_default>;
	pinctrl-names = "default";
};
```

### 2.2 Pinctrl

```dts
cam_sensor_rear_default: cam-sensor-rear-default-state {
	pins = "gpio36";
	function = "gpio";
	drive-strength = <2>;
	bias-disable;
};

cam_sensor_front_default: cam-sensor-front-default-state {
	pins = "gpio38";
	function = "gpio";
	drive-strength = <2>;
	bias-disable;
};

cam_vdig_en_default: cam-vdig-en-default-state {
	pins = "gpio92";
	function = "gpio";
	drive-strength = <2>;
	bias-pull-down;
};

cam_vio_en_default: cam-vio-en-default-state {
	pins = "gpio39";
	function = "gpio";
	drive-strength = <2>;
	bias-pull-down;
};
```

### 2.3 CAMSS / CCI / sensor

```dts
&camss {
	vdda-supply = <&pm8937_l2>;
	status = "okay";

	ports {
		port@0 {
			reg = <0>;

			csiphy0_ep: endpoint {
				clock-lanes = <7>;
				data-lanes = <0 1>;
				remote-endpoint = <&rear_cam_ep>;
			};
		};

		port@1 {
			reg = <1>;

			csiphy1_ep: endpoint {
				clock-lanes = <7>;
				data-lanes = <0 1>;
				remote-endpoint = <&front_cam_ep>;
			};
		};
	};
};

&cci {
	status = "okay";
};

&cci_i2c0 {
	camera-sensor@20 {
		compatible = "hynix,hi846";
		reg = <0x20>;

		clocks = <&gcc GCC_CAMSS_MCLK0_CLK>;
		assigned-clocks = <&gcc GCC_CAMSS_MCLK0_CLK>;
		assigned-clock-rates = <24000000>;

		pinctrl-0 = <&cam_sensor_rear_default>, <&camss_mclk0_default>;
		pinctrl-names = "default";

		reset-gpios = <&tlmm 36 GPIO_ACTIVE_LOW>;

		vdda-supply = <&pm8937_l22>;
		vddd-supply = <&reg_cam_vdig>;
		vddio-supply = <&reg_cam_vio>;

		orientation = <1>;
		rotation = <270>;

		port {
			rear_cam_ep: endpoint {
				data-lanes = <1 2>;
				link-frequencies = /bits/ 64 <80000000 200000000>;
				remote-endpoint = <&csiphy0_ep>;
			};
		};
	};
};

&cci_i2c1 {
	camera-sensor@10 {
		compatible = "samsung,s5k5e3yx";
		reg = <0x10>;

		clocks = <&gcc GCC_CAMSS_MCLK1_CLK>;
		assigned-clocks = <&gcc GCC_CAMSS_MCLK1_CLK>;
		assigned-clock-rates = <24000000>;

		pinctrl-0 = <&cam_sensor_front_default>, <&camss_mclk1_default>;
		pinctrl-names = "default";

		reset-gpios = <&tlmm 38 GPIO_ACTIVE_LOW>;

		vdda-supply = <&pm8937_l22>;
		vddd-supply = <&reg_cam_vdig>;
		vddio-supply = <&reg_cam_vio>;

		orientation = <0>;
		rotation = <270>;

		port {
			front_cam_ep: endpoint {
				data-lanes = <1 2>;
				link-frequencies = /bits/ 64 <448000000>;
				remote-endpoint = <&csiphy1_ep>;
			};
		};
	};
};
```

`msm8917.dtsi` already contains the `camss`, `cci`, `cci_i2c0`, `cci_i2c1`,
`camss_mclk0_default` and `camss_mclk1_default` nodes; only the board-specific
enablement above is needed.

### 2.4 Front sensor driver

The front sensor driver is `drivers/media/i2c/s5k5e3yx.c` (commit
`e9ea16df8`). It is a CCI-based V4L2 subdev driver for the Samsung S5K5E3YX
with three modes: 2576x1932, 2560x1440 and 640x480. It uses MCLK1, reset GPIO38
and a 448 MHz link frequency on 2 MIPI lanes, and selects `V4L2_CCI_I2C`.

### 2.5 Driver fixes

`drivers/media/i2c/hi846.c` from the reference tree already contained these
fixes; they were applied during this bring-up:

- `hi846_set_ctrl()`: `pm_runtime_get_if_in_use()` returns `1` when the device
  is active, not `0`. The original code treated every positive return as
  "already streaming" and skipped `hi846_start_streaming()`. Now `ret < 0` is
  returned and `ret` is reset to `0`.
- `hi846_set_format()`, `hi846_enum_frame_size()` and `hi846_probe()`: select
  modes based on the negotiated number of MIPI lanes, so 4-lane-only modes are
  skipped on a 2-lane board.

---

## 3. Build

The local `build.sh` builds the Image, DTB and modules, stages the modules and
creates a versioned tarball:

```sh
./build.sh
```

Equivalent manual steps:

```sh
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

make msm8917_defconfig
make -j12 Image modules
make dtbs

rm -rf out-modules
make INSTALL_MOD_PATH="$PWD/out-modules" modules_install
rm -f out-modules/lib/modules/*/build out-modules/lib/modules/*/source

ver=$(make -s kernelrelease)
mkdir -p out-modules/etc/modprobe.d
printf '%s\n' \
	'blacklist qcom-camss' \
	'blacklist i2c-qcom-cci' \
	'blacklist hi846' \
	'blacklist s5k5e3yx' \
	> out-modules/etc/modprobe.d/camera-blacklist.conf
tar -C out-modules -czf "camera-modules-$ver.tar.gz" \
	"lib/modules/$ver" etc/modprobe.d/camera-blacklist.conf
```

The module version must match the running kernel exactly:

```sh
uname -r
# e.g. 7.1.3-msm8917-ge9ea16df8d49-dirty
```

Flash `arch/arm64/boot/Image` and
`arch/arm64/boot/dts/qcom/msm8917-samsung-j2y18lte.dtb` to the boot partition,
then install the module tarball on the rootfs and run `depmod`.

The verified dual-camera build used:

| Artifact | SHA-256 |
|----------|---------|
| `Image` | `1cf7730e2f20307f8667e41d36de57b3f387433977aa2d5cecb00abe11530042` |
| `msm8917-samsung-j2y18lte.dtb` | `9a6e49971c827fb06697a0ff2b1164111318f89dbec9e98ec4aa85374938e98e` |
| `camera-modules-<ver>.tar.gz` | `512fbeb5e242ea2b176fb4ce6858e60bf9c2d58cd84f770ffa6b2d688df664d0` |
| module version | `7.1.3-msm8917-ge9ea16df8d49-dirty` |

The `-dirty` suffix is present because the working tree still has uncommitted
RNG/restart changes. Rebuild and reinstall modules after any change that alters
`uname -r`.

---

## 4. Load the modules

The installed tarball blacklists the camera modules so udev does not load them
during boot. Explicit `modprobe` still works:

```sh
sudo modprobe qcom-camss
sudo modprobe i2c-qcom-cci
sudo modprobe hi846
sudo modprobe s5k5e3yx
```

Check probe:

```sh
dmesg | grep -iE 'camss|cci|hi846|s5k5e3yx'
```

Expected lines include:

```
hi846 6-0020: chip id 08 46 using 2 mipi lanes
s5k5e3yx 7-0010: identified Samsung S5K5E3YX (chip id 0x5e30)
```

The front sensor's I2C bus number can differ; the `7-0010` part is not fixed.

The following messages are harmless:

- `Fixed dependency cycle(s)` - V4L2 fwnode graph fixup.
- `External clock freq should be 25000000, not 24000000` - the board provides
  24 MHz MCLK0; streaming works.
- `Adding to iommu group 0` - CAMSS IOMMU attach.

To load the camera at boot, remove
`/etc/modprobe.d/camera-blacklist.conf` and add:

```sh
# /etc/modules-load.d/camera.conf
qcom-camss
i2c-qcom-cci
hi846
s5k5e3yx
```

The media pipeline still has to be configured after boot (see below), unless
it is wrapped in a service.

---

## 5. Configure and capture

The sensor entity is named `hi846 6-0020` on the tested boot. The I2C bus
number can change between boots, so use the name printed by `media-ctl -p`
and adjust the commands below if needed. CSIPHY0 -> CSID0 -> ISPIF0 ->
VFE0 RDI0 -> `/dev/video0`.

### 5.1 Enable links

```sh
media-ctl -d /dev/media0 -l '"msm_csiphy0":1->"msm_csid0":0[1]'
media-ctl -d /dev/media0 -l '"msm_csid0":1->"msm_ispif0":0[1]'
media-ctl -d /dev/media0 -l '"msm_ispif0":1->"msm_vfe0_rdi0":0[1]'
```

### 5.2 640x480

```sh
for e in '"hi846 6-0020":0' '"msm_csiphy0":0' '"msm_csiphy0":1' \
         '"msm_csid0":0' '"msm_csid0":1' '"msm_ispif0":0' '"msm_ispif0":1' \
         '"msm_vfe0_rdi0":0'; do
    media-ctl -d /dev/media0 -V "$e[fmt:SGBRG10_1X10/640x480]"
done

v4l2-ctl -d /dev/video0 --set-fmt-video=width=640,height=480,pixelformat=pGAA
v4l2-ctl -d /dev/video0 --stream-mmap --stream-count=10 \
    --stream-to=/tmp/hi846-640x480.raw
```

Each `<` printed by `v4l2-ctl` is one captured frame. The expected file size is
10 x 640 x 480 x 10 / 8 = `3840000` bytes.

### 5.3 1632x1224 (largest mode in the driver)

```sh
for e in '"hi846 6-0020":0' '"msm_csiphy0":0' '"msm_csiphy0":1' \
         '"msm_csid0":0' '"msm_csid0":1' '"msm_ispif0":0' '"msm_ispif0":1' \
         '"msm_vfe0_rdi0":0'; do
    media-ctl -d /dev/media0 -V "$e[fmt:SGBRG10_1X10/1632x1224]"
done

v4l2-ctl -d /dev/video0 --set-fmt-video=width=1632,height=1224,pixelformat=pGAA
v4l2-ctl -d /dev/video0 --stream-mmap --stream-count=5 \
    --stream-to=/tmp/hi846-1632x1224.raw
```

Expected size: `5 x 1632 x 1224 x 10 / 8 = 12484800` bytes.

`pGAA` is `V4L2_PIX_FMT_SGBRG10P` (MIPI RAW10 packed, SGBRG pattern).

### 5.4 Front camera (CSIPHY1 -> CSID1 -> ISPIF1 -> VFE0 RDI1)

The front sensor entity is named `s5k5e3yx 7-0010` on the tested boot; the I2C
bus number can change. The native Bayer pattern is SGRBG, so the VFE output is
`pgAA` (`V4L2_PIX_FMT_SGRBG10P`) and the media bus format is `SGRBG10_1X10`.
The sensor uses CSIPHY1, CSID1 and ISPIF1, but the stream is routed to **VFE0
RDI1** -> `/dev/video1`. Do not use VFE1 RDI0 (`/dev/video3`): the current
CAMSS driver cannot enable it because `vfe_get_ub_size()` returns 0 for VFE1.

Enable links:

```sh
media-ctl -d /dev/media0 -l '"msm_csiphy1":1->"msm_csid1":0[1]'
media-ctl -d /dev/media0 -l '"msm_csid1":1->"msm_ispif1":0[1]'
media-ctl -d /dev/media0 -l '"msm_ispif1":1->"msm_vfe0_rdi1":0[1]'
```

640x480:

```sh
for e in '"s5k5e3yx 7-0010":0' '"msm_csiphy1":0' '"msm_csiphy1":1' \
         '"msm_csid1":0' '"msm_csid1":1' '"msm_ispif1":0' '"msm_ispif1":1' \
         '"msm_vfe0_rdi1":0'; do
    media-ctl -d /dev/media0 -V "$e[fmt:SGRBG10_1X10/640x480]"
done

v4l2-ctl -d /dev/video1 --set-fmt-video=width=640,height=480,pixelformat=pgAA
v4l2-ctl -d /dev/video1 --stream-mmap --stream-count=10 \
    --stream-to=/tmp/s5k5e3yx-640x480.raw
```

Expected size: `10 x 640 x 480 x 10 / 8 = 3840000` bytes.

2560x1440 (no row padding):

```sh
for e in '"s5k5e3yx 7-0010":0' '"msm_csiphy1":0' '"msm_csiphy1":1' \
         '"msm_csid1":0' '"msm_csid1":1' '"msm_ispif1":0' '"msm_ispif1":1' \
         '"msm_vfe0_rdi1":0'; do
    media-ctl -d /dev/media0 -V "$e[fmt:SGRBG10_1X10/2560x1440]"
done

v4l2-ctl -d /dev/video1 --set-fmt-video=width=2560,height=1440,pixelformat=pgAA
v4l2-ctl -d /dev/video1 --stream-mmap --stream-count=5 \
    --stream-to=/tmp/s5k5e3yx-2560x1440.raw
```

Expected size: `5 x 2560 x 1440 x 10 / 8 = 23040000` bytes.

2576x1932 (native 5 MP):

```sh
for e in '"s5k5e3yx 7-0010":0' '"msm_csiphy1":0' '"msm_csiphy1":1' \
         '"msm_csid1":0' '"msm_csid1":1' '"msm_ispif1":0' '"msm_ispif1":1' \
         '"msm_vfe0_rdi1":0'; do
    media-ctl -d /dev/media0 -V "$e[fmt:SGRBG10_1X10/2576x1932]"
done

v4l2-ctl -d /dev/video1 --set-fmt-video=width=2576,height=1932,pixelformat=pgAA
v4l2-ctl -d /dev/video1 --get-fmt-video
v4l2-ctl -d /dev/video1 --stream-mmap --stream-count=5 \
    --stream-to=/tmp/s5k5e3yx-2576x1932.raw
```

The VFE aligns the stride to 8 bytes, so 2576 pixels of RAW10 become
`bytesperline = 3224` (not 3220). The frame is `3224 x 1932 = 6228768` bytes,
and 5 frames are `31143840` bytes. Always confirm with `--get-fmt-video`.

### 5.5 Verified capture

Tested on the J2 Pro with kernel `7.1.3-msm8917-ge9ea16df8d49-dirty`:

```
hi846 6-0020: chip id 08 46 using 2 mipi lanes
s5k5e3yx 7-0010: identified Samsung S5K5E3YX (chip id 0x5e30)
```

- Front 640x480, 10 frames: `3,840,000` bytes, SHA-256
  `9000723c62908c49e61dbee50f892e9cd4fda2012052c8ad3c7aafecbca55533`.
- Front 2576x1932, 2 frames: `12,457,536` bytes, SHA-256
  `69bdbfd5bf307f4be4da53686668bb19c6c5204d368372bb2c699c7c963f7723`.
- The first attempt through VFE1 RDI0 (`/dev/video3`) failed with
  `Failed to enable vfe outputs`; VFE0 RDI1 (`/dev/video1`) works.
- The 5 MP frame has `bytesperline=3224` and `sizeimage=6228768`; the updated
  viewer handles the padded stride.

The test scene was dim (a light strip and a monitor edge), but the frames are
valid and debayer correctly. Local debayer:

```sh
python3 raw10_to_png.py /tmp/s5k5e3yx-640x480.raw 640 480 5 SGRBG
python3 raw10_to_png.py /tmp/s5k5e3yx-2576x1932.raw 2576 1932 1 SGRBG
```

---

## 6. Viewing a captured frame

The raw file is packed 10-bit Bayer, not a normal image. Use this dependency-free
Python 3 converter. It unpacks MIPI RAW10, bilinearly debayers the selected Bayer
pattern, auto-levels each channel, and writes a PNG. It extracts the middle frame
by default. The fifth argument selects the pattern (`SGBRG` for the rear sensor,
`SGRBG` for the front sensor), and the stride is aligned to the VFE's 8-byte
boundary, so the padded 2576x1932 front frames are handled.

```python
#!/usr/bin/env python3
import sys
import struct
import zlib
from array import array


def unpack10(buf, n):
    need = (n // 4) * 5
    out = array('H', [0]) * n
    o = 0
    for g in range(0, need, 5):
        b0, b1, b2, b3, b4 = buf[g:g + 5]
        out[o] = (b0 << 2) | ((b4 >> 6) & 3)
        out[o + 1] = (b1 << 2) | ((b4 >> 4) & 3)
        out[o + 2] = (b2 << 2) | ((b4 >> 2) & 3)
        out[o + 3] = (b3 << 2) | (b4 & 3)
        o += 4
    return out


def unpack10_rows(buf, w, h, bpl):
    row_bytes = w * 10 // 8
    out = array('H', [0]) * (w * h)
    for y in range(h):
        row = unpack10(buf[y * bpl:y * bpl + row_bytes], w)
        out[y * w:(y + 1) * w] = row
    return out


def debayer_sgrbg(raw, w, h):
    n = w * h
    R = array('H', [0]) * n
    G = array('H', [0]) * n
    B = array('H', [0]) * n
    for y in range(h):
        row = y * w
        ym = (y - 1 if y else 0) * w
        yp = (y + 1 if y + 1 < h else h - 1) * w
        for x in range(w):
            i = row + x
            xm = x - 1 if x else 0
            xp = x + 1 if x + 1 < w else w - 1
            v = raw[i]
            if (y & 1) == 0:
                if (x & 1) == 0:
                    G[i] = v
                    R[i] = (raw[ym + x] + raw[yp + x] + 1) >> 1
                    B[i] = (raw[row + xm] + raw[row + xp] + 1) >> 1
                else:
                    B[i] = v
                    G[i] = (raw[ym + x] + raw[yp + x] + raw[row + xm] + raw[row + xp] + 2) >> 2
                    R[i] = (raw[ym + xm] + raw[ym + xp] + raw[yp + xm] + raw[yp + xp] + 2) >> 2
            else:
                if (x & 1) == 0:
                    R[i] = v
                    G[i] = (raw[ym + x] + raw[yp + x] + raw[row + xm] + raw[row + xp] + 2) >> 2
                    B[i] = (raw[ym + xm] + raw[ym + xp] + raw[yp + xm] + raw[yp + xp] + 2) >> 2
                else:
                    G[i] = v
                    R[i] = (raw[row + xm] + raw[row + xp] + 1) >> 1
                    B[i] = (raw[ym + x] + raw[yp + x] + 1) >> 1
    return R, G, B


def hist(data):
    h = [0] * 1024
    for v in data:
        h[v] += 1
    return h


def bounds(h, lo_pct=1, hi_pct=99):
    total = sum(h)
    lo_t = total * lo_pct // 100
    hi_t = total * hi_pct // 100
    c = 0
    lo = 0
    for i, n in enumerate(h):
        c += n
        if c >= lo_t:
            lo = i
            break
    c = 0
    hi = 1023
    for i, n in enumerate(h):
        c += n
        if c >= hi_t:
            hi = i
            break
    if hi <= lo:
        hi = min(1023, lo + 1)
    return lo, hi


def lut(lo, hi):
    return bytes(max(0, min(255, (v - lo) * 255 // (hi - lo))) for v in range(1024))


def write_png(path, w, h, rgb):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(rgb[y * w * 3:(y + 1) * w * 3])

    def chunk(t, d):
        return (struct.pack('>I', len(d)) + t + d +
                struct.pack('>I', zlib.crc32(t + d) & 0xffffffff))

    png = b'\x89PNG\r\n\x1a\n'
    png += chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
    png += chunk(b'IDAT', zlib.compress(bytes(raw), 6))
    png += chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(png)


def main():
    if len(sys.argv) < 2:
        print("usage: raw10_to_png.py RAW [WIDTH HEIGHT] [FRAME] [PATTERN SGBRG|SGRBG]", file=sys.stderr)
        return 1
    path = sys.argv[1]
    w = int(sys.argv[2]) if len(sys.argv) > 2 else 640
    h = int(sys.argv[3]) if len(sys.argv) > 3 else 480
    pattern = sys.argv[5].upper() if len(sys.argv) > 5 else 'SGBRG'
    row_bytes = w * 10 // 8
    bpl = ((row_bytes + 7) // 8) * 8
    frame_size = bpl * h
    data = open(path, 'rb').read()
    nframes = len(data) // frame_size
    if nframes == 0:
        print("file too small for %dx%d (need %d bytes/frame)" % (w, h, frame_size), file=sys.stderr)
        return 1
    idx = int(sys.argv[4]) if len(sys.argv) > 4 else nframes // 2
    idx = max(0, min(nframes - 1, idx))
    buf = data[idx * frame_size:(idx + 1) * frame_size]
    raw = unpack10_rows(buf, w, h, bpl)
    R, G, B = debayer_sgrbg(raw, w, h)
    if pattern == 'SGRBG':
        R, B = B, R
    elif pattern != 'SGBRG':
        print("unsupported pattern %s" % pattern, file=sys.stderr)
        return 1
    lr, hr = bounds(hist(R))
    lg, hg = bounds(hist(G))
    lb, hb = bounds(hist(B))
    lr_, lg_, lb_ = lut(lr, hr), lut(lg, hg), lut(lb, hb)
    rgb = bytearray(w * h * 3)
    for i in range(w * h):
        rgb[3 * i] = lr_[R[i]]
        rgb[3 * i + 1] = lg_[G[i]]
        rgb[3 * i + 2] = lb_[B[i]]
    out = path.rsplit('.', 1)[0] + '-f%d.png' % idx
    write_png(out, w, h, rgb)
    print("frame %d/%d -> %s" % (idx, nframes, out))


if __name__ == '__main__':
    sys.exit(main())
```

Usage:

```sh
python3 raw10_to_png.py /tmp/hi846-640x480.raw 640 480
python3 raw10_to_png.py /tmp/hi846-1632x1224.raw 1632 1224
python3 raw10_to_png.py /tmp/s5k5e3yx-640x480.raw 640 480 5 SGRBG
python3 raw10_to_png.py /tmp/s5k5e3yx-2576x1932.raw 2576 1932 1 SGRBG
```

The middle frame is selected by default; pass a fourth argument to choose a
specific frame. The preview is auto-leveled and bilinearly debayered, so colors
are approximate. The module is mounted at 270 degrees; rotate the PNG if you
want it upright:

For the front sensor, pass `SGRBG` as the fifth argument; the converter swaps
the red and blue channels to match the native pattern. The stride is aligned to
8 bytes automatically, so the 2576x1932 mode (`3224`-byte rows) is handled.

```sh
convert /tmp/hi846-640x480-f5.png -rotate 270 /tmp/hi846-upright.png
```

---

## 7. Known limitations

- Both sensors are enabled. Rear capture and front 640x480/2576x1932 capture are
  verified on hardware.
- The rear driver exposes 640x480, 1280x720 and 1632x1224. The sensor's native
  3264x2448 mode is not in the mode table, so "8 MP" full resolution is not
  available through this path yet.
- The front driver exposes 2576x1932, 2560x1440 and 640x480. The 2576x1932
  mode has a 3224-byte stride because the VFE aligns the RAW10 stride to 8
  bytes.
- The front sensor must be routed to VFE0 RDI1 (`/dev/video1`). VFE1
  (`/dev/video3`) cannot stream because `vfe_get_ub_size()` returns 0 for VFE1
  in `camss-vfe-4-1.c`; the VFE0 route does not need a kernel patch.
- The bundled raw viewer supports both `SGBRG` (rear) and `SGRBG` (front) and
  aligns the stride to 8 bytes, so the 2576x1932 front mode works.
- No ISP, 3A, or libcamera integration; `/dev/video0` and `/dev/video1` return
  raw Bayer only.
- The `24 MHz` vs `25 MHz` MCLK warning is expected with the current board
  clock setup. It does not prevent capture.
- The media pipeline must be configured after every boot unless a service does
  it automatically.
- Module loading requires `/lib/modules/$(uname -r)` to match the flashed
  Image. Rebuild and reinstall modules whenever the kernel version changes.

---

## 8. References

- Reference rear camera commit:
  `https://github.com/udaravima/linux/commit/54a0814b3877b24bb9c3c61510f3cf5f4ce9f203`
  (`udaravima/linux`, branch `j2y18lte-7.1.3`; rotation 270 was confirmed in a
  later commit).
- Reference front camera commit:
  `https://github.com/udaravima/linux/commit/6525baf7175bbb207977dec26c4b1f79fb77a945`
  (`media: i2c: add Samsung S5K5E3YX driver and enable front camera on
  j2y18lte`).
- Kernel tree: `/home/lapchong/arm_mpu/mainline_linux_j2/panel_bringup/linux_j2y18lte`
- Rear camera commit: `88e2e10d5`
- Front camera commit: `e9ea16df8`
- Camera DTS: `arch/arm64/boot/dts/qcom/msm8917-samsung-j2y18lte.dts`
- Rear camera driver: `drivers/media/i2c/hi846.c`
- Front camera driver: `drivers/media/i2c/s5k5e3yx.c`
- CAMSS driver: `drivers/media/platform/qcom/camss/`
- CCI driver: `drivers/i2c/busses/i2c-qcom-cci.c`
- Kernel CAMSS documentation: `Documentation/admin-guide/media/qcom_camss.rst`
