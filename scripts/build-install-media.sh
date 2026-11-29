#!/usr/bin/env bash
# Build a console deployment image and its installer media.
set -euo pipefail
fail() { printf 'build-install-media: %s\n' "$*" >&2; exit 1; }
[[ $# == 5 || $# == 6 ]] ||
    fail "usage: $0 PROFILE SEALED_ROOTFS KERNEL DEPLOY_MIB NEW_OUTPUT_DIRECTORY [OFFLINE_PACKAGES]"
profile=$1
case "$profile" in
    generic32) elf_class=1; elf_machine=3; arch=i686 ;;
    generic64|eeepc1005p) elf_class=2; elf_machine=62; arch=x86_64 ;;
    *) fail 'choose generic32, generic64 or eeepc1005p' ;;
esac
[[ $EUID == 0 ]] || fail 'run as root inside a private mount namespace'
root=$(realpath -e -- "$2")
kernel=$(realpath -e -- "$3")
size=$4
parent=$(realpath -e -- "$(dirname -- "$5")")
output="$parent/$(basename -- "$5")"
project=$(cd "$(dirname -- "$0")/.." && pwd)
[[ "$root" != / && "$parent/" != "$root/"* && ! -e "$output" && ! -L "$output" ]] ||
    fail 'use a prepared rootfs and a new output directory outside it'
[[ "$size" =~ ^[1-9][0-9]{2,6}$ ]] && (( size >= 128 && size <= 1048447 )) ||
    fail 'choose a deployment size between 128 and 1048447 MiB'
[[ -f "$kernel" && -x "$root/usr/bin/python3" && -f "$root/etc/passwd" ]] ||
    fail 'expected a Linux kernel and a staged Genesis rootfs with Python'
if [[ $# == 6 ]]; then
    catalog=$(realpath -e -- "$6")
    [[ -d "$catalog" && "$catalog/" != "$root/"* && "$parent/" != "$catalog/"* ]] ||
        fail 'use a separate directory for the offline packages'
fi
[[ -z ${AINOW_KERNEL_ARCHIVES:-} || -n ${AINOW_KERNEL_CATALOG:-} ]] ||
    fail 'set AINOW_KERNEL_CATALOG when supplying USB kernel archives'

python3 - "$root" "$kernel" "$elf_class" "$elf_machine" "$profile" <<'PY'
import sys
import re
from pathlib import Path

root = Path(sys.argv[1])
shell = (root / "usr/bin/bash").resolve()
if not shell.is_relative_to(root):
    raise SystemExit("The staged shell resolves outside the rootfs")
with shell.open("rb") as stream:
    elf = stream.read(20)
elf_class, machine = map(int, sys.argv[3:5])
if elf[:6] != b"\x7fELF" + bytes((elf_class, 1)) or int.from_bytes(elf[18:20], "little") != machine:
    raise SystemExit("The staged userspace architecture differs from the selected profile")
with open(sys.argv[2], "rb") as stream:
    boot = stream.read(0x238)
    if len(boot) != 0x238 or boot[0x202:0x206] != b"HdrS" or bool(boot[0x236] & 1) != (elf_class == 2):
        raise SystemExit("The kernel architecture differs from the selected profile")
    version_offset = int.from_bytes(boot[0x20e:0x210], "little")
    if not version_offset:
        raise SystemExit("Missing kernel release in the boot header")
    stream.seek(0x200 + version_offset)
    release = re.match(rb"[A-Za-z0-9][A-Za-z0-9._+-]*", stream.read(256))
if not release:
    raise SystemExit("Invalid kernel release in the boot header")
if sys.argv[5] == "eeepc1005p" and not re.search(rb"-ainow-eeepc-1005p(?:-|$)", release[0]):
    raise SystemExit("The Eee PC profile requires a matching Eee PC boot kernel")
modules = (root / "lib/modules" / release[0].decode("ascii")).resolve()
if not modules.is_relative_to(root) or not (modules / "modules.dep").is_file():
    raise SystemExit(f"Stage matching kernel modules first: {modules}")
PY

work=$(mktemp -d "$parent/.genesis-media.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
stage="$work/rootfs"
products="$work/products"
mkdir -- "$stage" "$products"
kernel_media="$work/kernel-media"
archive_mib=0
if [[ -n ${AINOW_KERNEL_CATALOG:-} ]]; then
    ca_file=${AINOW_INSTALLER_CA_FILE:-/etc/ssl/certs/ca-certificates.crt}
    PYTHONPATH="$project/scripts" python3 - "$AINOW_KERNEL_CATALOG" "$arch" \
        "$ca_file" "${AINOW_KERNEL_ARCHIVES:-}" "$kernel_media" <<'PY'
from pathlib import Path
import shutil
import ssl
import sys

from ainow_kernel import archive_name, copy_verified, read_catalog

catalog, arch, ca_file, archives, output = sys.argv[1:]
entries = read_catalog(Path(catalog), arch)
if not entries:
    raise SystemExit(f"Kernel catalog has no {arch} entries")
if not ssl.create_default_context(cafile=ca_file).get_ca_certs():
    raise SystemExit("Installer CA bundle contains no trusted certificates")
output = Path(output)
output.mkdir()
shutil.copyfile(catalog, output / "catalog.json")
shutil.copyfile(ca_file, output / "ca.pem")
if archives:
    destination = output / "archives"
    destination.mkdir()
    for entry in entries:
        name = archive_name(entry)
        with (Path(archives) / name).open("rb") as source:
            copy_verified(entry, source, destination / name)
PY
    if [[ -d "$kernel_media/archives" ]]; then
        archive_mib=$(du -sm -- "$kernel_media/archives" | cut -f1)
    fi
fi
rescue_mib=$((size * 2 + 256))
((rescue_mib + archive_mib < 2097152)) || fail 'installer image exceeds the BIOS image size limit'
cp -ax -- "$root/." "$stage/"
for path in etc/ainow-hardware-profile usr/local/sbin/ainow-setup usr/local/sbin/ainow_hardware.py \
            usr/local/lib/ainow/ainpkg opt/ainow-packages opt/ainow-kernels; do
    [[ $(realpath -m -- "$stage/$path") == "$stage/$path" ]] ||
        fail "unexpected symlink in $path"
done
printf '%s\n' "$profile" > "$stage/etc/ainow-hardware-profile"
install -Dm755 "$project/scripts/ainow-setup" "$stage/usr/local/sbin/ainow-setup"
install -Dm644 "$project/scripts/ainow_hardware.py" "$stage/usr/local/sbin/ainow_hardware.py"
install -Dm755 "$project/scripts/ainpkg" "$stage/usr/local/lib/ainow/ainpkg"
if [[ $# == 6 ]]; then
    [[ ! -e "$stage/opt/ainow-packages" ]] ||
        fail 'the staged root already contains an offline package catalog'
    cp -ax -- "$catalog" "$stage/opt/ainow-packages"
fi
PYTHONPATH="$project/scripts" python3 - "$project" "$stage" "$profile" <<'PY'
from pathlib import Path
import runpy
import sys

project, stage = map(Path, sys.argv[1:3])
setup = runpy.run_path(str(project / "scripts/ainow-setup"))
catalog = stage / "opt/ainow-packages"
profile = sys.argv[3]
if profile == "eeepc1005p":
    for group in ("x11", "fluxbox"):
        setup["packages"](catalog / group, required=True)
if not all((stage / "usr/sbin" / tool).is_file() for tool in ("wpa_cli", "wpa_supplicant")):
    archives = setup["packages"](catalog / "wifi")
    setup["install_packages"](stage, archives.values(), profile, str(project / "scripts/ainpkg"))
PY
if [[ -d "$kernel_media" && -e "$stage/opt/ainow-kernels" ]]; then
    fail 'supply kernel data through AINOW_KERNEL_CATALOG rather than the staged root'
fi

export AINOW_BOOT_PROFILE=console
deploy="$products/$profile-console.img"
rescue="$products/$profile-installer.img"
"$project/scripts/build-bios-image.sh" "$stage" "$kernel" "$size" "$deploy"
digest=$(sha256sum "$deploy" | cut -d ' ' -f 1)
if [[ -x "$stage/usr/sbin/wpa_supplicant" && -x "$stage/usr/sbin/wpa_cli" &&
      -f "$stage/usr/lib/systemd/system/systemd-resolved.service" ]]; then
    ln -sfnT ../run/systemd/resolve/stub-resolv.conf "$stage/etc/resolv.conf"
    systemctl --root "$stage" enable systemd-resolved.service
fi
if [[ -d "$kernel_media" ]]; then
    install -Dm644 "$kernel_media/catalog.json" "$stage/opt/ainow-kernels/catalog.json"
    install -Dm644 "$kernel_media/ca.pem" "$stage/opt/ainow-kernels/ca.pem"
    rescue="$products/$profile-installer-network.img"
fi
"$project/scripts/build-bios-image.sh" "$stage" "$kernel" "$rescue_mib" \
    "$rescue" "$deploy" "$digest"
if [[ -d "$kernel_media/archives" ]]; then
    mv -- "$kernel_media/archives" "$stage/opt/ainow-kernels/archives"
    "$project/scripts/build-bios-image.sh" "$stage" "$kernel" "$((rescue_mib + archive_mib))" \
        "$products/$profile-installer-usb.img" "$deploy" "$digest"
fi
(cd "$products" && sha256sum -- *.img > SHA256SUMS && sha256sum -c SHA256SUMS)
mv -T --no-clobber -- "$products" "$output"
[[ ! -e "$products" ]] || fail 'output directory appeared during the build'
printf 'Images and SHA256SUMS: %s\n' "$output"
