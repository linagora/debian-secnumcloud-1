# ADR-0009: TPM2 policy for /var and /home: PCR 7 and signed PCR 11

- **Status**: Proposed
- **Date**: 2026-12-08
- **Deciders**: crocogab
- **Related issue**: #41

## Context

[ADR-0008](0008-encryption-scope.md) encrypts `/var` and the `/home` partition of the `home-separe` scheme with LUKS2. The TPM2 unlocks them in the initrd, without input. It leaves two points to #41: which PCRs the key is sealed to, and how the initrd opens `/var`.

A PCR (Platform Configuration Register) is a TPM register. Each boot stage extends it with the hash of the next one. The TPM2 releases a sealed key only if the selected PCRs hold the expected values. Otherwise the recovery key is needed.

Constraints:

- An A/B update installs a new UKI and must not block unlocking (KEY-03).
- Rule 6 of the [security design](../security/security-design.md): unlock only if the boot chain was not altered.
- mkosi can sign the expected PCR 11 value of the UKI with `mkosi.key` (`SignExpectedPcr=`), using `systemd-measure` from the tools tree. PCR 11 holds the measured UKI (kernel, initrd, command line) and the boot phases. The `factory-reset` and `emergency` profiles are built without this signature ([Recovery](../administration/recovery.md)).
- PCR 7 holds the Secure Boot state: enabled or not, and the PK, KEK, db and dbx keys of the firmware. An update of the image does not change it.

## Considered options

### Option 1: signed PCR 11 policy only

The key is released for any PCR 11 value signed by `mkosi.key`.

- Pros: one mechanism, already built. A/B updates keep unlocking, since each new UKI brings its signature.
- Cons: with Secure Boot disabled, or other keys enrolled in the firmware, our signed UKI still unlocks `/var`. Rule 6 is only partly met.

### Option 2: PCR 7 and signed PCR 11 policy

The key is released only if PCR 7 matches its value at enrollment, and PCR 11 carries a valid signature.

- Pros: A/B updates keep unlocking (PCR 7 does not change). Disabling Secure Boot or changing its keys blocks the TPM2. Meets rule 6.
- Cons: a firmware or db update can change PCR 7 and ask for the recovery key. Enrolling the production Secure Boot keys requires a new TPM2 enrollment (#42).

### Option 3: add fixed PCRs (0, 2, 4)

- Pros: binds the key to the firmware and the boot loader code.
- Cons: these PCRs change with each firmware or UKI update. Breaks KEY-03.

### How the initrd opens `/var`

- **`systemd-gpt-auto-generator`**: discovers and opens `/var` by itself. [ADR-0007](0007-factory-reset-initrd-only-boot.md) already set it aside: the partition UUID it expects derives from the machine ID, and every boot would mount `/var` differently.
- **`crypttab` in the initrd**: opens the partition by label (`/dev/disk/by-partlabel/CCBDos-var`), and `systemd.mount-extra=` mounts `/dev/mapper/var`. The LUKS2 UUID is unknown at build time, the label is fixed.

## Decision

Option 2: seal `/var` and `/home` to PCR 7 and to the signed PCR 11 policy.

- `Encrypt=tpm2` and `TPM2PCRs=7` in the `repart.d` definitions of `/var` and `/home`. `systemd-repart` adds the signed PCR 11 policy by default, with the public key that `systemd-stub` places in the initrd (`/.extra/tpm2-pcr-public-key.pem`).
- `SignExpectedPcr=yes` in `mkosi.conf`: the build fails instead of producing a UKI without signature. `systemd-measure` is in the `systemd-tpm` package on Debian, added to `ToolsTreePackages=`. With the default (`auto`) and without this package, mkosi built UKIs without any PCR signature.
- The initrd opens `/var` from `/etc/crypttab` (`tpm2-device=auto,x-initrd.attach`). `/var` stays mounted in the initrd, as before.
- The `home-separe` `/home` partition is opened by `systemd-gpt-auto-generator`, which adds `tpm2-device=auto`. The image policy requires it encrypted (`home=encrypted+absent`).

## Consequences

- If the public key is missing, `systemd-repart` seals to PCR 7 only, without error. The enrolled PCRs must be checked after a build (R&D journal of #41).
- The recovery key is added by hand with `systemd-cryptenroll --recovery-key` for now. Generating and showing it at installation is #43, rotation is #42.
- A firmware update, or the enrollment of production Secure Boot keys, needs the recovery key once, then a new TPM2 enrollment. To document in #42.
- Booting a recovery profile (`emergency`, `factory-reset`) never unlocks `/var` with the TPM2: the recovery key is asked.
- A factory reset creates a new `/var` with a new TPM2 slot. The previous recovery key no longer works.
