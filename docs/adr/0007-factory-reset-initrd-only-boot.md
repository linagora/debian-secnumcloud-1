# ADR-0006: Factory reset boot stays in the initrd, then reboots

- **Status**: Proposed
- **Date**: 2026-12-07
- **Deciders**: Baptiste Sibellas
- **Related issue**: #52

## Context

The factory reset entry is a UKI profile that adds `systemd.factory_reset=1`: `systemd-repart` in the
initrd deletes and recreates the partitions marked `FactoryReset=yes`, here only `/var`.

The image mounts `/var` in the initrd by partition label (`systemd.mount-extra=...:x-initrd.mount`).
systemd plans the fsck and the mount of `/var` at the start of the boot, and binds them to the
partition device (`BindsTo=`): if the device disappears, systemd cancels them.

Observed on a VM, with the prototype setup:

1. `/var` was already mounted when `systemd-repart` ran: the partition could not be removed, the boot
   ended in emergency mode without `/var`.
2. With `systemd-repart` ordered before the fsck and the mount: `/var` was recreated, but deleting the
   old partition cancelled the planned fsck and mount, and the boot ended in emergency mode.

The prototype (`roddhjav/server`) has the same setup and the same defect.

## Considered options

### Option 1: order `systemd-repart` before the fsck and the mount of `/var`

- Pros: one drop-in line.
- Cons: does not work (observation 2). The jobs are cancelled when the device disappears, ordering cannot
  prevent it.

### Option 2: find `/var` without a mount planned in the initrd

Let `systemd-gpt-auto-generator` discover `/var` in the system instead of `systemd.mount-extra=`.

- Pros: the design systemd expects, nothing is planned on the old device.
- Cons: changes how every boot mounts `/var`, after the `/etc` redirections to `/var/etc` were built on an
  initrd mount (step 07). Auto-discovery of `/var` needs a partition UUID derived from the machine ID. Large
  change for one recovery entry.

### Option 3: the factory reset boot stays in the initrd and reboots

The profile adds `rd.systemd.unit=ccbdos-factory-reset.target`, a target that replaces `initrd.target` for this
boot only: it mounts the root (`initrd-root-fs.target`, which also pulls `systemd-repart.service`), runs the
reset, marks it complete and reboots (`ccbdos-factory-reset-reboot.service`, `SuccessAction=reboot`).

- Pros: `/var` is never planned for mounting during the reset, so nothing is cancelled. Normal boots are
  unchanged. Two small initrd units.
- Cons: one more reboot. A project-specific target to maintain. This boot never reaches
  `boot-complete.target`.

## Decision

Option 3. It fixes the reset without changing how normal boots mount `/var`. If `systemd-repart` fails, the
target fails and opens the initrd emergency shell (`OnFailure=emergency.target`) instead of rebooting in a loop.

Tested on the same VM: `/var` recreated (markers gone, one boot in the journal), root slots A and B
unchanged, the next boot uses the normal entry and is a first boot, the boot after it keeps `/var`.

## Consequences

- A factory reset takes two boots: the reset in the initrd, then a first boot.
- A factory reset right after an A/B update uses one try of the new UKI boot counter: same file, and the reset
  boot never reaches `boot-complete.target`.
- If `/var` is later discovered by `systemd-gpt-auto-generator` (option 2), this target can go.
- The defect exists in the prototype.
