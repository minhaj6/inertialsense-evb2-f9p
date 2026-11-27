# Logging raw F9P data

The whole procedure, from plugging in the cables to RINEX files, for the ZED-F9P (firmware HPG 1.13, protocol version 27.12) on an InertialSense EVB-2 board, logged at 1 Hz with GPS, GLONASS, Galileo, BeiDou and SBAS.

Run the commands from the top folder of this repository, in a shell where `id -nG` lists `dialout`. `ubxtool` is explained in [`ubxtool.md`](ubxtool.md).

## How it fits together

- **The F9P** is the receiver. Its own USB cable carries the raw data that is logged: `UBX-RXM-RAWX` (measurements) and `UBX-RXM-SFRBX` (navigation messages).
- **The InertialSense EVB-2 board's uINS-3 module** talks to the F9P over the F9P's UART1. It sets the F9P's measurement rate and constellations when it starts, and again about 30 s after they change. So the rate and the constellations are set **on the board**, not on the F9P. Details are in [`inertialsense-evb2.md`](inertialsense-evb2.md).
- **The raw data is logged from the F9P's own USB,** not through the board. Only there do the receiver's UBX messages come out untouched.

## 1. Connect and identify the devices

Plug in both USB cables: the F9P's own USB and the board's `EVB USB`.

```sh
ls -l /dev/serial/by-id/
```

| Name in `/dev/serial/by-id/` | Device |
|---|---|
| `usb-u-blox_AG_-_www.u-blox.com_u-blox_GNSS_receiver-if00` | the F9P |
| `usb-03eb_6124-if00` | the InertialSense EVB-2 board (`lsusb` calls this USB ID a "SAMBA bootloader"; that name belongs to the ID and does not mean the board is in a bootloader) |

The `ttyACM0` and `ttyACM1` numbers change with the order of plugging in, so the commands below use the `by-id` names:

```sh
F=/dev/serial/by-id/usb-u-blox_AG_-_www.u-blox.com_u-blox_GNSS_receiver-if00
B=/dev/serial/by-id/usb-03eb_6124-if00
```

## 2. Check the board's settings (once per board)

```sh
cltool -c $B -flashCfg | grep -E "gnssSatSigConst|startupGPSDtMs"
```

Use the cltool that matches the board's firmware ([`inertialsense-evb2.md`, "Which cltool"](inertialsense-evb2.md#which-cltool)). For BeiDou at 1 Hz, expect `gnssSatSigConst = 0x13FF` and `startupGPSDtMs = 1000`. These are stored in the board's flash and survive power cycles.

**If the values are different,** save the old ones and change them. This writes the board's flash:

```sh
cltool -c $B -flashCfg > board-flashcfg-before.txt     # keep the old values first
cltool -c $B "-flashCfg=gnssSatSigConst=0x13FF|startupGPSDtMs=1000"
cltool -c $B -reset    # restarts the module; it configures the F9P again
```

Wait about 30 s after `-reset`.

## 3. Check what the board set on the F9P

```sh
ubxtool -P 27.12 -f $F -w 1 -g CFG-RATE-MEAS,0      # expect val 1000
ubxtool -P 27.12 -f $F -w 1 -g CFG-SIGNAL-BDS_ENA,0 # expect val 1
stty -F $F raw -echo
```

The `,0` reads the active (RAM) value. The `stty` line is needed after every ubxtool call before logging, because ubxtool leaves the port in a mode where `str2str` reads nothing.

## 4. Switch on raw output on the F9P's USB

Only the message outputs are set, in RAM. The rate and the signals are left as the board set them. Sending signal settings again would restart the F9P's tracking and could make the board step in.

```sh
ubxtool -P 27.12 -f $F -w 1 -z CFG-MSGOUT-UBX_RXM_RAWX_USB,1,1 \
    -z CFG-MSGOUT-UBX_RXM_SFRBX_USB,1,1 -z CFG-MSGOUT-UBX_NAV_PVT_USB,1,1 \
    -z CFG-MSGOUT-UBX_NAV_SAT_USB,1,1 -z CFG-MSGOUT-UBX_NAV_SIG_USB,1,1 \
    -z CFG-MSGOUT-UBX_MON_RF_USB,1,1 -z CFG-USBOUTPROT-NMEA,0,1
stty -F $F raw -echo
```

What each item does: RAWX gives the measurements, SFRBX the navigation messages, NAV-PVT the receiver's own position, NAV-SAT and NAV-SIG the satellite and signal status, MON-RF the antenna and jamming status. The value 1 means once per epoch. `CFG-USBOUTPROT-NMEA,0` stops NMEA text on USB. The last `,1` of each item means RAM only: a power cycle of the F9P switches all of this off again, and then this step has to be repeated.

Do not use `scripts/f9p-raw.sh` for this. It also sends the signal settings, which is what this step avoids.


## 5. Check before logging

**Listen for 10 seconds:**

```sh
ubxtool -P 27.12 -f $F -r -w 10 | grep -o "^UBX-[A-Z]*-[A-Z0-9]*" | sort | uniq -c
stty -F $F raw -echo
```

Expect 10 each of `UBX-RXM-RAWX`, `UBX-NAV-PVT`, `UBX-NAV-SAT`, `UBX-NAV-SIG` and `UBX-MON-RF`, and a few hundred `UBX-RXM-SFRBX`. If nothing at all comes back, `$F` is probably not the F9P; check step 1.

**BeiDou in the measurements:**

```sh
ubxtool -P 27.12 -f $F -r -w 2 | grep -c "gnssId 3"    # more than 0
stty -F $F raw -echo
```

**The settings hold.** Wait 2 minutes and repeat step 3. A board with different settings steps in about 30 s after a change.

## 6. Start the logger

```sh
setsid nohup scripts/log-ubx.sh -d $F > log-ubx.out 2>&1 < /dev/null &
```

- **What it writes:** one file per hour, `ubx/rooftop_YYYYMMDD_HHMM.ubx` (change the prefix with `-p`). File names are in GPS time. With the messages of step 4 at 1 Hz, expect about 5 kB/s, about 450 MB per day.
- **It survives logging out:** `setsid nohup` detaches it from the terminal. To keep it running after an SSH session ends, lingering must be on for the user (`loginctl enable-linger`).
- **Consecutive files overlap** by about a minute, because the file switch follows the computer's clock and the names follow GPS time.
- **`log-ubx.sh` options:** `-o` output folder (`ubx`), `-p` file name prefix, `-s` hours per file (1), `-d` device.

## 7. While it runs

```sh
pgrep -a str2str                              # is the logger running?
tail -c 300 log-ubx.out | tr '\r' '\n'        # bytes so far; a new line every 5 s
ls -lh ubx/ | tail -3                         # the newest files
```

The byte count should grow by about 27 kB every 5 s. If it stops growing, the F9P probably lost power or its USB was unplugged. See "After a power cycle" below.

## 8. Stop the logger

```sh
pkill -INT -x str2str
```

## 9. Convert to RINEX

```sh
scripts/ubx2rinex.sh -o rinex ubx/rooftop_YYYYMMDD_*.ubx
```

- **What it writes:** all files given are joined into one RINEX 3.04 observation file (`.obs`) and one mixed navigation file (`.nav`), named after the first input file.
- **Do not use `-i 1`.** The F9P's epochs can sit a few ms off the full second (for example 9 ms before it). With `-i`, convbin keeps only epochs within a few ms of a full second, so it may drop all of them and write no `.obs` file. The data is already at the logged rate.
- **Expected observation types:** GPS `C1C … C2L …`, GLONASS `C1C … C2C …`, Galileo `C1C … C7Q …`, BeiDou `C2I L2I D2I S2I`, SBAS `C1C …`.
- **Quick check of a result:**

  ```sh
  grep "SYS / # / OBS TYPES" rinex/*.obs
  grep -c '^>' rinex/*.obs    # number of epochs; 3600 per full hour at 1 Hz
  ```

## About the F9P's clock in the data

The F9P's receiver clock runs free: the epoch time tags drift away from the full GPS second (by about 1 ms every 80 minutes on the receiver these notes were written with). When the offset reaches about 10 ms, the receiver moves its clock back by about 20 ms. That epoch has the clock-reset bit set in `recStat` of `UBX-RXM-RAWX`, and all pseudoranges and carrier phases jump by the same time step times the speed of light. Doppler is not affected. Anything that uses the receiver clock bias from these data must remove those steps.

## After a power cycle of the F9P

- **What is lost and what is not:** the board's settings and the F9P's flash are not affected. The board configures the F9P again at start-up. Only the raw output on USB is off again.
- **What to do:**
  1. Stop the logger (step 8). Otherwise it keeps writing files without raw measurements.
  2. Check the board's work (step 3).
  3. Switch on the raw output again (step 4) and check it (step 5).
  4. Start the logger again (step 6).

## Things not to do

- **Changing the rate or constellations on the F9P with ubxtool.** The board undoes it about 30 s later. Change the board's settings (step 2).
- **`ubxtool -p RESET` or `-p SAVE` on the F9P.** RESET erases the F9P's saved settings. SAVE copies all of RAM into flash. Both can affect the setup the board relies on. Save the flash layer to a file first if either is ever needed ([`ubxtool.md`](ubxtool.md)).
- **`-factoryReset`, `-romBootloader` or firmware updates with cltool.** Not needed for logging. See [`inertialsense-evb2.md`](inertialsense-evb2.md) before any update.
