#!/bin/sh
# Record the raw byte stream of a receiver to files, one file per period.
#
#   log-ubx.sh [-o dir] [-p prefix] [-s hours] [-d device]
#
#   -o  output directory                       [ubx]
#   -p  file name prefix                       [rooftop]
#   -s  hours per file                          [1]
#   -d  serial device                           [/dev/ttyACM0]
#
# Files are named <prefix>_YYYYMMDD_HHMM.ubx in GPS time and start on whole
# periods. Runs until stopped (Ctrl-C or kill); str2str reconnects by itself
# if the device disappears for a while. Needs str2str (RTKLIB).
set -eu

dir=ubx prefix=rooftop hours=1 dev=/dev/ttyACM0
while getopts o:p:s:d: opt; do
    case $opt in
        o) dir=$OPTARG ;;
        p) prefix=$OPTARG ;;
        s) hours=$OPTARG ;;
        d) dev=$OPTARG ;;
        *) sed -n '2,13p' "$0"; exit 2 ;;
    esac
done

mkdir -p "$dir"
# Normal blocking reads; ubxtool leaves the port in a mode where reads return
# nothing. The baud rate in the str2str path is ignored on USB.
stty -F "$dev" raw -echo
exec str2str -in "serial://${dev#/dev/}:115200" \
             -out "file://$dir/${prefix}_%Y%m%d_%h%M.ubx::S=$hours"
