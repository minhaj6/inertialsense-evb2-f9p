# Raw GNSS data from the ZED-F9P on an InertialSense EVB-2

How to keep using an InertialSense EVB-2 evaluation board after InertialSense dropped support for it: configure the board with the old tools, and log raw measurements straight from the u-blox ZED-F9P GNSS receiver it carries.

## Story behind this repository :) 

The InertialSense EVB-2 carries a uINS-3 inertial navigation module and a u-blox ZED-F9P multi-band GNSS receiver. InertialSense no longer supports the uINS-3 or the EVB-2 board.

- **The current SDK tools cannot talk to it.** From SDK release 2.0, cltool and EvalTool speak a protocol that is not backward compatible, and the release notes state that the uINS-3 is not supported. On a uINS-3 board the current cltool only reports that the port could not be opened.
- **No new firmware will come.** The last uINS-3 firmware is 1.12.0 and the last EVB-2 firmware is 1.11.2, both from 2024.

The ZED-F9P on the board is still a good GNSS receiver with a lot of functionality: it tracks GPS, GLONASS, Galileo and BeiDou on two frequency bands, computes RTK positions at centimetre level, and outputs its raw measurements (pseudorange, carrier phase, Doppler and signal strength for every signal). It even has a coarse spectrum analyzer for the GNSS L1/L2 bands. We want those measurements as they come from the u-blox receiver, not through the InertialSense module. Two things stand in the way, and this repository documents both:

- **The board keeps configuring the F9P.** The uINS-3 talks to the F9P over the F9P's UART1. It sets the F9P's rate and constellations at start-up, and puts them back about 30 s after anyone changes them on the F9P. So they have to be changed in the board's own settings, with an old cltool that still understands the board.
- **The raw data must not pass through the module.** The F9P has its own USB port. Its raw measurements (`UBX-RXM-RAWX`) and navigation messages (`UBX-RXM-SFRBX`) are logged from there, untouched by the board, and converted to RINEX.

## What is here

| Path | What it is |
|---|---|
| [`docs/inertialsense-evb2.md`](docs/inertialsense-evb2.md) | What the EVB-2 does to the F9P it carries, why the current Inertial Sense tools cannot talk to it, which cltool to build, and how to change the board's settings. |
| [`docs/logging.md`](docs/logging.md) | The whole logging procedure, from plugging in the cables to RINEX files. |
| [`docs/ubxtool.md`](docs/ubxtool.md) | A practical introduction to `ubxtool`, used to check the F9P and switch on its raw output. |
| [`scripts/log-ubx.sh`](scripts/log-ubx.sh) | Records the F9P's USB byte stream to one `.ubx` file per period (one hour by default), named in GPS time. Runs until it is stopped. |
| [`scripts/ubx2rinex.sh`](scripts/ubx2rinex.sh) | Converts one or more `.ubx` files into one RINEX 3.04 observation file (`.obs`) and one mixed navigation file (`.nav`). |
| [`scripts/f9p-raw.sh`](scripts/f9p-raw.sh) | Sets the F9P's measurement rate, switches on GPS, Galileo and BeiDou signals, and switches on raw output on USB, all with ubxtool. Only for an F9P that the uINS-3 does not configure, for example while the module is not running. On a working EVB-2 the board puts the rate and signals back, so use [`docs/logging.md`](docs/logging.md), step 4, instead. |

Each script prints its options when it is run without arguments or with a wrong option.

## What the tools need

- **Linux**, with the user in the `dialout` group so that serial ports can be opened (`sudo usermod -aG dialout "$USER"`, then log in again).
- **cltool from Inertial Sense SDK 1.x** (1.8.7 works with firmware 1.9.0), built from source. How to build it is in [`docs/inertialsense-evb2.md`](docs/inertialsense-evb2.md#which-cltool).
- **`ubxtool`** from gpsd, to check the F9P and switch on its raw output (`sudo apt install gpsd-clients python3-gps python3-serial`). Stop gpsd while logging, because two programs cannot read the same port.
- **`str2str` and `convbin` from RTKLIB-EX 2.5.1** (<https://github.com/rtklibexplorer/RTKLIB>, tag `v2.5.1`). `ubx2rinex.sh` uses convbin's `-MULTICODE` option, which plain RTKLIB 2.4.3 does not have. Build them with `make` in `app/consapp/str2str/gcc` and `app/consapp/convbin/gcc`. `ubx2rinex.sh` uses the convbin given in `$CONVBIN`, otherwise one in the same folder as the script, otherwise the one on `PATH`.

## Quick start

Connect both USB cables: the board's `EVB USB` and the F9P's own USB.

```sh
B=/dev/serial/by-id/usb-03eb_6124-if00     # the EVB-2 board
F=/dev/serial/by-id/usb-u-blox_AG_-_www.u-blox.com_u-blox_GNSS_receiver-if00

# 1. on the board, once: 1 Hz and all constellations including BeiDou
cltool -c $B -flashCfg > board-flashcfg-before.txt
cltool -c $B "-flashCfg=gnssSatSigConst=0x13FF|startupGPSDtMs=1000"
cltool -c $B -reset                        # then wait about 30 s

# 2. on the F9P, after every power cycle: raw output on its USB, in RAM only
ubxtool -P 27.12 -f $F -w 1 -z CFG-MSGOUT-UBX_RXM_RAWX_USB,1,1 \
    -z CFG-MSGOUT-UBX_RXM_SFRBX_USB,1,1 -z CFG-USBOUTPROT-NMEA,0,1
stty -F $F raw -echo                       # ubxtool leaves the port in a mode str2str cannot read

# 3. log and convert
scripts/log-ubx.sh -d $F                   # one file per hour in ubx/, until Ctrl-C
scripts/ubx2rinex.sh -o rinex ubx/*.ubx
```

[`docs/logging.md`](docs/logging.md) explains each step, the checks before logging, and what to do after a power cycle.
