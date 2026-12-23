# ADR-0008: Encryption scope: /var, /home and homed homes

- **Status**: Proposed
- **Date**: 2026-12-08
- **Deciders**: crocogab
- **Related issue**: #40
- **Amended by**: [ADR-0022](0022-single-partition-scheme.md) (one scheme: `/home` is always a separate encrypted volume, erased by a factory reset)

## Context

No volume is currently encrypted. Plain ext4 `/var` stores workstation state, including the SSH host key, writable `/etc` (`/var/etc`), journal, machine ID, `/root` and, in the standard scheme, `/home`. Anyone with the disk can read or alter it.

OSD-P1-01 requires:

- full encryption with LUKS2 sealed to the TPM2 (section 1.2);
- a standard scheme with an "encrypted root" and a separate home scheme with a "separate encrypted volume for /home" (section 3.3);
- three key slots per LUKS2 volume: TPM2, recovery key, then FIDO2 as a fallback when the TPM2 refuses (section 3.3, KEY-01, FID-01);
- a workstation that boots without any input (TPM2), and a recovery key that unlocks it when the TPM2 refuses (acceptance criterion 3);
- an A/B update that does not block TPM2 unlocking (KEY-03).

These requirements inform rules 6 and 7 of the [security design](../security/security-design.md): encrypt data at rest, unlock it automatically only with an unchanged boot chain, and open the encrypted home with a YubiKey.

With `--storage=luks`, `systemd-homed` works in GDM (#38) and stores each home as a LUKS2 image in `/var/home`. Without encrypted `/var`, the home contents are protected but its name and size are visible.

[ADR-0006](0006-repart-scheme-layout.md) left encryption and keys to this ADR. Enrolling the keys is issue #41, and rotating them is issue #42.

## Considered options

### What to encrypt

**Option 1: `/var` and homed homes.** TPM2 unlocks LUKS2 `/var`; `systemd-homed` unlocks each LUKS2 home image at login.

- Pros: encrypts all workstation state and hides home names and sizes. `/var` and homes use separate keys.
- Cons: homes are encrypted twice in the standard scheme, with some performance cost.

**Option 2: `/var` only.** Homes are plain directories on encrypted `/var`.

- Pros: one volume and key.
- Cons: homes are accessible after boot, before user login. Breaks rule 7.

**Option 3: the homed homes only.**

- Pros: no partition changes.
- Cons: workstation state remains accessible offline. Breaks rule 6.

### How `/var` is unlocked at boot

**TPM2 plus recovery key.** Boots without input; TPM2 releases the key only when measured boot matches.

- Pros: meets acceptance criterion 3 and the passwordless goal.
- Cons: a thief can reach GDM with `/var` unlocked; accessing it then requires attacking the running system.

**TPM2 and a PIN.**

- Pros: nothing is unlocked without the PIN.
- Cons: requires a PIN at every boot and breaks acceptance criterion 3.

**TPM2 and a FIDO2 key at boot.**

- Pros: nothing is unlocked without the YubiKey.
- Cons: requires the YubiKey at boot and login, removing the home’s separate factor. Breaks acceptance criterion 3.

### Whether to encrypt the root partitions

Root slots A and B, their dm-verity trees and signatures contain only the public image (rule 5): identical across workstations and the update server. dm-verity checks integrity against a project-signed root hash. Default LUKS2 (AES-XTS) does not authenticate data, so adds no integrity.

**Encrypt the root at build time** (`Verity=data` with `Encrypt=` in `repart.d(5)`).

- Pros: follows section 3.3.
- Cons: the workstation TPM2 is unknown at build time, so the public image would ship with a shared key file. This protects nothing.

**Encrypt the root at installation time** (`CopyBlocks=auto` with `Encrypt=tpm2`).

- Pros: a unique key per workstation.
- Cons: `sysupdate.d(5)` does not support encrypted targets. A `Type=partition` update would overwrite the inactive slot’s LUKS2 header with the plain image, breaking A/B updates and KEY-03. This conclusion is based on the manual and has not been VM-tested.

**Do not encrypt the root.**

- Pros: preserves A/B updates and avoids another initrd unlock.
- Cons: deviates from section 3.3. The installed image version is already visible in ESP UKI names (`%i_%v_%a`) and root GPT labels (`%M_%A`).

## Decision

Encrypt all workstation-specific data. Leave the public image unencrypted; Secure Boot and dm-verity protect it.

| Volume | Encrypted | Created by | Key slots | Unlocked | Why |
|---|---|---|---|---|---|
| ESP | No | Build | None | Read by the firmware | The firmware cannot read an encrypted ESP. It holds only signed, public files, checked by Secure Boot |
| Root A and B, verity, signature | No | Build, then `systemd-sysupdate` | None | Checked by dm-verity | Public image without secret, integrity already checked by dm-verity. `systemd-sysupdate` cannot write to an encrypted slot |
| `/var` | LUKS2 | `systemd-repart` (`Encrypt=`) | TPM2, recovery key; FIDO2 later (FID-01) | In the initrd, by the TPM2, without input | Holds the machine state (SSH host key, `/var/etc`, journal). Boot without input (acceptance criterion 3) |
| `/home` (separate-home scheme) | LUKS2 | `systemd-repart` (`Encrypt=`) | Same as `/var` | In the initrd, by the TPM2, without input | Section 3.3 asks for a separate encrypted volume. Hides the name and size of the home images |
| Home of each account | LUKS2 image (`homectl --storage=luks`) | `systemd-homed` | User credentials: password, then FIDO2 (FID-02) | At login, by `systemd-homed` | User data under a key separate from the machine: closed until the user logs in (rule 7) |

- Generate and show the recovery key once at installation; keep it off the workstation (section 3.3). #41 and #42 will define generation, display and rotation.
- #41 will choose the PCRs for TPM2 sealing, ensuring A/B updates do not prevent unlocking (KEY-03).
- Root remains unencrypted, a documented deviation from section 3.3 to present at the weekly meeting.

## Consequences

- #41 will add `Encrypt=` to `40-var.conf` (first boot and `repart.sysinstall.d`) and `50-home.conf`, then enroll TPM2 and recovery keys.
- Initrd mounts `/var` via `systemd.mount-extra=PARTLABEL=...` in `mkosi.conf`. Point it to the unlocked `/dev/mapper/...` device, or use `systemd-gpt-auto-generator` if it can unlock encrypted `/var` (check in #41).
- `FactoryReset=yes` recreates `/var` with a new volume key, invalidating the old recovery key. A new key must be shown and stored.
- A thief can boot to GDM with `/var` unlocked, but homes remain closed. This residual risk is recorded in the security design.
- Homes are encrypted twice when their LUKS images sit inside encrypted `/var` or `/home`. Measure performance on hardware (INS-05).
- Revisit this decision if `systemd-sysupdate` adds encrypted-target support.
