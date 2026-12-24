# ADR-0025: Recovery keys shown at the first boot after a factory reset

- **Status**: Proposed
- **Date**: 2026-12-24
- **Deciders**: Baptiste Sibellas
- **Related issue**: #142

## Context

A factory reset erases `/var` and `/home` and creates them again, sealed to the TPM2
([ADR-0007](0007-factory-reset-initrd-only-boot.md)). The recovery keys given at the installation
([ADR-0023](0023-recovery-keys-at-installation.md)) no longer open anything. `systemd-cryptenroll-firstboot` offers a new
one for `/var` only: if the TPM2 refuses to open `/home`, its files are lost.

The boot menu offers the reset to anyone at the machine, without password or confirmation.

## Considered options

### Option 1: show both keys on the console at the next boot

- Pros: no workstation without recovery key. Reuses the scripts of the installer.
- Cons: the person who does the reset sees the keys, whoever they are.

### Option 2: remove the factory reset entry, install again from the USB drive

- Pros: the keys are given to the administrator, as at the installation. Almost no code.
- Cons: every reset needs the drive.

### Option 3: the administrator adds the keys later, with a command

- Pros: the user of the workstation sees no key.
- Cons: a forgotten command leaves the volumes without recovery key.

## Decision

Option 1.

- `ccbdos-recovery-keys-firstboot.service` runs at the first boot, after `systemd-firstboot` and before the account
  is created. If a volume has no recovery key, it adds one to `/var` and to `/home`, shows both on the console and waits
  for `yes`. The keys are never written to the journal or to a file.
- It runs in the system, not in the initrd: `/home` is not open there. `systemd-cryptenroll-firstboot` is masked in the
  initrd.
- `/var/lib/ccbdos/recovery-keys-pending` exists until the confirmation. If the machine stops before, the next boot
  replaces the keys and shows the new ones.
- A workstation installed from the drive already has its keys: nothing is shown.
- The factory reset entry has `rd.luks=no`. Without it, the initrd asks for the recovery key of the old `/var` and
  keeps the partition busy: `systemd-repart` fails to create the new one.

### Who does the reset

Anyone at the machine can start a factory reset. The instruction is that **the administrator does it** and stores the
new keys. Nothing in the image enforces it.

To be decided later: whether to restrict the factory reset to the administrator, and how. One lead is an access given
to the administrator at the installation.

### Desktop

The `desktop` target shows the keys in gnome-setup, not on the console
([ADR-0026](0026-graphical-assistant-after-factory-reset.md)).

## Consequences

- The keys shown open volumes that have just been created: they give no access to the erased data.
- A user who does the reset can keep the keys, or not hand them over. The administrator can replace them
  ([Key management](../administration/keys.md#replace-the-recovery-key)).
- A raw image asks the same at its first boot, on the console. A headless machine waits there, as it does for
  `systemd-firstboot`. `just vm-create no-firstboot` and the test image skip it.
- If the TPM2 cannot open a volume, the console reports it and the boot continues without new keys. The next boot
  tries again.
