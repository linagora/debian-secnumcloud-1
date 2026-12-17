# ADR-0018: Graphical installer with gnome-setup, homed account passed as a credential

- **Status**: Proposed
- **Date**: 2026-12-11
- **Deciders**: Baptiste Sibellas
- **Related issue**: #101, #127

## Context

The USB installer drive ([ADR-0016](0016-usb-installer-uki-profiles.md), [ADR-0017](0017-separate-workstation-installer-uki.md))
runs `systemd-sysinstall` in text mode. OSD-P1-01 asks for a GNOME installer (INS-02): disk, confirmation, partition
scheme ([ADR-0006](0006-repart-scheme-layout.md)), language, keyboard, timezone, account.

`systemd-sysinstall` has a Varlink API (the IPC protocol of systemd) for graphical frontends. The workstation will run
[IPE](https://docs.kernel.org/admin-guide/LSM/ipe.html), which checks native binaries but not the scripts an
interpreter reads. The image is on the drive: the installer needs no network.

## Considered options

| Option | For | Against |
|---|---|---|
| [gnome-setup](https://gitlab.gnome.org/Teams/STF/setup), installer of GNOME OS (Rust, GTK 4) | built for `systemd-sysinstall`, native binary | prototype, not packaged, demo mode forced, GNOME OS paths |
| gnome-initial-setup | packaged in Debian | no installer page, configures the running system |
| Own application in Python | full control | everything to write, scripts not checked by IPE |
| Calamares, os-installer | Calamares is packaged in Debian | no verity A/B installation through `systemd-sysinstall` |

## Decision

A fork of gnome-setup: upstream `main` at commit `96acda0`, the fixes of the `utah` branch of
[hanthor/gnome-setup](https://github.com/hanthor/gnome-setup) and the CCBDos patches.

- The `systemd-homed` account is created at the first boot by `systemd-homed-firstboot`. It asks on the console, or
  uses a `home.create.<user>` credential passed by the installer. The default is left to a later ADR.
- Timezone, locale and keymap are copied to the target by `systemd-sysinstall`.
- The recovery key of `/var` is shown on the console at the first boot: `/var` does not exist during installation.
- No network page. Bundles are enabled after the first boot.

gnome-initial-setup cannot create a homed account with the Debian packages (R&D journal of 2026-12-11, attempt 2a).

## Consequences

- IPE checks the installer like any program of the image.
- Rust dependencies are vendored: the build has no network.
- The fork follows a prototype: upstream changes can require adapting our patches.
- The installer runs in the GDM initial-setup session and needs `gnome-initial-setup`, shipped on the drive only
  ([ADR-0019](0019-installer-bundle-drive-only.md)).
