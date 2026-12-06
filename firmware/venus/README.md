# Samsung J250F Venus firmware

`venus/venus.*` is the matching stock Venus VPU firmware set extracted from:

```
BL_J250FDXS2ASH2_CL16342122_QB25722678_REV00_user_low_ship_MULTI_CERT.tar.md5
→ NON-HLOS.bin (FAT16) → image/venus.{mdt,b00,b01,b02,b03,b04}
```

The CP tarball (`CP_J250FDXU2ASG1_...tar.md5 → modem.bin`) does **not** contain
Venus; it only has `adsp`, `modem` and `mba` firmware. Venus lives in the BL
tarball's `NON-HLOS.bin`.

The mainline `qcom-venus` driver for `qcom,msm8917-venus` (`msm8917_res`) loads
the flat `venus.mdt` name from `/lib/firmware/`, i.e. this split set:

```
venus.mdt  37532
venus.b00    212
venus.b01  37320
venus.b02 616256
venus.b03   7208
venus.b04     32
```

These are vendor binary files; no open-source license is asserted. Samsung /
Qualcomm retain their respective rights.

Install directly in `/lib/firmware/` (no subfolder):

```sh
sudo install -m 0644 firmware/venus/venus.* /lib/firmware/
```

See `../vpu.md` for the driver/DTS details and verification.
