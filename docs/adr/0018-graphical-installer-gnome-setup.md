# ADR-0018: Graphical installer with gnome-setup, homed account passed as a credential

- **Status**: Proposed
- **Date**: 2026-12-11
- **Deciders**: Baptiste Sibellas
- **Related issue**: #101
- **Amended by**: [ADR-0022](0022-single-partition-scheme.md) (no choice of partition scheme in the installer), [ADR-0023](0023-recovery-keys-at-installation.md) (recovery keys shown by the installer)

## Context

The USB installer drive ([ADR-0016](0016-usb-installer-uki-profiles.md), [ADR-0017](0017-separate-workstation-installer-uki.md))
runs `systemd-sysinstall` in text mode on the console. OSD-P1-01 asks for a GNOME installer (INS-02). The installer must
offer: disk choice, confirmation before erasing, partition scheme (`standard` or `home-separe`, [ADR-0006](0006-repart-scheme-layout.md)),
language, keyboard, timezone, the recovery key of the encrypted `/var` shown once, a `systemd-homed` account and the network.

`systemd-sysinstall` 262 has a Varlink API, `io.systemd.SysInstall`, meant for graphical frontends. Varlink is the IPC
protocol of systemd: a program sends JSON calls to a socket. `io.systemd.CryptEnroll` makes and enrolls recovery keys
the same way. Debian forky ships systemd 262.2 and GNOME 51.

The workstation will run IPE ([Integrity Policy Enforcement](https://docs.kernel.org/admin-guide/LSM/ipe.html)),
which allows code to execute only from a signed dm-verity volume. IPE checks `execve` and `mmap`: a script read by an
interpreter (`python3 script.py`) is not checked, a native binary is.

The installer needs no network: the image to install is on the drive. Bundles ([ADR-0009](0009-bundles-sysext-sysupdate-features.md))
are downloaded by sysupdate and can be enabled after the first boot.

## Considered options

### Option 1: gnome-setup

[gnome-setup](https://gitlab.gnome.org/Teams/STF/setup) is the installer of GNOME OS (Rust, GTK 4, libadwaita, GPL-3.0).
It calls `io.systemd.SysInstall` and `io.systemd.CryptEnroll`. Its pages: language, keyboard, disk choice, erase
confirmation, install progress, recovery key (shown once, with a QR code, kept in memory only), reboot. It runs in
the GDM initial-setup session, then starts gnome-initial-setup. Bluefin keeps a branch `utah` with fixes:
the upstream `main` forces a demo mode and never installs.

- Pros: built for `systemd-sysinstall`, the frontend that systemd and GNOME promote. Native binary, checked by IPE.
- Cons: prototype, not packaged in Debian or GNOME OS. GNOME OS paths are hard coded (kernel image, partition
  definitions). One dependency comes from a personal git branch. No timezone, network or account page.

### Option 2: gnome-initial-setup for the whole installation

gnome-initial-setup is the first boot assistant of GNOME (C, packaged in Debian). It creates the first account,
configures the network and the timezone.

- Pros: packaged in Debian, maintained with GNOME.
- Cons: no installer page. Pages are compiled in, `vendor.conf` can only hide them: every installer page is a C
  patch to carry. It configures the system it runs on, the live drive and not the target disk. Its maintainer
  stepped down in 2025.

### Option 3: own GTK application in Python

- Pros: short code, every page under our control.
- Cons: everything to write. IPE does not check the Python scripts it runs.

### Option 4: Calamares or os-installer

- Pros: Calamares is used by many distributions and packaged in Debian.
- Cons: Calamares is Qt and partitions the disk itself, without `repart.sysinstall.d/`. os-installer drives shell
  scripts, not Varlink. Neither installs a verity image with A/B slots as `systemd-sysinstall` does.

## Decision

Option 1. The drive runs a fork of gnome-setup, based on the upstream GNOME `main` at commit `96acda0`, with the code
fixes of the `utah` branch of [hanthor/gnome-setup](https://github.com/hanthor/gnome-setup) and the CCBDos patches.
Its pages: language, keyboard, timezone, disk, confirmation, partition scheme, install.

- The `systemd-homed` account is created at the first boot of the workstation by `systemd-homed-firstboot`. Without
  input from the installer, it asks the person who receives the workstation. The installer can instead pass
  `home.create.<user>` (a JSON user record with `storage` `luks` and the hashed password) in the `credentials`
  argument of `io.systemd.SysInstall.Run`; `systemd-homed-firstboot` then creates the account without prompt. Which of
  the two is the default is left to a later ADR.
- Timezone, locale and keymap use the `copyTimezone`, `copyLocale` and `copyKeymap` arguments of `Run`, or
  `firstboot.*` credentials read by `systemd-firstboot`.
- The recovery key of `/var` is shown once by `systemd-cryptenroll-firstboot`, on the console, at the first boot of
  the workstation. `systemd-sysinstall` does not create `/var`: `systemd-repart` creates it and seals it to the TPM2 at
  the first boot (R&D journal of 2026-12-11, attempt 4a-4), so the installer has no volume to enroll a key into.
- Patches of the fork: workstation UKI path (`/EFI/CCBDos-station/`), choice between the two schemes, timezone page,
  no recovery key page.
- The installer has no network page. Bundles are enabled after the first boot.

Creating the account with gnome-initial-setup at the first boot of the workstation was tested with the Debian packages
(R&D journal of 2026-12-11, attempt 2a): Debian builds accountsservice without account creation through
`systemd-homed`, and its `adduser` path fails on the read-only `/etc`.

## Consequences

- The installer is a Rust binary on a signed volume: IPE checks it like any other program of the image.
- The Rust build needs its dependencies vendored (`cargo vendor`): the mkosi build has no network.
- The fork follows a prototype.
- The workstation keeps `systemd-homed-firstboot`: it creates the account from the credential, and still asks on the
  console when an image is written without the installer (`just vm-create`).
- The installer session is the GDM initial-setup session. It needs `gnome-initial-setup`, which is shipped in the
  installer bundle only (ADR-0019). Its user, `gnome-initial-setup`, is a GDM dynamic user, absent from `/etc/passwd`.
- The recovery key is not shown in the graphical installer. Showing it there needs `/var` created by
  `systemd-sysinstall` (definitions without `FactoryReset=` for the installer), TPM2 sealing from the live system, and
  the CryptEnroll socket opened to the session user (Debian ships it with `SocketMode=0644`). To revisit later.
- The GNOME Shell JIT, shared by the installer session and the workstation, is an IPE question of its own, not
  related to this choice.
- Where the installer files live, and why the workstation has gnome-setup without the rights to install a system: [ADR-0026](0026-graphical-assistant-after-factory-reset.md).
