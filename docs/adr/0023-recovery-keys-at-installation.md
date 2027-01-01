# ADR-0023: TPM2 and recovery keys of /var and /home set at installation

- **Status**: Proposed
- **Date**: 2026-12-23
- **Deciders**: Baptiste Sibellas
- **Related issue**: #139

## Context

`/var` and `/home` are two LUKS2 volumes sealed to the TPM2 ([ADR-0011](0011-tpm2-pcr-policy.md), [ADR-0022](0022-single-partition-scheme.md)). A recovery key opens a volume when the TPM2 refuses. The administrator who installs the workstation must set both, not the person who receives it.

Constraints, checked in the sources of systemd 262:

- `systemd-sysinstall` leaves every partition marked `FactoryReset=yes` to the first boot.
- Adding a recovery key needs a key that already opens the volume. The installer drive cannot use the TPM2 for that: its UKI profiles have no PCR 11 signature (`SignExpectedPcr=no`).
- `systemd-cryptenroll` refuses Varlink clients that are not root. gnome-setup runs as an unprivileged user.

## Considered options

### Option 1: sign the PCR 11 value of the drive profiles

- Pros: the drive opens the volumes with the TPM2.
- Cons: any drive of the project, booted on a workstation, could open its disk. Rejected.

### Option 2: temporary empty password

- Pros: default of `Encrypt=key-file+tpm2`, already handled by gnome-setup.
- Cons: an interrupted installation leaves a volume that opens with an empty password.

### Option 3: temporary random key, in memory

- Pros: an interrupted installation leaves no known key on the disk.
- Cons: one more file to create on the drive at boot.

## Decision

Option 3.

- `ccbdos-live-var.service` writes a random key to `/var/lib/ccbdos/install.key` at each boot of the drive. This `/var` is in memory.
- `40-var.conf` and `50-home.conf` of `repart.sysinstall.d/` have `Encrypt=key-file+tpm2`, `KeyFile=` set to this file, and no `FactoryReset=`: `systemd-sysinstall` creates both volumes.
- `ccbdos-recovery-keys` adds a recovery key to each volume and removes the temporary key. It fails if a volume is not bound to the signed PCR 11 policy, or if it keeps another slot than `tpm2` and `recovery`.
- Text installer: `ccbdos-sysinstall` runs it, shows both keys and waits for a confirmation before the reboot.
- Graphical installer: gnome-setup starts it as root through `ccbdos-recovery-keys@<disk>.service`, allowed by a polkit rule on the drive only. The keys go to `/run/ccbdos/recovery-keys`, in memory, readable by the session user. The recovery key page shows both.
- `repart.d/` is unchanged: a raw image and a factory reset create the volumes at boot, sealed to the TPM2.

## Consequences

- `systemd-cryptenroll-firstboot` asks nothing on an installed workstation: it stops when a recovery key exists.
- The administrator has two keys to store for each workstation.
- If the enrollment fails, the installation is reported as failed.
- An installation interrupted before the enrollment leaves a disk that boots without recovery key, and with a slot whose key is lost. It must be installed again.
- A factory reset creates new volumes without recovery key. The console then offers one for `/var` only.
- The keys are in memory in clear during the installation and are not erased explicitly. A warm reboot keeps the memory powered, so traces can remain after it. The administrator powers the workstation off before handing it over. The installers keep the reboot: reading these traces requires access to the machine just after its installation, while the administrator still has it.
- PCR 7 must be the same on the drive and on the workstation: Secure Boot must be active, with the project keys, during the installation.
