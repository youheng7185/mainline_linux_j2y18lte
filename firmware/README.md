# Samsung J250F WCNSS firmware

`wcnss/wcnss.*` is the matching stock firmware set extracted from:

BL_J250FDXS2ASH2_CL16342122_QB25722678_REV00_user_low_ship_MULTI_CERT.tar.md5
→ NON-HLOS.bin (FAT16) → image/wcnss.*

`wlan/prima/WCNSS*` comes from the stock AP system image:

AP_J250FDXS2ASH2_CL16342122_QB25722678_REV00_user_low_ship_MULTI_CERT_meta.tar
→ system.img.ext4 → etc/firmware/wlan/prima/

The MDT ELF header and all nonempty segment sizes were checked. This Samsung
set loaded successfully on the J2; Redmi 5A reference firmware failed secure
initialization with -22. These are vendor binary files; no open-source license
is asserted for them. Samsung/Qualcomm retain their respective rights.

Install the wcnss.* files directly in /lib/firmware/, not in a core/ subfolder.
Install the WLAN files in /lib/firmware/wlan/prima/. Do not mix segment sets or
substitute another phone's calibration files. No personal Wi-Fi credentials
or calibration read back from the running phone are included.

## Other firmware sets

- `venus/venus.*` — Venus VPU firmware, from the BL tarball's
  `NON-HLOS.bin` (FAT16) → `image/venus.{mdt,b00..b04}`. Install in
  `/lib/firmware/`. See `venus/README.md`.
- **Modem/ADSP/MBA do not come from the CP tarball.** The CP on hand is
  `J250FDXU2ASG1`, but the AP/BL are `J250FDXS2ASH2`; a mismatched CP makes the
  modem watchdog-reset every ~40 s. Use the phone's own `modem` partition
  (`/dev/disk/by-partlabel/modem`) for `image/adsp.*`, `image/modem.*`,
  `image/mba.mbn` and `apnhlos` for `image/venus.*` — symlink them into
  `/lib/firmware/` (see `../remoteproc.md` §3). Venus is also available from
  the BL `NON-HLOS.bin`, which matches `apnhlos`.

See `../remoteproc.md` for the modem/BAM-DMUX/memshare/Venus bring-up.
