<p align="center"><img src="docs/branding/banner.svg" alt="AI-Now Linux — source-built operating system engineering" width="100%"></p>

<p align="center">
  <strong>Built from Source. Engineered for Intelligence.</strong><br>
  <em>One Core. Multiple Targets. One Engineering Ecosystem.</em>
</p>

<p align="center">
  <img alt="Status: engineering preview" src="https://img.shields.io/badge/status-engineering_preview-C49A63">
  <img alt="Milestone: Genesis v0.1" src="https://img.shields.io/badge/milestone-v0.1_Genesis-166778">
  <img alt="Kernel: Linux 7.1.8" src="https://img.shields.io/badge/kernel-7.1.8--ainow-24465b">
  <img alt="Package manager: ainpkg" src="https://img.shields.io/badge/packages-ainpkg-537f92">
</p>

<p align="center">
  <a href="#current-milestone--v01-genesis">Genesis Status</a> ·
  <a href="docs/packages/ainpkg.md">AINPKG</a> ·
  <a href="docs/deployment/chapter-12.md">Installer</a> ·
  <a href="#target-architecture">Targets</a> ·
  <a href="#engineering-records">Engineering Journal</a>
</p>

---

AI-Now Linux is an internal operating-system engineering platform developed by AI-Now Technology, Inc. It provides a source-built foundation for company workstations, AI infrastructure and embedded systems. It is not intended to compete with general-purpose public Linux distributions.

## Current milestone — v0.1 Genesis

Genesis boots independently in QEMU/KVM and from the internal SATA disk of an ASUS Eee PC 1005PE using its own Linux kernel, GRUB and native userspace. The hardware run confirmed the built-in display, touchpad, WPA2 Wi-Fi association, SSH, Xorg and Fluxbox, MP3 playback through the internal speaker, and a 640 × 480 webcam capture. The original 80 GiB Genesis checkpoint remains an archived, checksum-verified baseline.

| Component | Version |
|---|---|
| Linux | 7.1.8-ainow-genesis |
| GCC | 16.2.0 |
| Binutils | 2.47 |
| Glibc | 2.44 |
| systemd | 261.2 |
| Python | 3.14.7 |
| GRUB | 2.14 |
| Bash | 5.3 |

**Current installer checkpoint.** Baihu built and checksum-verified the Eee PC USB offline installer, the network-download installer and their shared Console deployment image. The installer offers Console or Desktop on recognized Eee PC 1005P/1005PE hardware, with numbered time-zone and Wi-Fi menus. Desktop configures Fluxbox to start after local password login.

An earlier QEMU installer rehearsal verified disk writes and selected a downloaded Generic 64-bit kernel in GRUB. The rebuilt media still need full installation and independent boot acceptance, including automatic Fluxbox login and installer-managed Wi-Fi on the Eee PC. Genesis remains an engineering preview.

[Build the Eee PC images](docs/deployment/chapter-12.md#rebuild-both-eee-pc-installer-images) · [Download the kernel packages](https://github.com/johntsaiainow/ai-now-linux/releases/tag/genesis-kernels-7.1.8)

## Design principles

- Source-first engineering with the option to install compatible binary packages.
- One package installation engine and database for both source and binary workflows.
- Git-managed recipes, patches and hardware configuration; authenticated binary distribution through release assets or an internal repository.
- Hardware-specific kernels and firmware for company-owned devices rather than universal hardware coverage.
- Terminal-native administration with optional graphical environments for engineering and creative work.
- Reproducible build inputs, recorded tests, integrity verification and recoverable checkpoints.

## Target architecture

| Target | Intended role | Status |
|---|---|---|
| Genesis / QEMU | Development and recovery baseline | Independent boot and installer disk-write rehearsal verified |
| ASUS Eee PC 1005P / 1005PE | First physical prototype | Internal-disk boot and hardware bring-up verified on 1005PE |
| Generic i686 / x86-64 | General-purpose kernel profiles | Kernel boot verified in QEMU. Generic i686 still needs a matching deployment userspace. |
| Baihu | Engineering workstation and build host | Host in use; target OS planned |
| Neris-A / Neris-D | Local AI and GPU compute | Planned |
| Raspberry Pi / AION | Embedded devices | Future integration |
| FPGA / Zynq | Industrial and heterogeneous computing | Future integration |

Hardware targets and software profiles are separate. Compatible binaries may be shared; architecture, CPU instruction set and ABI must be validated before deployment.

## Roadmap

| Stage | Deliverable | Status |
|---|---|---|
| Genesis | Native toolchain, userspace, kernel, independent boot | Demonstrated |
| Checkpoint 003 | Full bootable disk archive | Verified contents |
| Package infrastructure | Chapter 11 staged build, install/remove/verify, Git recipes and GitHub asset transfer | Genesis and draft Release round-trip accepted |
| OpenSSH | Managed client and server packages | Genesis loopback and Eee PC LAN access after reboot verified |
| Eee PC | Dedicated kernel, removable-media boot and internal-disk boot | Demonstrated on the 1005PE |
| Deployment | Eee PC offline USB and network installer images | Both built and checksum-verified. Complete installation and independent boot with rebuilt media are pending. |
| Graphics | DRM/KMS, Xorg and Fluxbox | Manual desktop launch verified on the Eee PC. Automatic launch after installation is pending acceptance. |
| AI and embedded | GPU runtime, agents, Yocto/PetaLinux integration | Planned |

[Chapter 11 · ainpkg](docs/packages/ainpkg.md) documents the CLI, format, target-root workflow and test commands. Source builds and compatible binaries share one SQLite package database. The terminal menu remains planned.

## Chapter 12

[Build Eee PC installation images](docs/deployment/chapter-12.md#rebuild-both-eee-pc-installer-images) explains how to make USB and network installer images from a prepared Genesis RAW. [Installer and x86 hardware profiles](docs/deployment/chapter-12.md) also covers the generic i686 and x86-64 targets.

## Engineering records

- [Day 01 — Foundation](docs/journal/2026-11-24.md)
- [Day 02 — Bootstrap](docs/journal/2026-11-25.md)
- [Day 03 — The Birth of Genesis and Chapter 11](docs/journal/2026-11-26.md)
- [Day 04 — Eee PC hardware bring-up](docs/journal/2026-11-27.md)
- [Day 05 — Eee PC installer rebuild](docs/journal/2026-11-28.md)

The project builds on Linux From Scratch (13.1-systemd) and upstream free/open-source software. Individual upstream components retain their respective licenses. Project-specific licensing remains to be finalized. Internal use does not remove applicable license obligations.

Disk images, private keys, credentials and machine-specific backups must not be committed to Git. Engineering records distinguish demonstrated results from planned features and conditional test acceptance.

**AI-Now Technology, Inc.**  
*From Silicon to Intelligence.*
