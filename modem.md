# J2 Pro (j2y18lte) modem bring-up: EFS/NV, IMEI, registration, data

This is the modem-specific companion to `remoteproc.md`. It covers everything
past "the modem remoteproc boots": the EFS/NV file backend, restoring the stock
calibration, writing the IMEI over DIAG, the operating-mode trap, QMI
registration, and the BAM-DMUX data path.

Reference DTS / config: `arch/arm64/boot/dts/qcom/msm8917-samsung-j2y18lte.dts`
and `arch/arm64/configs/msm8917_defconfig`.

## 0. Status

Working on the physical J2 Pro (SM-J250F, MSM8917), mainline kernel
`7.1.3-msm8917`:

- Modem boots (`remoteproc2` = `4080000.remoteproc`), no watchdog loop.
- Stock golden EFS/calibration restored from the original eMMC, served by
  `rmtfs -o /boot`.
- IMEI (NV 550, both SIM slots) written over DIAG and EFS2-synced.
- Modem is **online** and **registered** on LTE (CS + PS attached); QMI reports
  the real ESN and the correct IMEI.
- Data works: `wwan0` comes up via BAM-DMUX, the WDS call negotiates an IPv4
  address, and ICMP + DNS go over LTE — see §9.

Hardware/software context:

| Item | Value |
| --- | --- |
| SoC | Qualcomm MSM8917 |
| Modem rproc | `4080000.remoteproc`, driver `qcom-q6v5-mss` |
| Modem firmware | on-device `modem` partition (not the CP tarball) |
| EFS backend | `rmtfs -v -o /boot`, files `/boot/modem_*` |
| QMI transport | QRTR (`qrtr://0`) |
| DIAG transport | SMD rpmsg `DIAG` / `DIAG_CNTL` |
| Userspace | Debian 13, `libqmi-utils`, `qrtr-tools`, `rmtfs` |

---

## 1. Firmware: use the phone's own modem/adsp/mba

Do **not** use the `modem.*` / `mba.mbn` / `adsp.*` from the Samsung CP tarball.
The CP on hand is `J250FDXU2ASG1` while the AP/BL are `J250FDXS2ASH2`; a
mismatched CP makes the modem boot MBA/mpss and then watchdog-reset every ~40 s:

```
qcom-q6v5-mss 4080000.remoteproc: fatal error received:
  dog.c:1531:Watchdog detects stalled initialization
```

Use the signed, board-specific images from the phone's own `modem` /
`apnhlos` partitions (see `remoteproc.md` §3). On this device they were
extracted and copied into `/lib/firmware/` (plain files, not symlinks):

```
/lib/firmware/adsp.{mdt,b00..b14}
/lib/firmware/mba.mbn
/lib/firmware/modem.{mdt,b00..}
```

Venus is in `apnhlos` / the BL `NON-HLOS.bin`, not in the CP `modem.bin`; see
`vpu.md`.

The old `remoteproc.md` §3 shows mounting `modem`/`apnhlos` and symlinking at
boot. On the current device the firmware is installed directly, so the
`j2y-remoteproc` script below does **not** mount anything — it only starts the
rproc after `rmtfs` is ready.

---

## 2. Remoteproc numbering and auto-start

`/sys/class/remoteproc/*` mapping:

| rproc | name | role |
| --- | --- | --- |
| `remoteproc0` | `adsp` (`c200000.remoteproc`) | ADSP |
| `remoteproc1` | `a204000.remoteproc` | WCNSS (Wi-Fi/BT) |
| `remoteproc2` | `4080000.remoteproc` | **modem (MSS)** |

Do not hard-code the modem rproc index; match it by `name`. The modem must be
started **after** `rmtfs` is serving EFS over QRTR, otherwise it hangs waiting
for its EFS.

`/usr/local/sbin/j2y-remoteproc`:

```sh
#!/bin/sh
# Start the MSM8917 modem only after rmtfs is serving EFS over QRTR.
i=0
while [ $i -lt 20 ]; do
    if qrtr-lookup 2>/dev/null | awk '$1==14 {f=1} END {exit !f}'; then
        break
    fi
    sleep 0.5
    i=$((i+1))
done
for r in /sys/class/remoteproc/remoteproc*; do
    [ -f "$r/state" ] || continue
    name=$(cat "$r/name" 2>/dev/null)
    case "$name" in
        4080000.remoteproc|modem*)
            if [ "$(cat "$r/state" 2>/dev/null)" = offline ]; then
                echo start > "$r/state" 2>/dev/null || true
            fi
            ;;
    esac
done
sleep 2
exit 0
```

`/etc/systemd/system/j2y-remoteproc.service`:

```ini
[Unit]
Description=J2Y18LTE modem remoteproc bring-up
After=rmtfs.service
Requires=rmtfs.service
Before=ModemManager.service
Wants=ModemManager.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/j2y-remoteproc

[Install]
WantedBy=multi-user.target
```

The `qrtr-lookup` check waits for QRTR service **14** (the modem's QMI
service) to be announced, i.e. `rmtfs` is up.

---

## 3. EFS/NV file backend: `rmtfs -o /boot`

`rmtfs` serves the modem's EFS/NV partitions over QRTR. Instead of raw
partitions (which the mainline SD layout does not have), it uses a **file
backend** in `/boot`:

`/etc/systemd/system/rmtfs.service.d/override.conf`:

```ini
[Service]
ExecStart=
ExecStart=/usr/bin/rmtfs -v -o /boot
```

Files in `/boot` and the stock partitions they mirror:

| `/boot` file | stock partition | magic | contents |
| --- | --- | --- | --- |
| `modem_fsg` | `fsg` (p10) | `IMGEFSG+` | golden/factory EFS, calibration |
| `modem_fs1` | `modemst1` (p19) | `IMGEFS1Z` | modem EFS (primary) |
| `modem_fs2` | `modemst2` (p20) | `IMGEFS2Y` | modem EFS (backup) |
| `modem_fsc` | `fsc` (p28) | (blank) | factory calibration, all-zero here |
| `modem_tng`, `modem_tunning` | — | (blank) | unused |

The EFS partitions are 3 MiB but the actual EFS image length is **1.5 MiB**
(`0x180000`, recorded in the header at offset 40); `rmtfs` only uses that
first 1.5 MiB.

---

## 4. Restoring the stock EFS/calibration (eMMC backup)

The original Android eMMC was backed up to `../emmc_backup/`; you never need to
mount it again. To restore the golden calibration and the working modem EFS,
with the modem **stopped**:

```sh
echo stop | sudo tee /sys/class/remoteproc/remoteproc2/state

# first 1.5 MiB of each stock image -> /boot
sudo dd if=emmc_fsg.img      of=/boot/modem_fsg bs=512 count=3072
sudo dd if=emmc_modemst1.img of=/boot/modem_fs1 bs=512 count=3072
sudo dd if=emmc_modemst2.img of=/boot/modem_fs2 bs=512 count=3072
sync

sudo systemctl restart rmtfs
echo start | sudo tee /sys/class/remoteproc/remoteproc2/state
```

After this the ESN changes from the blank `B0000000` to the real value and the
IMEI is the stock one (the stock EFS already carries it). See
`../emmc_backup/README.md` for the full partition table, SHA256 sums, and
AP-side (`persist`/`efs`) restore.

> **Trap:** the restored stock EFS brings the modem up in the stock unit's last
> power state, which was **`shutting-down`**. See §6.

---

## 5. IMEI over DIAG (NV 550)

The IMEI is NV item **550**, indexed per SIM slot (`index 0` = SIM1,
`index 1` = SIM2). It is written over DIAG over SMD, not QMI.

### 5.1 rpmsg_char patch

The modem exposes four SMD rpmsg channels; `rpmsg_char` must bind the DIAG
ones. `drivers/rpmsg/rpmsg_char.c` `rpmsg_chrdev_id_table` was extended:

```c
{ .name = "rpmsg-raw" },
{ .name = "rpmsg_chrdev" },
{ .name = "DIAG" },
{ .name = "DIAG_CMD" },
{ .name = "DIAG_CNTL" },
```

The channels shift across modem restarts, so auto-detect the modem's DIAG pair
by scanning `/sys/class/rpmsg/rpmsg*`: read `name`, and require
`realpath(p/device)` to contain `remoteproc2`. Use `/dev/<basename>`.

### 5.2 DIAG transport (verified on this device)

1. Open the modem `DIAG_CNTL` and `DIAG` fds.
2. Send the feature mask **raw** on `DIAG_CNTL`:

   ```
   08 00 00 00 | 06 00 00 00 | 02 00 00 00 | 45 0a
   ```

   (`type = 8` = `DIAG_CTRL_MSG_FEATURE`, mask `0x0a45`). Without this the
   modem ignores DIAG requests.
3. Send **raw** commands (no HDLC, no CRC) on `DIAG`.
4. Responses are framed `7e 01 <len16 LE> <payload> 7e` with **no CRC** and
   **no byte escaping**; parse by length.

HDLC/CRC-16-X.25 is **not** used on SMD DIAG (it is used over the serial/UART
path only).

### 5.3 SPC

Send `41 30 30 30 30 30 30` ("000000"); a correct SPC returns `41 01`. A wrong
SPC returns `41 00` **and tears down the DIAG channel** — only ever send
`000000` on this unit.

### 5.4 NV packet formats

| Op | Request | Response |
| --- | --- | --- |
| read | `[0x26][item LE16]` + 130 zeros (133 B) | `[0x26][item][128 data][status LE16]`, data `p[3:131]`, status `p[131:133]` |
| write | `[0x27][item LE16][128 data][00 00]` (133 B) | status `p[131:133]` |
| indexed read | `[0x4B][0x30][0x01][0x00][item LE16][index LE16]` + 130 zeros (138 B) | data `p[8:136]`, status `p[136:138]` |
| indexed write | `[0x4B][0x30][0x02][0x00][item LE16][index LE16][128 data][00 00]` (138 B) | status `p[136:138]` |

Status `0` = OK; `5` = "not active" (unprovisioned).

### 5.5 NV 550 payload

9 meaningful bytes followed by zeros: `[0x08][8 B BCD]`, leading `0xA` nibble,
low-nibble-first packing. Example for a 15-digit IMEI `ABCDEFGHIJKLMNO`:

```
08 <BCD of 0AABCDEFGHIJKLMNO>
```

Decode by taking each BCD byte's low nibble then high nibble, keeping digits
`0..9`. Write index 0 for SIM1, index 1 for SIM2.

### 5.6 EFS2 sync (make NV persistent)

NV writes are only committed to the EFS image after an EFS2 sync. Subsystem
`0x13`:

| Message | Bytes |
| --- | --- |
| HELLO | `4b 13 00 00` + `struct.pack('<6I', *([0x100000]*6))` + `struct.pack('<4I', 1,1,1,0xffffffff)` (44 B) |
| SYNC_NO_WAIT | `4b 13 30 00 01 00 2f 00` (8 B) |
| SYNC_GET_STATUS | `4b 13 31 00 01 00 <token LE32> 2f 00` (12 B) |

The tooling used for this (`diag_probe*.py`, `diag_write_imei.py`,
`diag_verify_imei.py`, `diag_imei_commit.py`) lives in `/tmp/opencode/` on the
build host and is copied to `/tmp/` on the device. Verify with:

```sh
qmicli -d qrtr://0 --dms-get-ids     # ESN/IMEI/MEID should match
```

---

## 6. Operating-mode trap (`shutting-down`)

Restoring the stock EFS makes the modem come up in whatever mode the stock unit
was last in — on this phone that was **`shutting-down`**:

```
$ qmicli -d qrtr://0 --dms-get-operating-mode
	Mode: 'shutting-down'
```

In that mode the modem never registers, even though it is otherwise healthy.
Fix it once:

```sh
sudo qmicli -d qrtr://0 --dms-set-operating-mode=online
```

The mode then stays `online` across modem restarts and reboots. Keep
ModemManager **stopped** while doing DIAG/NV work — it also drives the
operating mode and can put the modem back into `shutting-down`.

---

## 7. Verifying registration

```sh
Q="qmicli -d qrtr://0"
$Q --dms-get-operating-mode          # Mode: 'online'
$Q --dms-get-ids                     # ESN/IMEI/MEID
$Q --nas-get-serving-system          # Registration state: 'registered'
$Q --wds-get-packet-service-status   # 'attached' / 'disconnected'
```

Expected after the restore + online fix:

```
Mode: 'online'
ESN:  <real>
IMEI: <stock>
Registration state: 'registered'
CS: 'attached'
PS: 'attached'
Radio interfaces: '1'                # LTE
MCC: '502'  MNC: '18'                # U Mobile
Roaming status: 'off'
```

A sample serving-system readout on the test unit: LTE, RSSI `-67 dBm`,
RSRP `-101 dBm`, SNR `2.0 dB`, TAC `1045`.

---

## 8. Modem stop / restart gotchas

- Stop the modem by writing to the rproc state directly, not through `tee`
  (the password must not clobber the state write):

  ```sh
  echo changeme | sudo -S sh -c "echo stop > /sys/class/remoteproc/remoteproc2/state"
  ```

- **`echo stop` / `reboot` can hang** if the modem has a pending EFS2 sync or
  `rmtfs` is torn down first; the device then needs a power-cycle. On the next
  boot the modem loads whatever is in `/boot/modem_*`, so an interrupted sync
  is not fatal.

- Restart sequence:

  ```sh
  echo changeme | sudo -S sh -c "echo stop > /sys/class/remoteproc/remoteproc2/state; sleep 3; echo start > /sys/class/remoteproc/remoteproc2/state"
  ```

---

## 9. Data path: BAM-DMUX / `wwan0` (working)

Driver: `drivers/net/wwan/qcom_bam_dmux.c` (`CONFIG_QCOM_BAM_DMUX=y`).

- The modem opens a data channel by sending `BAM_DMUX_CMD_OPEN` over the BAM RX
  pipe. `bam_dmux_cmd_open()` schedules `bam_dmux_register_netdev_work()`,
  which creates `wwan%d`.
- Userspace brings `wwan0` up → `bam_dmux_netdev_open()` sends
  `BAM_DMUX_CMD_OPEN` back to the modem.
- `bam_dmux_netdev_setup()` sets `ARPHRD_RAWIP`; only Raw-IP/QMAP payloads are
  supported (`skb->data[0] & 0xf0` = `0x4`/`0x6`).

### 9.1 The missing step: DPM open-port

Creating a data call needs three QMI steps in this order:

1. **DPM** `--dpm-open-port`: tell the modem to open the BAM-DMUX hardware data
   port. This is what makes the modem send `BAM_DMUX_CMD_OPEN` and create
   `wwan0`:

   ```sh
   qmicli -d qrtr://0 \
     --dpm-open-port=hw-data-ep-type=bam-dmux,hw-data-ep-iface-number=1,hw-data-rx-id=1,hw-data-tx-id=1
   ```

   `hw-data-ep-iface-number=1` is required; `0` fails.

2. **WDS bind**: bind a WDS client to the mux data port (`ep-iface-number=1`;
   `0` returns `Internal`):

   ```sh
   qmicli -p -d qrtr://0 \
     --wds-bind-mux-data-port=mux-id=0,ep-type=bam-dmux,ep-iface-number=1 \
     --client-no-release-cid
   ```

3. **WDS start**: on the **same** client (the CID printed by step 2):

   ```sh
   qmicli -p -d qrtr://0 --client-cid=<CID> --client-no-release-cid \
     --wds-start-network=apn=my3g
   ```

### 9.2 Why the qmi-proxy is required

`qmicli` allows only one WDS action per invocation ("too many WDS actions"), and
the WDS client is released when the device connection closes. The **qmi-proxy**
(`/usr/libexec/qmi-proxy --no-exit`) keeps the device open, so the CID from the
bind survives into the start call, and the call stays up as long as the proxy
runs. The proxy only accepts **root** clients ("Client not allowed: Not enough
privileges" otherwise), so everything runs as root via systemd.

Without the bind, `--wds-start-network` returns `InvalidOperation`. The call is
per-client: a fresh client sees `OutOfCall` / `disconnected` even while the
call is up on the bound client — use `--wds-get-current-settings` on the bound
CID.

### 9.3 Setup script and units

`/usr/local/sbin/j2y-mobile-data`:

```sh
#!/bin/sh
# J2 (j2y18lte) LTE data path: BAM-DMUX + QMI WDS.
# Run as root (systemd service or sudo).
#
# Requires: the modem remoteproc running (j2y-remoteproc), rmtfs, and a
# registered modem. The BAM-DMUX data port is opened with DPM, then a WDS
# client is bound to the mux data port and StartNetwork is issued on the
# *same* client (the qmi-proxy keeps that client, and thus the call, alive
# across qmicli invocations).
set -eu

APN="${APN:-my3g}"
IFACE="${IFACE:-wwan0}"
ROUTE_METRIC="${ROUTE_METRIC:-700}"
QMI_DEV="${QMI_DEV:-qrtr://0}"
PROXY="${PROXY:-/usr/libexec/qmi-proxy}"
STATE=/run/j2y-mobile-data.cid
DNS_STATE=/run/j2y-mobile-data.dns

q() { qmicli -p -d "$QMI_DEV" "$@"; }

getval() {
	printf '%s\n' "$1" | awk -F': ' -v k="$2" 'index($0,k)>0 {print $2; exit}' | tr -d "'"
}

# 1. qmi-proxy keeps the WDS client (and thus the call) alive across runs.
if ! pgrep -x qmi-proxy >/dev/null 2>&1; then
	setsid "$PROXY" --no-exit >/tmp/qmi-proxy.log 2>&1 </dev/null &
	sleep 1
fi

# 2. Wait for the modem to be online and registered.
i=0
while [ "$i" -lt 90 ]; do
	online=$(q --dms-get-operating-mode 2>/dev/null | sed -n "s/.*Mode: '\(.*\)'.*/\1/p")
	reg=$(q --nas-get-serving-system 2>/dev/null | sed -n "s/.*Registration state: '\(.*\)'.*/\1/p")
	[ "$online" = online ] && [ "$reg" = registered ] && break
	i=$((i + 1))
	sleep 1
done
[ "${online:-}" = online ] || { echo "modem not online" >&2; exit 1; }
[ "${reg:-}" = registered ] || { echo "modem not registered" >&2; exit 1; }

# 3. Open the BAM-DMUX data port (idempotent: ignore errors if already open).
q --dpm-open-port=hw-data-ep-type=bam-dmux,hw-data-ep-iface-number=1,hw-data-rx-id=1,hw-data-tx-id=1 >/dev/null 2>&1 || true

# 4. Reuse an existing call if our stored client still owns one.
cid=""
if [ -f "$STATE" ]; then
	cid=$(cat "$STATE")
	if ! q --client-cid="$cid" --client-no-release-cid --wds-get-current-settings >/dev/null 2>&1; then
		cid=""
	fi
fi

# 5. Bind a WDS client to the mux data port and start the call on it.
if [ -z "$cid" ]; then
	out=$(q --wds-bind-mux-data-port=mux-id=0,ep-type=bam-dmux,ep-iface-number=1 --client-no-release-cid 2>&1 || true)
	cid=$(printf '%s\n' "$out" | sed -n "s/.*CID: '\([0-9][0-9]*\)'.*/\1/p" | tail -n1)
	[ -n "$cid" ] || { echo "could not allocate WDS client: $out" >&2; exit 1; }
	q --client-cid="$cid" --client-no-release-cid --wds-start-network=apn="$APN" >/dev/null
	printf '%s\n' "$cid" > "$STATE"
fi

# 6. Read the negotiated settings (the call needs a moment to come up).
i=0
while [ "$i" -lt 30 ]; do
	settings=$(q --client-cid="$cid" --client-no-release-cid --wds-get-current-settings 2>/dev/null)
	ip=$(getval "$settings" "IPv4 address")
	[ -n "$ip" ] && break
	i=$((i + 1))
	sleep 1
done
mask=$(getval "$settings" "subnet mask")
gw=$(getval "$settings" "gateway address")
dns1=$(getval "$settings" "primary DNS")
dns2=$(getval "$settings" "secondary DNS")
mtu=$(getval "$settings" "MTU")
[ -n "$ip" ] || { echo "no IPv4 in current settings" >&2; exit 1; }
prefix=$(python3 -c "import ipaddress;print(ipaddress.IPv4Network('0.0.0.0/$mask').prefixlen)" 2>/dev/null || echo 30)

# 7. Configure the interface and routing.
ip link set "$IFACE" up
ip addr flush dev "$IFACE"
ip addr add "$ip/$prefix" dev "$IFACE"
[ -n "$mtu" ] && ip link set "$IFACE" mtu "$mtu"
ip route replace default via "$gw" dev "$IFACE" metric "$ROUTE_METRIC"
for d in $dns1 $dns2; do
	[ -n "$d" ] && ip route replace "$d/32" via "$gw" dev "$IFACE"
done

# 8. Install DNS. NetworkManager rewrites /etc/resolv.conf; remember ours so a
#    dispatcher script can re-add it, and prepend it now.
: > "$DNS_STATE"
for d in $dns1 $dns2; do
	[ -n "$d" ] || continue
	printf '%s\n' "$d" >> "$DNS_STATE"
	grep -q "nameserver $d" /etc/resolv.conf 2>/dev/null || sed -i "1i nameserver $d" /etc/resolv.conf
done

echo "mobile data up: $ip/$prefix via $gw (dns ${dns1:-none} ${dns2:-none})"
```

`/etc/systemd/system/qmi-proxy.service`:

```ini
[Unit]
Description=QMI proxy for the J2 modem
After=rmtfs.service
Requires=rmtfs.service

[Service]
ExecStart=/usr/libexec/qmi-proxy --no-exit
Restart=always

[Install]
WantedBy=multi-user.target
```

`/etc/systemd/system/j2y-mobile-data.service`:

```ini
[Unit]
Description=J2 LTE mobile data (BAM-DMUX)
After=j2y-remoteproc.service qmi-proxy.service
Requires=j2y-remoteproc.service qmi-proxy.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/j2y-mobile-data

[Install]
WantedBy=multi-user.target
```

`/etc/NetworkManager/dispatcher.d/90-j2y-wwan-dns`:

```sh
#!/bin/sh
# NetworkManager dispatcher: re-add the WWAN DNS servers after NM rewrites
# /etc/resolv.conf, so DNS keeps working when Wi-Fi is down and mobile data is
# the default route.
[ -f /run/j2y-mobile-data.dns ] || exit 0
while IFS= read -r d; do
	[ -n "$d" ] || continue
	grep -q "nameserver $d" /etc/resolv.conf 2>/dev/null || sed -i "1i nameserver $d" /etc/resolv.conf
done < /run/j2y-mobile-data.dns
exit 0
```

All four are enabled (`systemctl enable qmi-proxy j2y-mobile-data`). The data
service starts after `j2y-remoteproc` and `qmi-proxy`, waits up to 90 s for the
modem to be `online` and `registered`, then opens the port, binds+starts the
call, and configures `wwan0`.

### 9.4 Result

```
$ ip -brief addr show wwan0
wwan0            UNKNOWN        22.65.89.37/30

$ ip route | grep wwan0
default via 22.65.89.38 dev wwan0 metric 700
22.65.89.36/30 dev wwan0 proto kernel scope link src 22.65.89.37
123.136.100.164 via 22.65.89.38 dev wwan0
123.136.113.164 via 22.65.89.38 dev wwan0

$ sudo ping -I wwan0 -c3 8.8.8.8
3 packets transmitted, 3 received, 0% packet loss, time 2004ms
rtt min/avg/max/mdev = 21.552/60.806/126.527/46.763 ms

$ getent hosts google.com
173.194.41.100  google.com
```

The default route uses metric **700** so Wi-Fi (metric 600) stays preferred and
mobile data is the fallback; lower it to prefer LTE. The WWAN DNS servers are
prepended to `/etc/resolv.conf` and re-added by the NetworkManager dispatcher
when NM rewrites the file.

### 9.5 Gotchas

- You do **not** need to force `power/control=on` on the `bam-dmux` device for
  the data path; the DPM open-port is what triggers the modem's
  `BAM_DMUX_CMD_OPEN`. Forcing only the PC handshake (an earlier attempt)
  produced no `wwan0`.
- The call is per WDS client; keep the bound client (the proxy) alive.
- After a modem restart, re-run `systemctl restart j2y-mobile-data`.
- `--dpm-open-port` is idempotent; re-running it after the port is open is
  ignored.

---

## 10. Troubleshooting

- **Modem watchdog loop every ~40 s**: wrong CP firmware; use the on-device
  `modem`/`apnhlos` images (§1).
- **Modem never registers although `online`**: check `--nas-get-serving-system`;
  if `Mode: 'shutting-down'`, see §6. If SIM is not detected, check the
  SIM slot / `--uim-get-card-status`.
- **No ESN / ESN `B0000000`**: `/boot/modem_fs1`/`fsg` were not restored; see
  §4.
- **IMEI reverts after reboot**: the NV write was not EFS2-synced; see §5.6.
- **`rmtfs` fails to open the EFS files**: the `/boot` files are missing or the
  service still has the old `ExecStart`; check
  `/etc/systemd/system/rmtfs.service.d/override.conf`.
- **Modem stop/reboot hangs**: pending EFS2 sync / rmtfs teardown; power-cycle
  (§8).
- **No `wwan0`**: see §9; the modem has not opened a BAM-DMUX channel.
- **DIAG commands ignored**: the feature mask (§5.2 step 2) was not sent on
  `DIAG_CNTL`, or the wrong rpmsg channel was picked after a modem restart.
