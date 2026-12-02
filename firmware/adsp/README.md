# Samsung J250F ADSP firmware

`adsp.*` is the matching stock ADSP firmware set extracted from:

CP_J250FDXU2ASG1_CP13280055_CL16429379_QB24783732_REV00_user_low_ship_MULTI_CERT.tar.md5
→ modem.bin (FAT16) → image/adsp.*

The BL package's `NON-HLOS.bin` does not contain the ADSP firmware on this
device (it only has `wcnss`, `venus`, etc.); the ADSP lives in the CP modem
image (the phone's `modem` partition). Install the `adsp.*` files directly in
`/lib/firmware/`, not in a subfolder. The ADSP remoteproc uses `adsp.mdt` as the
entry point and loads `adsp.b00` through `adsp.b14`.

The MDT ELF header and all nonempty segment sizes were checked. This set loaded
successfully on the J2 and started the QDSP6/APR services. These are vendor
binary files; no open-source license is asserted for them. Samsung/Qualcomm
retain their respective rights.
