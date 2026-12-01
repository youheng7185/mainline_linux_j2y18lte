# J2 Pro (j2y18lte) Sensor Verification

Run these on the device over SSH. All three drivers are built-in.

## 1. K2HH accelerometer (ST lis2hh12, IIO)

```sh
A=$(grep -l lis2hh12 /sys/bus/iio/devices/iio:device*/name | xargs dirname)
cat $A/name
cat $A/in_accel_x_raw $A/in_accel_y_raw $A/in_accel_z_raw

# live stream (Ctrl-C to stop)
watch -n1 "cat $A/in_accel_x_raw $A/in_accel_y_raw $A/in_accel_z_raw"
```

Expect a device named `lis2hh12` and changing x/y/z raw values.

## 2. STK3013 proximity sensor (IIO)

```sh
P=$(grep -l stk3013 /sys/bus/iio/devices/iio:device*/name | xargs dirname)
cat $P/name
cat $P/in_proximity_raw

# live stream; cover/uncover the sensor and watch the value change
watch -n0.5 "cat $P/in_proximity_raw"
```

Expect a device named `stk3013`; raw value rises when something is near/covering
the sensor and drops back when uncovered.

## 3. A96T316AU touch keys (input)

```sh
# find the event node for "ABOV A96T316AU touch keys"
grep -A5 "ABOV A96T316AU touch keys" /proc/bus/input/devices

# monitor it (replace event0 with the actual node from above)
evtest /dev/input/event0
```

Press the recent/back keys; expect `KEY_APPSELECT` (recent) and `KEY_BACK`.
If `evtest` is not installed:

```sh
hexdump -C /dev/input/event0
```

## Quick health check (all at once)

```sh
for d in /sys/bus/iio/devices/iio:device*; do echo "$d: $(cat $d/name)"; done
grep -A5 "ABOV A96T316AU touch keys" /proc/bus/input/devices
grep -iE "stk3013|a96t316au|lis2hh12|msmgpio +4[23]|msmgpio +124" /proc/interrupts
dmesg | grep -iE "stk3013|lis2hh12|a96t316au|st-accel"
```

Expected devices: `lis2hh12`, `stk3013`, and input `ABOV A96T316AU touch keys`
(`event0`). Note: `abov/a96t316au_j2y18.fw` may log "not available (-2)"; this is
expected because firmware flashing is not implemented.
