#!/bin/sh
# Turn on raw measurement output (UBX-RXM-RAWX, UBX-RXM-SFRBX) on the USB port
# of a u-blox F9 receiver.
#
#   f9p-raw.sh [-r rate_ms] [-l layers] [-d device]
#
#   -r  time between measurements in ms        [100, i.e. 10 Hz]
#   -l  configuration layers, as a bit mask:    [1]
#       1 = RAM only (undone by a power cycle), 4 = flash only, 5 = RAM and flash
#   -d  serial device                           [/dev/ttyACM0]
#
# Also switches on all GPS, Galileo and BeiDou signals the F9P tracks and
# switches NMEA off on USB. Needs ubxtool (gpsd) and read/write access to the
# device. Prints the receiver's answer to each command, then the active (RAM)
# value of every setting, so a setting that did not stick is visible.
set -eu

rate=100 layers=1 dev=/dev/ttyACM0
while getopts r:l:d: opt; do
    case $opt in
        r) rate=$OPTARG ;;
        l) layers=$OPTARG ;;
        d) dev=$OPTARG ;;
        *) sed -n '2,16p' "$0"; exit 2 ;;
    esac
done

ubx() { ubxtool -P 27.12 -f "$dev" -w 1 "$@" 2>&1 || true; }

# Send several items in one command (one UBX-CFG-VALSET per -z) and print the
# receiver's answer. Arguments are ITEM=VALUE pairs.
set_items() {
    args=""
    for kv in "$@"; do args="$args -z ${kv%%=*},${kv#*=},$layers"; done
    # shellcheck disable=SC2086
    answer=$(ubx $args | grep -o -E '(ACK|NAK) to Class x06 \(CFG\) ID x8a' \
             | cut -d' ' -f1 | sort | uniq -c | tr -s ' ' | tr '\n' ' ')
    printf '%s\t%s\n' "$*" "${answer:-no answer}"
}

# Every signal change restarts the receiver's tracking, and the u-blox
# interface description asks for all signal settings in one UBX-CFG-VALSET
# message. ubxtool sends one message per -z, so the message is built here:
# class 06, id 8a, then version 0, layers, two reserved bytes, and for each
# item its 4-byte key (little-endian) and a 1-byte value. Keys are from the
# u-blox interface description (CFG-SIGNAL-*).
signals_on() {
    payload="00,$(printf '%02x' "$layers"),00,00"
    for key in 1031001f 10310001 10310003 \
               10310021 10310007 1031000a \
               10310022 1031000d 1031000e; do
        # GPS: ENA L1CA L2C   Galileo: ENA E1 E5B   BeiDou: ENA B1 B2
        le=$(printf '%s' "$key" | sed 's/\(..\)\(..\)\(..\)\(..\)/\4,\3,\2,\1/')
        payload="$payload,$le,01"
    done
    answer=$(ubx -c "06,8a,$payload" | grep -o -E '(ACK|NAK) to Class x06 \(CFG\) ID x8a' \
             | head -1 | cut -d' ' -f1)
    printf 'GPS, Galileo and BeiDou signals on, one message\t%s\n' "${answer:-no answer}"
}

signals_on
sleep 3

# Message settings: the value is "send once every N measurements".
set_items CFG-RATE-MEAS="$rate" \
          CFG-MSGOUT-UBX_RXM_RAWX_USB=1 CFG-MSGOUT-UBX_RXM_SFRBX_USB=1 \
          CFG-MSGOUT-UBX_NAV_PVT_USB=1 CFG-MSGOUT-UBX_NAV_SAT_USB=10 \
          CFG-MSGOUT-UBX_NAV_SIG_USB=10 CFG-MSGOUT-UBX_MON_RF_USB=10 \
          CFG-USBOUTPROT-NMEA=0
sleep 2

echo "active values:"
for item in CFG-RATE-MEAS CFG-SIGNAL-GPS_ENA CFG-SIGNAL-GAL_ENA \
            CFG-SIGNAL-BDS_ENA CFG-SIGNAL-BDS_B1_ENA CFG-SIGNAL-BDS_B2_ENA \
            CFG-MSGOUT-UBX_RXM_RAWX_USB CFG-MSGOUT-UBX_RXM_SFRBX_USB \
            CFG-USBOUTPROT-NMEA; do
    ubx -g "$item,0" | grep -o -E 'item [A-Z0-9_-]+/0x[0-9a-f]+ val .*' \
        | sed 's#/0x[0-9a-f]*##; s/^item /  /'
done

# ubxtool leaves the port in non-blocking read mode; restore normal reads
# so that cat and str2str see data.
stty -F "$dev" raw -echo
