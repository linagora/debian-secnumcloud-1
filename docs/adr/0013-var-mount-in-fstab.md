# ADR-0013: /var and /root mounted from the root /etc/fstab

- **Status**: Proposed
- **Date**: 2026-12-10
- **Deciders**: raphael
- **Related issue**: #88

## Context

`/var` holds the writable state, including the `/etc/<x> -> /var/etc/<x>` links of the read-only `/etc`.
It must be mounted in the initrd, before the switch to the real root.
The initrd opens the LUKS2 volume with the TPM2 (`/etc/crypttab` of the initrd), which gives `/dev/mapper/var`.

The mount was declared on the kernel command line of the UKI:
`systemd.mount-extra=/dev/mapper/var:/var:ext4:x-initrd.mount`, plus `systemd.mount-extra=/var/roothome:/root:none:bind`.
A UKI profile is an extra boot menu entry of the same UKI. mkosi appends its `Cmdline=` to the base command
line, it does not replace it. So every profile mounts `/var`.

The USB installer boots profiles that must run without `/var`: the USB drive has no `CCBDos-var` partition and
must not be modified. Tested on 2026-12-10: the boot waits 90 s for `dev-disk-by\x2dpartlabel-CCBDos\x2dvar.device`.

## Considered options

### Option 1: `systemd-gpt-auto-generator`

Discover `/var` by its GPT partition type, as ParticleOS does.

- Pros: no mount to declare.
- Cons: the `var` partition UUID must derive from the machine ID, which is generated at first boot.
  Already set aside in [ADR-0007](0007-factory-reset-initrd-only-boot.md) and [ADR-0011](0011-tpm2-pcr-policy.md).

### Option 2: `/etc/fstab` of the root

An `x-initrd.mount` entry in `/etc/fstab` of the verity root. In the initrd, `initrd-parse-etc.service` reads it
once the root is mounted and mounts `/var` before `initrd-fs.target` (`systemd.special(7)`).

- Pros: same mount, same moment (initrd). The file is in the signed root. `fstab=no` on the command line of a
  profile disables it in the initrd and in the system.
- Cons: the mount is created after the root is mounted, no longer at the start of the initrd.

### Option 3: keep `systemd.mount-extra=` and work around it in the installer profiles

Provide a fake `/dev/mapper/var` (in-memory file system) in the installer profiles.

- Pros: normal boots unchanged.
- Cons: project-specific initrd code, and every new profile has to deal with `/var`.

## Decision

Option 2. `mkosi.images/core/mkosi.extra/etc/fstab` declares `/var` (`x-initrd.mount`, fsck before mount, as
`systemd.mount-extra=` did for a device) and the `/root` bind mount. The kernel command line no longer mounts anything.

## Consequences

- Every target (`cloudimg`, `baremetal`, `desktop`) uses the new mount. Each must still boot with `/var` LUKS2 and TPM2.
- The factory reset target (ADR-0007) never pulls `initrd-parse-etc.service`: `/var` is not planned for mounting
  during the reset, as before.
- The installer profiles add `fstab=no` and `systemd.volatile=state` (`/var` on tmpfs).
