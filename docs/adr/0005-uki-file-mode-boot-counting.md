# ADR-0003: UKI file mode on the ESP: 0644, for boot counting

- **Status**: Accepted
- **Date**: 2026-12-07
- **Deciders**: Baptiste Sibellas
- **Related issue**: #37

## Context

An A/B update writes a new UKI (unified kernel image: kernel, initrd and command line in one signed EFI file)
to the ESP (EFI system partition, FAT) through `20-uki.transfer`. The UKI is named with a boot counter:
`CCBDos_<version>+3-0.efi` means 3 tries left, 0 done.

Boot counting works in two steps:

1. at each boot, systemd-boot renames the entry it starts (`+3-0` to `+2-1`) and sets the EFI variable
   `LoaderBootCountPath`;
2. once `boot-complete.target` is reached, `systemd-bless-boot.service` removes the counter
   (`CCBDos_<version>.efi`).

After 3 failed boots, systemd-boot starts the previous UKI. This is the automatic rollback of the A/B scheme.

The transfer set `Mode=0444`, as in the prototype. FAT has no Unix permissions: the Linux `vfat` driver
maps a file without any write bit to the FAT read-only attribute. The firmware FAT driver refuses to open
such a file for writing, so systemd-boot cannot rename it.

Observed on a `cloudimg,dev` VM (systemd-boot 262.2-1, OVMF), after an update from `26.1207.115258` to
`26.1207.120125` and a reboot:

- `/boot/EFI/Linux/CCBDos_26.1207.120125+3-0.efi` was `-r--------` and kept its name;
- `LoaderBootCountPath` was absent, `systemd-bless-boot.service` stayed `inactive (dead)`.

After `chmod u+w` on that file and a reboot, `LoaderBootCountPath` was set, `systemd-bless-boot` logged
`Marked boot as 'good'. (Boot attempt counter is at 1.)` and the file became `CCBDos_26.1207.120125.efi`.

## Considered options

### Option 1: keep `Mode=0444`

- Pros: same as the prototype.
- Cons: boot counting never happens. A UKI that fails to boot is retried forever, there is no automatic
  rollback.

### Option 2: `Mode=0644`

- Pros: systemd-boot can rename the file, boot counting and automatic rollback work.
- Cons: none found. The mode does not protect the UKI: the ESP is writable by root anyway, and the UKI
  integrity comes from its Secure Boot signature, checked by the firmware at every boot.

### Option 3: no boot counter (`TriesLeft=` removed)

- Pros: no rename needed.
- Cons: no automatic rollback after a failed update.

## Decision

`Mode=0644` in `20-uki.transfer`. Boot counting is what makes a failed update roll back on its own, and the
read-only mode brings no security: the UKI is protected by its signature, not by its file mode.

## Consequences

- An updated UKI loses its counter after its first good boot, without manual action.
- The same defect is in the prototype (`roddhjav/server`, `20-uki.transfer`).
