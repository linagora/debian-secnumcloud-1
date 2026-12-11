# ADR-0017: Graphical installer in a bundle present on the drive only

- **Status**: Proposed
- **Date**: 2026-12-11
- **Deciders**: Baptiste Sibellas
- **Related issue**: #101

## Context

The graphical installer ([ADR-0016](0016-graphical-installer-gnome-setup.md)) needs files that a workstation must not
have: the gnome-setup binary and its libraries, `gnome-initial-setup` (whose GDM session hosts gnome-setup), polkit
rules that let the session user call
`io.systemd.SysInstall` and `io.systemd.CryptEnroll` as root, and units that start it.

[ADR-0015](0015-separate-workstation-installer-uki.md) puts the installer tools of the `usb` option in the root.
`systemd-sysinstall` copies the root of the drive to the target disk, so an installed workstation gets them too.
Polkit rules that allow erasing a disk must not reach a workstation.

A bundle is a system extension (sysext) or configuration extension (confext): a signed dm-verity image merged over
`/usr` or `/etc` at boot ([ADR-0009](0009-bundles-sysext-sysupdate-features.md)). `systemd-sysext` merges the images
found in `/var/lib/extensions/`. On the drive, `/var` is a tmpfs filled by `ccbdos-live-var.service`.

## Considered options

### Option 1: installer in the root, behind the `usb` option

- Pros: no new mechanism.
- Cons: the user, the polkit rules and the binary are on every workstation installed from the drive.

### Option 2: installer bundle stored on the drive only

An `installer` bundle (sysext, plus a confext if `/etc` files are needed) built like `devel`. `build-installer-image`
writes it to the drive and not to the target. The `install` profile makes `ccbdos-live-var.service` link it into
`/var/lib/extensions/`, then `systemd-sysext` merges it.

- Pros: nothing of the installer reaches the target root. The bundle is signed with the verity key of the root,
  so the image trusts it, and IPE allows its binaries.
- Cons: the bundle must be merged before GDM starts.

## Decision

Option 2. The `installer` bundle holds gnome-setup, `gnome-initial-setup`, the polkit rules and the units. Only the
drive has it. The session user, `gnome-initial-setup`, is a dynamic user that GDM allocates for the initial-setup
session (UID 60578 in the R&D journal of 2026-12-11, attempt 2a): it has no entry in `/etc/passwd`. The `usb` option of the root keeps only what `systemd-sysinstall` needs (`systemd-repart`, `dosfstools`,
`ccbdos-sysinstall`).

## Consequences

- An installed workstation has neither gnome-setup, nor gnome-initial-setup, nor the polkit rules that allow erasing
  a disk. Without `gnome-initial-setup`, GDM never starts the initial-setup session on a workstation.
- `build-installer-image` writes one more file to the drive. Where to store it (ESP or extra partition) depends on the
  ESP size: the ESP holds two UKIs of about 180 MB in 512 MB.
- The bundle is not published on the update server: it is rebuilt with the drive.
- To check: `systemd-sysext` merges the bundle before `gdm.service`, so that GDM finds `gnome-initial-setup`.
