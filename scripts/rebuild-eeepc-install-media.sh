#!/usr/bin/env bash
# Build both Eee PC installer editions from a prepared Genesis disk and release inputs.
set -euo pipefail

fail() { printf 'rebuild-eeepc-install-media: %s\n' "$*" >&2; exit 1; }
usage() {
    printf 'Usage: %s [--check] GENESIS.raw KERNEL_RELEASE_DIR X11.tar.gz fluxbox.ainpkg WIFI_DIR NEW_OUTPUT_DIR\n' "$0"
}
if [[ ${1:-} == --help ]]; then usage; exit 0; fi
check=false
if [[ ${1:-} == --check ]]; then check=true; shift; fi
[[ $# == 6 ]] || { usage >&2; exit 2; }

project=$(cd -- "$(dirname -- "$0")/.." && pwd)
raw=$(realpath -e -- "$1")
kernels=$(realpath -e -- "$2")
x11=$(realpath -e -- "$3")
fluxbox=$(realpath -e -- "$4")
wifi=$(realpath -e -- "$5")
parent=$(realpath -e -- "$(dirname -- "$6")")
output="$parent/$(basename -- "$6")"
[[ -f "$raw" && -f "$x11" && -f "$fluxbox" && -d "$wifi" && -d "$kernels" ]] ||
    fail 'expected a Genesis RAW, kernel release directory, X11 bundle, Fluxbox package and Wi-Fi directory'
[[ ! -e "$output" && ! -L "$output" ]] || fail 'output directory already exists'
if ! "$check" && [[ $EUID != 0 ]]; then
    exec sudo unshare --mount --propagation private -- "$project/scripts/rebuild-eeepc-install-media.sh" \
        "$raw" "$kernels" "$x11" "$fluxbox" "$wifi" "$output"
fi

if "$check"; then
    work=$(mktemp -d)
else
    work=$(mktemp -d -- "$parent/.eeepc-install.XXXXXX")
fi
mnt="$work/source"
stage="$work/rootfs"
packages="$work/packages"
loop=
cleanup() {
    local status=$?
    trap - EXIT
    if mountpoint -q "$mnt" && ! umount "$mnt"; then
        printf 'Unmount failed, build files at %s\n' "$work" >&2
        exit 1
    fi
    if [[ -n "$loop" ]] && ! losetup --detach "$loop"; then
        printf 'Could not detach %s, build files at %s\n' "$loop" "$work" >&2
        exit 1
    fi
    rm -rf -- "$work"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p -- "$mnt" "$stage" "$packages"/{x11,fluxbox,wifi} "$work/kernel"

release=$(PYTHONPATH="$project/scripts" python3 - "$project" "$kernels" "$x11" "$fluxbox" "$wifi" "$work" <<'PY'
import hashlib
import json
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
import tarfile

from ainow_kernel import archive_name, copy_verified, read_catalog

project, kernels, x11, fluxbox, wifi, work = map(Path, sys.argv[1:])
setup = runpy.run_path(str(project / "scripts/ainow-setup"))
catalog = work / "packages"
entries = read_catalog(kernels / "catalog.json", "x86_64")
eeepc = [entry for entry in entries if re.search(r"-ainow-eeepc-1005p(?:-|$)", entry["release"])]
if len(eeepc) != 1:
    raise SystemExit("Expected exactly one Eee PC 1005P kernel in the release catalog")
entry, = eeepc
release = entry["release"]
archive = work / "kernel.tar.gz"
with (kernels / archive_name(entry)).open("rb") as source:
    copy_verified(entry, source, archive)
for other in entries:
    if other == entry:
        continue
    path = kernels / archive_name(other)
    with path.open("rb") as source:
        checksum = hashlib.file_digest(source, "sha256").hexdigest()
    if path.stat().st_size != other["size"] or checksum != other["sha256"]:
        raise SystemExit(f"Kernel archive does not match the catalog: {path}")
with tarfile.open(archive, "r:gz") as bundle:
    bundle.extractall(work / "kernel", filter="data")
if not (work / f"kernel/boot/vmlinuz-{release}").is_file():
    raise SystemExit(f"Missing boot image for {release}")
if not (work / f"kernel/lib/modules/{release}/modules.dep").is_file():
    raise SystemExit(f"Missing module index for {release}")

with tarfile.open(x11, "r:gz") as bundle:
    bundle.extractall(catalog / "x11", filter="data")
x11_packages = setup["packages"](catalog / "x11", required=True)
if not {"xorg-server", "xinit", "xterm"} <= x11_packages.keys():
    raise SystemExit("The X11 bundle must include xorg-server, xinit and xterm")

fluxbox_target = catalog / "fluxbox/fluxbox.ainpkg"
shutil.copyfile(fluxbox, fluxbox_target)
with fluxbox_target.open("rb") as source:
    checksum = hashlib.file_digest(source, "sha256").hexdigest()
(catalog / "fluxbox/SHA256SUMS").write_text(f"{checksum}  fluxbox.ainpkg\n", encoding="ascii")

wifi_packages = setup["packages"](wifi, required=True)
if not {"libnl", "wpa-supplicant"} <= wifi_packages.keys():
    raise SystemExit("The Wi-Fi directory must contain libnl and wpa-supplicant")
for package in wifi_packages.values():
    shutil.copyfile(package, catalog / "wifi" / package.name)
shutil.copyfile(wifi / "SHA256SUMS", catalog / "wifi/SHA256SUMS")

for name, package in {"fluxbox": fluxbox_target, **wifi_packages, **x11_packages}.items():
    metadata = json.loads(subprocess.check_output(
        [sys.executable, project / "scripts/ainpkg", "inspect", package]))
    expected = {"name": name, "arch": "x86_64", "abi": "glibc-2.44", "cpu": "x86-64-v1"}
    if any(metadata.get(key) != value for key, value in expected.items()):
        raise SystemExit(f"Incompatible Genesis package: {package}")
print(release)
PY
)
printf 'Verified installer inputs for %s\n' "$release"
if "$check"; then exit 0; fi

loop=$(losetup --find --show --read-only --partscan -- "$raw")
[[ "$loop" =~ ^/dev/loop[0-9]+$ &&
   $(losetup --list --noheadings --output BACK-FILE -- "$loop") == "$raw" ]] ||
    fail 'source loop device does not match the Genesis RAW'
[[ $(blkid -s PTTYPE -o value "$loop") == gpt ]] || fail 'Genesis RAW must use GPT'
partition="${loop}p2"
for ((attempt=0; attempt<40; ++attempt)); do
    [[ ! -b "$partition" ]] || break
    sleep 0.1
done
[[ -b "$partition" && $(blockdev --getro "$partition") == 1 &&
   $(blkid -s TYPE -o value "$partition") == ext4 ]] ||
    fail 'expected read-only ext4 on partition 2'
mount -o ro,noload -- "$partition" "$mnt"
test -f "$mnt/etc/passwd"
cp -ax -- "$mnt/." "$stage/"
umount "$mnt"
losetup --detach "$loop"
loop=

for directory in boot etc/udev/rules.d usr/lib/modules; do
    [[ $(realpath -m -- "$stage/$directory") == "$stage/$directory" ]] ||
        fail "unexpected link in the staged rootfs: $directory"
done
mkdir -p -- "$stage/usr/lib/modules" "$stage/etc/udev/rules.d"
rm -rf -- "$stage/usr/lib/modules/$release"
cp -a -- "$work/kernel/lib/modules/$release" "$stage/usr/lib/modules/"
rm -f -- "$stage/boot/initrd.img" "$stage/etc/udev/rules.d/90-genesis-touchpad.rules"
cat > "$stage/etc/udev/rules.d/90-genesis-touchpad.rules" <<'RULE'
ACTION=="add|bind", SUBSYSTEM=="serio", KERNEL=="serio1", DRIVER=="psmouse", ATTR{protocol}=="SynPS/2", RUN+="/bin/sh -c 'printf synaptics-relative > /sys/bus/serio/devices/serio1/protocol'"
RULE

used=$(du -sm -- "$stage" "$packages" | awk '{total += $1} END {print total}')
size=$((used + used / 4 + 512))
AINOW_KERNEL_CATALOG="$kernels/catalog.json" AINOW_KERNEL_ARCHIVES="$kernels" \
    "$project/scripts/build-install-media.sh" eeepc1005p "$stage" \
    "$work/kernel/boot/vmlinuz-$release" "$size" "$output" "$packages"
