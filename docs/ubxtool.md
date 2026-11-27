# Using ubxtool with a u-blox receiver

A practical introduction, written against gpsd 3.25 and a ZED-F9P (firmware HPG 1.13, protocol version 27.12). Every example output below was produced on that receiver. The full reference is `man ubxtool` and `ubxtool -h -v 2`.

## What ubxtool is

`ubxtool` is a command-line program from the gpsd project. It does two jobs:

- **It sends commands to the receiver** in the u-blox binary protocol (UBX): polls ("send me message X once"), configuration changes, saves and resets.
- **It decodes what the receiver sends back** and prints it as readable text, for as many seconds as you tell it to listen.

It does not keep running and it does not log. One invocation sends its commands, listens for a while (`-w` seconds, 2 by default) and exits.

## The options you need every time

| Option | What it does |
|---|---|
| `-f /dev/ttyACM0` | Talk to the receiver directly through its serial port. Without `-f`, ubxtool talks through the gpsd service instead, which must then be running. |
| `-P 27.12` | The protocol version of the receiver. Without it ubxtool assumes protocol 10 (a u-blox 5 from 2008) and uses the old style of configuration commands, which the F9P partly ignores without saying so. The F9P reports its version in `MON-VER` as `PROTVER=27.12`. |
| `-w N` | Listen for N seconds before exiting. `-w 0` listens until Ctrl-C. |
| `-r` | Read only: send nothing to the receiver, only decode what it sends. The safest way to look. |
| `-v N` | How much detail to print, 0 to 5. The default prints each decoded message; `-v 3` adds the raw bytes. |

To find the protocol version of a receiver you have not used before, poll `MON-VER` with only `-f`. A poll works with any protocol version, so `-P` is not needed yet:

```sh
ubxtool -f /dev/ttyACM0 -p MON-VER | grep -E "MOD=|FWVER=|PROTVER="
```

Without `-f`, ubxtool tries to reach gpsd and fails with `failed to connect to gpsd [Errno 111] Connection refused` when gpsd is not running.

Typing the first two every time is tedious, so put them in the `UBXOPTS` environment variable, which ubxtool reads before the command line:

```sh
export UBXOPTS="-P 27.12 -f /dev/ttyACM0"
```

All examples below assume this is set. Add it to `~/.bashrc` if it should survive new shells.

## Looking without changing anything

```sh
ubxtool -r -w 5                 # decode whatever the receiver sends for 5 seconds
ubxtool -p MON-VER              # model, firmware, protocol version
ubxtool -p NAV-PVT              # one position solution
ubxtool -p NAV-SAT              # satellites in view: constellation, signal strength, elevation
ubxtool -p MON-RF               # antenna status and jamming indicator
ubxtool -p STATUS               # a collection of status polls in one go
```

A `-p` poll is a request for one message, so it does not change anything on the receiver. While ubxtool listens for the answer, it also prints every other message the receiver happens to send, which is why one `MON-VER` poll can print several screens.

`-p` also accepts a few commands that do change things: `SAVE`, `RESET`, `COLDBOOT`, `WARMBOOT`, `HOTBOOT`, `MODEL`, and the `set` forms listed in `ubxtool -h -v 2`. Read the description in that list before using a preset you have not used before.

In `NAV-SAT` output, `gnssId` is the constellation: 0 GPS, 1 SBAS, 2 Galileo, 3 BeiDou, 5 QZSS, 6 GLONASS. If no `gnssId 3` appears, BeiDou is switched off.

## How the receiver stores settings: layers

Every setting has a value in up to four places, called layers:

| Layer | Read with `-g` as | Written with `-z` as | What it is |
|---|---|---|---|
| RAM | `0` | `1` | What the receiver uses right now. Lost when power is removed. |
| BBR (battery-backed RAM) | `1` | `2` | Survives a short power loss if the module has a backup battery. Often empty. |
| Flash | `2` | `4` | Read into RAM at every start-up. Survives power loss. |
| Default | `7` | (cannot be written) | The factory value, built into the firmware. |

The two columns use different numbers on purpose, and this is the easiest thing to get wrong. Reading (`-g`) takes the layer's index: 0, 1, 2 or 7. Writing (`-z`) takes a bit mask, where you add up the layers you want: 1 for RAM, 2 for BBR, 4 for flash, so 5 means RAM and flash together.

At start-up the receiver builds RAM from the default layer, then applies whatever is in flash, then whatever is in BBR. A setting that is not in flash or BBR therefore has its factory value after a power cycle.

## Configuration items: reading, setting, deleting

Modern u-blox receivers (protocol 23 and later) name every setting, for example `CFG-RATE-MEAS` (time between measurements in milliseconds) or `CFG-SIGNAL-BDS_ENA` (BeiDou on or off). The u-blox interface description for the ZED-F9P lists them all; `ubxtool -h -v 3` prints the names ubxtool knows, so `ubxtool -h -v 3 | grep -i rate` finds the rate settings.

**Read one setting from every layer** (changes nothing):

```sh
ubxtool -g CFG-SIGNAL-BDS_ENA
```

```
UBX-CFG-VALGET:
  layers (ram)
    item CFG-SIGNAL-BDS_ENA/0x10310022 val 0
UBX-ACK-NAK:
  NAK to Class x06 (CFG) ID x8b (VALGET)
UBX-CFG-VALGET:
  layers (flash)
    item CFG-SIGNAL-BDS_ENA/0x10310022 val 0
UBX-CFG-VALGET:
  layers (default)
    item CFG-SIGNAL-BDS_ENA/0x10310022 val 1
```

Read it as: off now (RAM 0), saved as off (flash 0), on from the factory (default 1). The `NAK` in the middle is the answer for the BBR layer, which held nothing on that receiver. It is not an error.

**Read every setting from one layer** (changes nothing):

```sh
ubxtool -g CFG,0,0,1300 -w 8 | grep "item CFG-"      # all of RAM
ubxtool -g CFG,2,0,1300 -w 8 | grep "item CFG-"      # everything saved in flash
```

The numbers are layer, first position and how many items. If the second command prints nothing, nothing is saved in flash and the receiver starts with factory settings.

**Set a setting:**

```sh
ubxtool -z CFG-RATE-MEAS,100,1      # 100 ms, in RAM only: undone by a power cycle
ubxtool -z CFG-RATE-MEAS,100,5      # in RAM and flash: kept after a power cycle
ubxtool -z CFG-RATE-MEAS,100        # no layer given: RAM and flash
```

Always give the layer. Writing RAM only first, checking, and then saving is the safest order.

**Delete a setting from BBR and flash**, so that the factory value applies again after the next power cycle (RAM keeps the current value until then):

```sh
ubxtool -x CFG-RATE-MEAS
```

## Saving and resetting everything

```sh
ubxtool -p SAVE      # copy every setting currently in RAM into flash
ubxtool -p RESET     # erase everything saved and return to factory settings
```

`SAVE` saves all of RAM, including changes you did not make yourself (for example the ones gpsd makes when it opens the receiver), so check RAM with `-g CFG,0,0,1300` before saving. `RESET` cannot be undone: dump the flash layer to a file first (`ubxtool -g CFG,2,0,1300 -w 8 > flash-backup.txt`) if anything saved there might be needed again.

## Shortcuts: -e and -d

`-e` (enable) and `-d` (disable) take names such as `RAWX`, `SFRBX`, `NMEA`, `BEIDOU` or `GALILEO,2`, and send a group of settings at once. They are convenient, but the help text does not say which layers or which ports they change, so for anything meant to last, set the individual items with `-z` instead and know exactly what changed.

## Common pitfalls

- **After ubxtool exits, `cat /dev/ttyACM0` prints nothing.** ubxtool leaves the port in a mode where a read returns at once when no byte is waiting, and `cat` takes that as end of file. The receiver is still sending. Fix it before using `cat` or `str2str`:

  ```sh
  stty -F /dev/ttyACM0 raw -echo
  ```

  This changes the Linux side of the port, not the receiver.

- **Only one program can use the port properly at a time.** If gpsd, `str2str` or another ubxtool is reading, they take bytes from each other. Check with `fuser -v /dev/ttyACM0` before starting anything.

- **Permission denied on /dev/ttyACM0.** The user must be in the `dialout` group, and the shell must have been started after joining it. `id -nG` shows the groups the current shell has.

- **A warning that protVer is 27.00 and should be 27.12** means `-P 27` was given instead of `-P 27.12`. It is harmless, but use the full number.

- **Running ubxtool with sudo** is not needed and the manual warns that it loses functionality.
