#!/bin/bash
# Build the single HFSX iOS root image from an iPhone X IPSW on Linux.
# Reads the IPSW and writes a new image; never opens a phone block device.
# sudo tools/mkiosroot-linux.sh IOS.ipsw fog-ios-root.img [SIZE]
set -euo pipefail
[[ $EUID == 0 ]] || { echo 'run as root (sudo) to preserve iOS owners/modes' >&2; exit 1; }
[[ $# -ge 2 && $# -le 3 ]] || { echo "usage: $0 IOS.ipsw OUT.img [SIZE]" >&2; exit 2; }
ipsw=$(realpath "$1")
out=$(realpath -m "$2")
size=${3:-12800M}
[[ -f $ipsw ]] || { echo "IPSW missing: $ipsw" >&2; exit 1; }
[[ ! -e $out && ! -L $out ]] || { echo "refusing to overwrite $out" >&2; exit 1; }
for tool in unzip python3 rsync mount umount mkfs.hfsplus fsck.hfsplus; do
    command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done
command -v apfs-fuse >/dev/null || { echo 'missing apfs-fuse (install/build the Arch AUR package)' >&2; exit 1; }
work=$(mktemp -d "$(dirname "$out")/.fog-ios-root.XXXXXX")
cleanup() {
    for m in "$work"/os "$work"/sysos "$work"/appos "$work"/root; do
        mountpoint -q "$m" 2>/dev/null && umount "$m" || true
    done
    rm -rf "$work"
}
trap cleanup EXIT
manifest="$work/BuildManifest.plist"
unzip -p "$ipsw" BuildManifest.plist > "$manifest" || { echo 'IPSW has no BuildManifest.plist' >&2; exit 1; }
mapfile -t files < <(python3 - "$manifest" <<'PY'
import plistlib, sys
p = plistlib.load(open(sys.argv[1], 'rb'))
for ident in p.get('BuildIdentities', []):
    info = ident.get('Info', {})
    if info.get('DeviceClass', '').lower() == 'd22ap' or info.get('ProductType') == 'iPhone10,3':
        manifest = ident.get('Manifest', {})
        aliases = {
            'OS': ('OS',),
            'SystemOS': ('Cryptex1,SystemOS', 'SystemOS'),
            'AppOS': ('Cryptex1,AppOS', 'AppOS'),
        }
        for output, keys in aliases.items():
            for key in keys:
                item = manifest.get(key, {})
                name = item.get('Info', {}).get('Path') or item.get('Info', {}).get('Filename')
                if name:
                    print(output + '\t' + name)
                    break
        break
PY
)
get_manifest_file() {
    local key=$1 override=${2:-} line
    if [[ -n $override ]]; then printf '%s\n' "$override"; return; fi
    for line in "${files[@]}"; do [[ ${line%%$'\t'*} == "$key" ]] && printf '%s\n' "${line#*$'\t'}" && return; done
    echo "BuildManifest has no D22AP $key image; set FOG_${key^^}_DMG" >&2
    exit 1
}
os_name=$(get_manifest_file OS "${FOG_OS_DMG:-}")
sys_name=$(get_manifest_file SystemOS "${FOG_SYSTEMOS_DMG:-}")
app_name=$(get_manifest_file AppOS "${FOG_APPOS_DMG:-}")
for pair in "OS:$os_name" "SystemOS:$sys_name" "AppOS:$app_name"; do
    key=${pair%%:*}; name=${pair#*:}
    unzip -Z1 "$ipsw" | grep -Fx -- "$name" >/dev/null || { echo "$key image is not present in IPSW: $name" >&2; exit 1; }
    echo "extracting $key: $name"
    unzip -p "$ipsw" "$name" > "$work/$key.dmg"
done
set +e
"$(dirname "$0")/mkiosroot.sh" "$work/OS.dmg" "$work/SystemOS.dmg" "$work/AppOS.dmg" "$out" "$size"
status=$?
set -e
if [[ $status != 0 ]]; then
    if [[ ! -f $out ]]; then
        echo "root builder failed and did not leave $out (status $status)" >&2
        exit "$status"
    fi
    echo "warning: base root builder returned $status; preserving $out for fsck/tweaks" >&2
fi
[[ -f $out ]] || { echo "root image was not created: $out" >&2; exit 1; }
# Apply the same userspace bring-up changes used by the macOS pipeline.
mkdir -p "$work/root"
mount -t hfsplus -o loop,force "$out" "$work/root"
python3 "$(dirname "$0")/sweet-root-tweaks.py" "$work/root"
sync
umount "$work/root"
fsck.hfsplus -f -y "$out" >/dev/null || echo 'warning: fsck repair reported errors' >&2
if ! fsck.hfsplus -f -n "$out" >/dev/null; then
    echo 'warning: fsck verification reported errors; image was preserved for inspection' >&2
fi
[[ -f $out ]] || { echo "output disappeared unexpectedly: $out" >&2; exit 1; }
echo "Built $out; no phone device was accessed."

