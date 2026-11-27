# An InertialSense EVB-2 board on a ZED-F9P

What an InertialSense EVB-2 evaluation board with a uINS-3 module does to the u-blox ZED-F9P it is connected to, and how to change it. Measured on a uINS-3.2 (hardware 3.2.4) with firmware 1.9.0 on an EVB-2 with bridge firmware 1.9.0, both from December 2022.

## Summary

- **The board configures the F9P** over the F9P's UART1: rate, constellations, dynamic model and the messages it needs. It does this at start-up, and again about 30 s after the F9P's output to it changes.
- **Changes made on the F9P with ubxtool therefore do not last.** Rate and constellations have to be changed in the board's settings.
- **The board's settings that matter:** `gnssSatSigConst` (which constellations) and `startupGPSDtMs` (time between measurements).
- **Use a cltool from the board's firmware era.** The current Inertial Sense tools speak a newer protocol and cannot talk to uINS-3 boards at all.

## The board's USB connection

- **USB ID:** the board appears as `03eb:6124`, with no manufacturer, product or serial number, as `/dev/ttyACM*`, and in `/dev/serial/by-id/` as `usb-03eb_6124-if00`. `lsusb` names this ID "Atmel Corp. at91sam SAMBA bootloader". That name belongs to the USB ID only; a board running its normal firmware shows it too.
- **How to tell a real bootloader from normal firmware:** a SAM-BA ROM bootloader answers the read-only commands `N#` and `V#` (its version). A board running normal firmware answers neither, and an old enough cltool can read its settings.
- **Which connector:** `EVB USB` reaches the EVB-2's bridge processor, which passes cltool's requests on to the uINS module. That is enough for everything here.
- **Quiet until asked:** the board sends nothing on USB until a program asks it for data, so listening with `cat` shows nothing.

## How the board resets the F9P

Measured with the F9P's own message counters (`ubxtool -p MON-COMMS`, port `0x100` is UART1):

| What happened | UBX messages the F9P received on UART1 |
|---|---|
| nothing changed, for 20 s and later for 40 s | none |
| rate set to 1000 ms with ubxtool, in RAM | none for about 30 s, then a burst of 19 messages; the rate was back at 200 ms and BeiDou off |
| board's settings changed to 1000 ms and BeiDou, then the board restarted | one burst of 19 messages at start-up, then none for as long as it was watched (more than a day) |

What this shows:
- **There is no timer.** The board stays quiet while nothing changes.
- **The board does not read the F9P's settings.** Any request it sent would be counted, and there were none between the bursts.
- **It reacts to the F9P's output.** The likely mechanism, which is our reading of the counters and not documented: the board expects one epoch from the F9P every `startupGPSDtMs`. When the stream changes (fewer epochs, or a gap while tracking restarts after a signal change), it treats the receiver as faulty after about 30 s and sends its start-up configuration again.
- **Changing only the F9P's USB outputs is safe.** It does not change what comes out on UART1, so the board does not react.

## The board's settings

Read all of them with `cltool -c $B -flashCfg`. The ones that matter here:

| Setting on the board | Value found | What it does on the F9P |
|---|---|---|
| `gnssSatSigConst` | `0x133F` | GPS, QZSS, Galileo, GLONASS and SBAS, no BeiDou |
| `startupGPSDtMs` | 200 | one measurement every 200 ms (5 Hz) |
| `insDynModel` | 8 | airborne dynamic model (`CFG-NAVSPG-DYNMODEL` 8) |
| `ser0/1/2BaudRate` | 921600 | the F9P's `CFG-UART1-BAUDRATE` |

Meaning of the two main settings, from `src/data_sets.h` of SDK 1.8.7:
- `gnssSatSigConst` is a bit mask: GPS `0x0003`, QZSS `0x000C`, Galileo `0x0030`, BeiDou `0x00C0`, GLONASS `0x0300`, SBAS `0x1000`. All of them together is `0x13FF`.
- `startupGPSDtMs` is the "GPS measurement (system input data) update period in milliseconds set on startup. 200ms minimum (5Hz max)". Newer firmware calls it `startupGnssDtMs`.

## Changing the settings

This writes the board's flash. Save the current settings first.

```sh
B=/dev/serial/by-id/usb-03eb_6124-if00

cltool -c $B -flashCfg > board-flashcfg-before.txt

# 1. write the two settings into the board's flash
cltool -c $B "-flashCfg=gnssSatSigConst=0x13FF|startupGPSDtMs=1000"

# 2. read them back; expect gnssSatSigConst = 0x13FF and startupGPSDtMs = 1000
cltool -c $B -flashCfg | grep -E "gnssSatSigConst|startupGPSDtMs"

# 3. restart the uINS so that it configures the F9P with the new values
cltool -c $B -reset
```

- **Step 1 prints** "Updated flash config key ..." for each setting. If it prints "Unrecognized flash config key", nothing was changed for that key.
- **After step 3,** wait about 30 s for the board to start and send its setup to the F9P. Then check the F9P: `CFG-RATE-MEAS` should be 1000 and `CFG-SIGNAL-BDS_ENA` 1 ([`logging.md`](logging.md), step 3), still after 2 minutes.
- **To go back,** run step 1 with the values saved before, then step 3.
- **Do not use** `-factoryReset` (erases the board's whole configuration), `-romBootloader`, or the firmware update options (`-uf`, `-ub`).

Other cltool options used here: `-evbFlashCfg` reads and changes the EVB-2 bridge processor's settings, `-resetEvb` restarts the bridge, and `-s -did DID_DEV_INFO DID_EVB_DEV_INFO` shows the firmware versions.

## Which cltool

From the SDK release pages (<https://github.com/inertialsense/inertial-sense-sdk/releases>):

| Release | Date | What it contains for the uINS-3 and EVB-2 |
|---|---|---|
| 1.11.2 | 2024-02-27 | uINS-3 v1.11.2, EVB-2 v1.11.2 |
| 1.12.0 | 2024-05-21 | uINS-3 v1.12.0, EVB-2 still v1.11.2, EvalTool 1.12.0 with a Linux installer. The last release with uINS-3 firmware. |
| 2.0.1 and later | from 2024-02-27 | "IS-uINS-3 IS NOT SUPPORTED ON 2.x.x AND NEWER RELEASES"; the 2.0 protocol is "not backwards compatible with any 1.x release" |

What this means:
- **The current cltool and EvalTool 2.x and newer cannot work with uINS-3 boards,** whatever firmware they run. The current cltool reports that the port could not be opened, even though it opens; the board does not understand the newer protocol.
- **Use a 1.x cltool,** ideally the release that matches the board's firmware. Firmware 1.9.0 works with cltool 1.8.7 and already has both settings above, so no firmware update is needed to change them.
- **Firmware updates:** the newest firmware is 1.12.0 for the uINS-3 and 1.11.2 for the EVB-2. Release 1.12.0 notes: "To update IMX firmware from prior to 1.10.0, you must use the EvalTool or SDK 1.10.x or prior", so from 1.9.0 the update takes two steps.

Building cltool 1.8.7 on Linux:

```sh
git clone --depth 1 --branch 1.8.7 https://github.com/inertialsense/inertial-sense-sdk.git inertial-sense-sdk-1.8.7
cd inertial-sense-sdk-1.8.7/cltool && mkdir -p build && cd build
cmake .. -DCMAKE_BUILD_TYPE=Release && make -j"$(nproc)"
```

## References

- EVB-2 hardware: <https://docs.inertialsense.com/user-manual/hardware/EVB2/>
- The module configures the receiver's constellations at start-up: <https://docs.inertialsense.com/user-manual/gnss/ublox_pointperfect/>
- Constellation masks: <https://docs.inertialsense.com/user-manual/gnss/gnss_constellations>
- cltool: <https://docs.inertialsense.com/user-manual/software/cltool/>
