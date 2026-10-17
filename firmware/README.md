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
