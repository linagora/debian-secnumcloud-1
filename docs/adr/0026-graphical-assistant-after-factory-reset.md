# ADR-0026: gnome-setup on the workstation, installation rights on the drive only

- **Status**: Proposed
- **Date**: 2026-12-24
- **Deciders**: Baptiste Sibellas
- **Related issue**: #149

## Context

gnome-setup is the graphical installer of the drive ([ADR-0018](0018-graphical-installer-gnome-setup.md)) and creates the account at the first boot ([ADR-0020](0020-first-boot-account-gnome-setup.md)).

[ADR-0019](0019-installer-bundle-drive-only.md) kept it out of the root, in a system extension deleted after the first boot. The reason was its polkit rules: they let the session of the assistant erase a disk, which a workstation must not allow.

A factory reset does not bring the extension back. The recovery keys ([ADR-0025](0025-recovery-keys-after-factory-reset.md)) and the account are then asked on the console, in one boot: the user who creates the account also sees the keys.

## Considered options

### Option 1: keep the extension on the ESP of the workstation

- Pros: no change to the root.
- Cons: the extension is not updated with the system. The installation rights stay on the workstation.

### Option 2: gnome-setup in the root, installation rights in the extension of the drive

- Pros: updated with the system. The dangerous part, the polkit rule, never reaches the workstation. No script to split packages.
- Cons: the root holds gnome-setup and `gnome-initial-setup` for its whole life, about 140 MiB, mostly WebKitGTK.

### Option 3: keep the console after a factory reset

- Pros: nothing to write.
- Cons: the user sees the keys. Two different first boots for the same workstation.

## Decision

Option 2.

### Contents

- The `desktop` profile installs gnome-setup and `gnome-initial-setup` in the root, with or without `usb`.
- The extension `ccbdos-setup` holds one file, `20-ccbdos-installer.rules`. It is on the ESP of the drive only and is not copied to the workstation. The initrd loads it only with `ccbdos.installer` on the kernel command line, and the rule checks it again.
- The rule names the account `gnome-initial-setup`, not its group. The polkit rule of the gnome-setup package has no installation right.
- `/usr/bin/pkexec`, a setuid root dependency of `gnome-initial-setup`, is removed from the image.
- The wizard that `gnome-initial-setup` opens at the first login of each account is disabled.

### First boot after a factory reset

Two boots, for two people:

1. The administrator. `ccbdos-recovery-keys-firstboot.service` finds no recovery key and writes `/var/lib/ccbdos/recovery-keys-pending`. gnome-setup reads this marker and shows the keys only. After the confirmation, `ccbdos-recovery-keys-confirm.service` deletes the marker and powers off.
2. The user. Without the marker, gnome-setup asks for the language, the keyboard, the time zone and the account. The network is set from the top bar.

`ccbdos-recovery-keys-show.service` creates the keys as root and writes them to `/run`, in memory. polkit and the unit accept it only while the marker exists, so the user cannot ask for other keys. If the machine stops before the confirmation, the marker stays and the next boot replaces the keys.

If the keys cannot be created, the page only offers to power off: no account is created on a workstation without recovery keys.

`cloudimg` and `baremetal` keep the console screen of ADR-0025.

## Consequences

- A workstation installed from the drive already has its keys: its first boot goes straight to the account.
- A `desktop` raw image has no recovery key: its first boot shows them, then powers off.
- The separation between the two people relies on the instruction of ADR-0025: whoever starts the reset sees the keys.
- WebKitGTK is in the root and must follow its security updates, although gnome-setup does not use it.
- With `/var/lib/ccbdos/firstboot-done`, gnome-setup no longer starts and its polkit rights end.
