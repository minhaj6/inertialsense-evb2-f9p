#!/bin/sh
# Convert u-blox raw logs (.ubx) to RINEX 3.04 observation and navigation files.
#
#   ubx2rinex.sh [-i seconds] [-o dir] [-m marker] file.ubx ...
#
#   -i  observation interval in seconds; epochs in between are dropped  [all]
#       convbin keeps only epochs within a few ms of a multiple of the
#       interval. The F9P's raw epochs can sit several ms off the full
#       second (for example 9 ms before it), and then -i drops every epoch.
#       Leave -i out when the receiver already logs at the wanted rate.
#   -o  output directory                                         [same as input]
#   -m  marker name written to the header                         [ROOF]
#
# Several input files are joined into one RINEX file set, named after the
# first input: <base>.obs (observations, with Doppler and signal strength)
# and <base>.nav (navigation messages of all systems in one file, with the
# ionosphere, time offset and leap second header records).
# Signals keep u-blox's own codes (-MULTICODE): GPS L2C is 2L and Galileo E1
# is 1C, as in most CORS RINEX files, instead of RTKLIB's combined 2X and 1X.
# Needs convbin from RTKLIB-EX 2.5.1 (for -MULTICODE): the one in $CONVBIN if
# set, else one next to this script, else the one on PATH.
set -eu

interval="" outdir="" marker=ROOF
while getopts i:o:m: opt; do
    case $opt in
        i) interval=$OPTARG ;;
        o) outdir=$OPTARG ;;
        m) marker=$OPTARG ;;
        *) sed -n '2,21p' "$0"; exit 2 ;;
    esac
done
shift $((OPTIND - 1))
[ $# -ge 1 ] || { sed -n '2,21p' "$0"; exit 2; }

convbin=${CONVBIN:-$(dirname "$0")/convbin}
[ -x "$convbin" ] || convbin=convbin
base=$(basename "$1" .ubx)
dir=${outdir:-$(dirname "$1")}
mkdir -p "$dir"

# convbin reads one regular file, so several inputs are joined into a
# temporary file first.
input=$1
if [ $# -gt 1 ]; then
    # convbin ignores a file whose name starts with a dot
    input=$(mktemp --suffix=.ubx "$dir/ubx2rinex-joined.XXXXXX")
    trap 'rm -f "$input"' EXIT
    cat "$@" > "$input"
fi
"$convbin" -r ubx -ro -MULTICODE -v 3.04 -od -os -oi -ot -ol \
    ${interval:+-ti "$interval"} -hm "$marker" \
    -o "$dir/$base.obs" -n "$dir/$base.nav" "$input" 2>/dev/null
echo "$dir/$base.obs"
echo "$dir/$base.nav"
