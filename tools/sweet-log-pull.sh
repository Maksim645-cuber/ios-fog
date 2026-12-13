#!/bin/sh
# Read the SWEET console log (kernel patch 0047) from a phone booted into
# TWRP/OrangeFox recovery (fastboot boot recovery/recovery.img; adb root shell).
#   tools/sweet-log-pull.sh OUT.txt
# Only reads the last 1025 blocks (4 KiB) of the selected iOS root/data
# partition. FOG_ROOT_PART may be iosroot or userdata; when unset both names
# are tried in that order.
set -eu
out=${1:?usage: sweet-log-pull.sh OUT.txt}
part=${FOG_ROOT_PART:-}
if [ -n "$part" ]; then
    case "$part" in
        iosroot|userdata|[A-Za-z0-9._-]*) ;;
        *) echo "FOG_ROOT_PART contains unsafe characters: $part" >&2; exit 2 ;;
    esac
    names=$part
else
    names='iosroot userdata'
fi
dev=$(adb shell "for name in $names; do
    for d in /dev/block/by-name/\$name /dev/block/bootdevice/by-name/\$name; do
        [ -e \"\$d\" ] && readlink -f \"\$d\" && exit 0
    done
done" | tr -d '\r')
[ -n "$dev" ] || { echo "no FOG_ROOT_PART/iosroot/userdata block device found" >&2; exit 1; }
sector=$(adb shell "blockdev --getss '$dev'" | tr -d '\r')
[ "$sector" = 4096 ] || { echo "unexpected logical sector size for $dev: $sector (need 4096)" >&2; exit 1; }
bytes=$(adb shell blockdev --getsize64 "$dev" | tr -d '\r')
min_bytes=$((1025 * 4096))
[ "$bytes" -ge "$min_bytes" ] || { echo "partition is too small for sweetlog: $bytes bytes" >&2; exit 1; }
skip=$((bytes / 4096 - 1025))
adb exec-out "dd if=$dev bs=4096 skip=$skip count=1025 2>/dev/null" > "$out.bin"
size=$(python3 -c 'import os,sys; print(os.path.getsize(sys.argv[1]))' "$out.bin")
[ "$size" -eq 4198400 ] || { echo "Incomplete console log read: $size bytes" >&2; exit 1; }
echo "$dev: $bytes bytes, sector=$sector, read blocks $skip.. ($size bytes)" >&2
python3 "$(dirname "$0")/sweet-log.py" "$out.bin" "$out"
