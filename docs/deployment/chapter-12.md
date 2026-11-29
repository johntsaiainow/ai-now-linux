# Chapter 12 · Installer and x86 hardware profiles

Chapter 11 acceptance is the starting point. Chapter 12 first produces a file-based installation rehearsal, then rescue media, and then an independently booting EeePC. The original Genesis image and the existing EeePC installation are preserved throughout the rehearsal.

## Kernel targets

| Target | Initial kernel architecture | Required acceptance |
|---|---|---|
| `eeepc-1005p` | x86-64 candidate | Inventory CPU flags and PCI devices, choose the final architecture, and validate storage, console, input and network on the actual machine |
| `genericx86` | i386 Kbuild target, i686-class 32-bit x86 kernel | Boot a supported 32-bit CPU model with a separately built 32-bit userspace and run the basic tool tests |
| `genericamd64` | x86-64 kernel for AMD and Intel CPUs | Boot a baseline x86-64 test VM and run the basic tool tests with a matching x86-64 userspace |

The shared fragment enables boot storage and serial console support. The EeePC candidate adds the AT keyboard path; NIC, graphics, firmware and CPU tuning depend on the hardware inventory. A 32-bit kernel cannot use the existing 64-bit Genesis root filesystem. Package and rootfs compatibility must be validated for each target.

Use the Linux 7.1.8 source tarball and the checked-in SHA256 in `kernel/linux-7.1.8.sha256`. With the verified source unpacked and the kernel build toolchain available on Baihu:

```bash
scripts/build-kernel-profile.sh eeepc-1005p /path/to/linux-7.1.8 /path/to/new-eeepc-build --config-only
scripts/build-kernel-profile.sh genericx86 /path/to/linux-7.1.8 /path/to/new-x86-build --config-only
scripts/build-kernel-profile.sh genericamd64 /path/to/linux-7.1.8 /path/to/new-amd64-build --config-only
```

Omit `--config-only` and use a new output directory to build `bzImage` and modules. Set `JOBS` to control parallelism. The script uses the upstream defconfig, overlays the checked-in fragments, runs `olddefconfig`, and fails if a requested setting did not resolve. It does not install the kernel on the build host.

All three Linux 7.1.8 candidates compiled through `bzImage modules` and executed a minimal native init in QEMU TCG (`qemu32` for the i686-class profile and `qemu64` for the 64-bit profiles). These checks validate kernel boot and architecture. EeePC Ethernet, Wi-Fi and audio depend on physical PCI and codec identification and separate device tests.

## Build EeePC images from Genesis

### Rebuild both Eee PC installer images

Use a Linux build host with Bash, Python 3.12+, zstd, util-linux, e2fsprogs,
systemd tools, and BIOS GRUB (`grub-pc-bin` on Debian or Ubuntu). Image creation
uses `sudo`, a private mount namespace, and loop devices. Shut down any VM
using the source RAW before building. The RAW must be a prepared Genesis
x86-64 disk with GPT and an ext4 root on partition 2. Use a distribution root
with no personal credentials if the resulting images will be shared.

Prepare these inputs:

| Input | Contents |
| --- | --- |
| `GENESIS.raw` | The prepared Genesis system described above |
| `KERNEL_RELEASE_DIR` | `catalog.json` and every x86-64 kernel archive listed in it, including the Eee PC 1005P archive |
| `X11.tar.gz` | Native Genesis X11 package archive, with `SHA256SUMS` from the [X11 build](../packages/genesis-x11.md) |
| `fluxbox.ainpkg` | Native Genesis [Fluxbox package](../packages/genesis-fluxbox.md) |
| `WIFI_DIR` | `libnl.ainpkg`, `wpa-supplicant.ainpkg`, and their `SHA256SUMS` in that install order. Use the verified package backup or build them from the repository's `scripts/export-genesis-wifi.sh` bundle inside Genesis. |

The published [Genesis kernels release](https://github.com/johntsaiainow/ai-now-linux/releases/tag/genesis-kernels-7.1.8)
contains the catalog and kernel archives. Download them into one directory
and run `sha256sum -c SHA256SUMS` there before passing it to the builder.
The X11, Fluxbox, and Wi-Fi packages must use Genesis's x86-64-v1 and glibc 2.44 ABI.

From the repository root, set the paths once and build. The last argument
must name a new output directory whose parent already exists.

```bash
inputs=(
  /path/to/ai-now-linux.raw
  /path/to/kernel-release
  /path/to/genesis-x11-glibc-2.44-packages.tar.gz
  /path/to/fluxbox.ainpkg
  /path/to/wifi-packages
  "$HOME/genesis-eeepc-images"
)

scripts/rebuild-eeepc-install-media.sh --check "${inputs[@]}"
scripts/rebuild-eeepc-install-media.sh "${inputs[@]}"
(cd "$HOME/genesis-eeepc-images" && sha256sum -c SHA256SUMS)
```

The input check needs no administrator privileges. During the build the source
RAW is mounted read-only, and the builder writes new image files in the output
directory. It stages the matching Eee PC modules, touchpad rule, and offline
packages. The outputs are:

- `eeepc1005p-console.img` — the deployment image used by both installers.
- `eeepc1005p-installer-usb.img` — the offline installer with kernel archives.
- `eeepc1005p-installer-network.img` — the installer with the HTTPS catalog and CA certificates.
- `SHA256SUMS` — checksums for all three images.

Boot the USB image in QEMU with a blank virtual target disk. Verify installation
and reboot from the installed disk alone. On the physical Eee PC, choose
Desktop and check that the account's first local login starts Fluxbox.

### Earlier rescue image workflow

Run on Baihu after shutting down any VM using the Genesis RAW. On Ubuntu, install `grub-pc-bin` for the BIOS modules. The builders check for them before copying the rootfs. Download the verified EeePC candidate kernel bundle. Use a new output directory:

```bash
sudo unshare --mount --propagation private scripts/build-eeepc-rescue.sh \
  /home/john/Projects/ai-now-linux/images/ai-now-linux.raw \
  "$HOME/Downloads/ainow-7.1.8-ainow-eeepc-1005p-kernel.tar.zst" \
  "$HOME/eeepc-media"
```

The wrapper pins the kernel bundle digest, opens Genesis partition 2 through a read-only loop, and mounts ext4 with journal replay disabled. It measures the rootfs, checks workspace capacity, stages the candidate kernel modules and writes a fresh deployment image and a separate rescue image containing that payload. The output directory contains `eeepc-deploy.img`, `eeepc-rescue.img` and `SHA256SUMS`. The source filesystem contents are copied into the new images, so keep them local unless the rootfs has been prepared for distribution. The EeePC physical boot and device support still require hardware acceptance.

## Install from rescue media

`scripts/ainstall` is a Python terminal installer that writes a prepared, offline BIOS/MBR disk image. The initial payload layout is one active Linux partition starting at an aligned offset. A separate rescue USB will carry the installer, the target image and release checksums. This layout keeps the first installer independent of GPT relocation and filesystem resizing. The existing Genesis GPT RAW is not a compatible payload.

The builder creates a BIOS image from a prepared root tree and kernel. Run it on Baihu inside a private mount namespace. The source trees should be sealed snapshots prepared for deployment and rescue, and include the matching kernel modules. The rescue tree must include Python, the disk utilities and an administrator login. Assign sizes after measuring the trees and payload.

```bash
sudo unshare --mount --propagation private scripts/build-bios-image.sh \
  "$deploy_rootfs" "$kernel" "$deploy_mib" "$deploy_image"
sudo unshare --mount --propagation private scripts/build-bios-image.sh \
  "$rescue_rootfs" "$kernel" "$rescue_mib" "$rescue_image" "$deploy_image" "$deploy_sha256"
```

The optional arguments embed `ainstall`, the deployment image, and its SHA256 under `/opt/ainow-install` or `/usr/local/sbin`. The builder only partitions a newly created loop image and refuses existing output files. It generates a fresh ext4 UUID, `fstab` and BIOS GRUB configuration. GRUB searches by filesystem UUID and passes the MBR PARTUUID to the kernel for direct root mount. If the staged tree provides `/boot/initrd.img`, GRUB loads it. The builder, interactive block-device write, and an independent boot from the installed virtual disk passed in QEMU using a BusyBox fixture. The final installed-disk boot used the AI-Now EeePC candidate kernel and mounted ext4 directly, without an initramfs. Building and booting the actual AI-Now rescue and deployment images still requires the prepared Genesis rootfs on Baihu. The target image must contain an already tested bootloader, kernel, root filesystem and consistent boot references. The rescue and target filesystems must have different identifiers. Large destination disks will have unallocated space after the copied layout. Image deployment replaces the disk layout and is not a secure erase.

For file-based rehearsal, run the following with a trusted release digest:

```bash
scripts/ainstall --image ./eeepc-deploy.img --sha256 "$expected_sha256" --output ./test-disk.img
scripts/ainstall --image ./eeepc-deploy.img --sha256 "$expected_sha256" --output ./test-disk.img --apply
```

The first command verifies the input and previews the operation. The second publishes a new, verified destination file. The installer refuses an existing file. Reboot that output image in QEMU before preparing any USB media.

Whole-disk installation uses `--disk` with a `/dev/disk/by-id/` identifier and starts with a write-free preview. The Linux exclusive open rejects a device already claimed by an active mount, swap or a similar kernel user. The installer also checks disk type, sector size, capacity and device identity. Applying to a disk additionally requires `--apply` and typing the exact identifier in the interactive confirmation. It flushes and rereads the written image range to verify its SHA256. There is no automatic resize or rollback after a disk write starts.

Before running the real disk path, boot the rescue USB on the EeePC, verify the target disk model and capacity, and check the readability of any Yocto data that must be kept. After installation, remove the USB and verify that the internal disk boots independently. Capture the boot and package tests in the journal.

## Tests

```bash
python3 -m unittest discover -s tests -v
bash -n scripts/build-kernel-profile.sh
```

Installer tests use small synthetic images and exercise previews, exact copy, input validation, rejection of existing paths and interactive disk confirmation. These tests do not boot a system or access a physical drive.

## Future NetworkManager integration

NetworkManager with `nmtui` is a future option for managing multiple Wi-Fi networks. Its D-Bus integration and `wpa_supplicant` backend need to be packaged and tested against the Genesis ABI. The guided installer currently writes Wi-Fi configuration for `wpa_supplicant` and systemd-networkd. The verified EeePC interfaces are `enp1s0` and `wlp2s0`.

NetworkManager will handle Wi-Fi authentication and DHCP on the EeePC. Disable networkd on this image only after confirming NetworkManager is installed and configured to take over its interfaces. Check resolver integration with the existing Genesis setup. Keep Wi-Fi credentials out of the build inputs and published images.

Acceptance on the physical EeePC: open `nmtui`, activate a test Wi-Fi network, confirm IPv4 via DHCP and DNS resolution, then reach the LAN endpoint on Neris-A. Repeat after reboot on the deployment target. These are pending tasks.

## Console installation media with guided target setup

Build one pair per profile. Use a prepared distribution rootfs with an
administrator login for the installer, matching kernel modules, and the
target's systemd, Python and account tools. Keep personal passwords, SSH
keys, machine identity and Wi-Fi credentials out of the staged rootfs.
The EeePC media should use the hardware-tested framebuffer/UVC kernel and
touchpad udev rule. The 32-bit profile requires a native i686 rootfs.

```bash
sudo unshare --mount --propagation private scripts/build-install-media.sh \
  eeepc1005p "$sealed_rootfs" "$kernel" "$deploy_mib" "$new_output" "$offline_catalog"
```

The profile names are `generic32`, `generic64` and `eeepc1005p`. The builder
produces a console deployment image, a bootable installer image containing
the deployment image, and `SHA256SUMS` for that profile. Both images start
in the local console. Add an optional offline catalog with independently
checksummed directories named `x11`, `fluxbox`, `wifi` and `extras`. Each group
contains its `.ainpkg` files and a `SHA256SUMS` listing them in install order.
Use X11 dependency packages in the `x11` group and the Fluxbox package in the
`fluxbox` group. Optional package selections should include any prerequisites
from the same catalog. Download the upstream sources and build the packages
on Baihu or in a matching Genesis VM ahead of time. The installer reads
the media's catalog. Each package must match the target architecture,
glibc version and CPU baseline.

After booting the installer USB and logging in as its administrator, select
the whole target disk from `/dev/disk/by-id`. Start with the preview, then
repeat the command with `--apply --configure`. The confirmation names the
disk that will be erased.

```bash
cd /opt/ainow-install
read -r digest _ < SHA256SUMS
ls -l /dev/disk/by-id/
read -r -p 'Whole-disk path: ' target_disk
ainstall --image "$PWD/deploy.img" --sha256 "$digest" --disk "$target_disk"
ainstall --image "$PWD/deploy.img" --sha256 "$digest" --disk "$target_disk" \
  --apply --configure
```

With a supported wireless adapter and Wi-Fi tools on the media, the installer
offers a numbered WPA2-Personal network list before kernel selection and disk
confirmation. Pick a detected network, scan again, enter a hidden network,
or keep the current connection. The installer tests association and DHCP.
The selected network configuration is then saved in the installed system.
Place `libnl`, `wpa-supplicant`, and matching dependencies in the optional
`wifi` catalog group to stage them in both the installer and deployment
roots. The base root must provide systemd-networkd and systemd-resolved.

The Eee PC installation media needs both the X11 and Fluxbox package groups.
When the installer identifies an ASUS Eee PC 1005P or 1005PE on matching
media, it uses the bundled kernel and asks for **Console** or **Desktop**
(X11 + Fluxbox), a time zone and a local account. Wi-Fi is selected in the
network step above. Locale defaults to C.UTF-8 and the existing clock is used.
Desktop requires a regular local account. Its password login on the first
local console starts Fluxbox automatically. Console, other TTYs and SSH keep
their normal shell. The desktop account is added to the video and input groups
for the current Xorg build and keeps its regular user privileges.

Unknown hardware uses the full menu, including kernel selection when a catalog
is available. Setup runs with the freshly written target mounted. Select
Console, X11 with xterm, or X11 with Fluxbox when the media carries the required
packages. Configure locale, then select a time zone
by number from the UTC and Los Angeles shortcuts or the region and city
menus. Configure optional manual system date/time, a local user and
password. Special locales require glibc locale sources in the target.
Log in as the designated desktop user on the first local console to start
the selected X11 session automatically.

If setup stops after the image is verified, mount partition 1 of the selected
disk in the installer environment and rerun `ainow-setup --root MOUNTPOINT`.
Unmount that partition after setup finishes.

The builders require the actual staged rootfs and matching kernel artifacts
on the build host. Test a new image with a disposable QEMU disk first,
including the guided setup and a separate boot of the installed disk. Then
verify graphics, Wi-Fi association, DHCP and DNS on the physical EeePC.

## Choose a kernel during installation

The installer boots with its bundled kernel. The kernel selected for the
installed system can come from an HTTPS package server or a GitHub Release.
An x86-64 installer offers x86-64 kernels such as Generic 64-bit and the Eee PC
1005P build. An i686 installer offers the Generic 32-bit kernel and compatible
custom builds. Each architecture requires its matching Genesis userspace.
Use an installer kernel that supports the network hardware you need during
installation.

The release publisher supplies a trusted JSON catalog containing a list of
objects. Each object has a display `name`, `arch` (`x86_64` or `i686`),
exact kernel `release`, HTTPS `url`, compressed byte `size`, and lowercase
`sha256`. Packages are gzip-compressed tar archives. Include `bzImage` or
`boot/vmlinuz-RELEASE`, plus `lib/modules/RELEASE` including `modules.dep`.
If the kernel needs an initramfs, include `boot/initrd-RELEASE.img`. The
new kernel must support the target disk and its ext4 root filesystem.
Publish kernels under distinct release strings so their modules can coexist
with the bundled kernel's modules. The catalog is kept on trusted installer
media. Update it when the kernel release artifacts change.

To build both editions from the same prepared root and boot kernel, place
the published catalog and kernel archives in a directory on the build host:

```bash
sudo unshare --mount --propagation private env \
  AINOW_KERNEL_CATALOG="$release_dir/catalog.json" \
  AINOW_KERNEL_ARCHIVES="$release_dir" \
  scripts/build-install-media.sh eeepc1005p \
  "$sealed_rootfs" "$kernel" "$deploy_mib" "$new_output" "$offline_catalog"
```

The builder emits `eeepc1005p-installer-network.img` and
`eeepc1005p-installer-usb.img`, plus their shared console deployment image.
The network edition includes the catalog and the build host CA bundle
(`/etc/ssl/certs/ca-certificates.crt` by default, configurable through
`AINOW_INSTALLER_CA_FILE`). Omit `AINOW_KERNEL_ARCHIVES` to build only the
network edition. The USB edition carries the matching architecture's
verified archives. If an archive is missing or corrupt, USB installation
stops before writing the disk.

For an ad hoc run, `ainstall --apply --configure` accepts
`--kernel-catalog /path/to/catalog.json`. If that catalog has an adjacent
`archives/` directory, it reads `ainow-RELEASE-kernel.tar.gz` from there.
Otherwise it uses the catalog's HTTPS URLs, either over an existing Ethernet
connection or over Wi-Fi selected in the installer.

Before the disk-write confirmation, choose a download or keep the bundled
kernel. A failed download or checksum check stops before disk writes. The
installer verifies the selected kernel's architecture and release, installs
its modules and creates a new default GRUB entry. The bundled kernel remains
available in GRUB as a fallback. Continue with desktop, package and account
selection after the kernel is installed.
