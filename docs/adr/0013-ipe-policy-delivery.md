# ADR-0013: IPE policy: root allowed by its hash, policy generated at build

- **Status**: Proposed
- **Date**: 2026-12-09
- **Deciders**: raphael
- **Related issue**: #76

## Context

IPE (Integrity Policy Enforcement) is a kernel security module. It allows a file to run according to where it comes from (SEC-03). Two IPE properties fit the image:

- `dmverity_signature=TRUE`: the file is on a dm-verity volume whose signature the kernel checked;
- `dmverity_roothash=sha256:<hash>`: the file is on a dm-verity volume with this exact root hash.

Tests ([R&D journal](../rd-journal/2026-12-09-ipe-manual-policy.md)):

- bundles match `dmverity_signature`: `systemd-sysext` gives their signature to the kernel;
- the root does not. mkosi always adds `roothash=` to the UKI command line, and `systemd-veritysetup` then sets up the root from this hash alone, without the signature.

The root hash is only known once the root is built, so a policy holding it cannot be stored in the root. mkosi runs no user script between the root and the ESP, so the policy cannot go into the ESP during the build either.

IPE allows everything while no policy is active.

## Considered options

### Option 1: root allowed by its hash in the policy

- Pros: uses the check already in place (`roothash=` in the signed UKI). The root does not depend on the platform keyring. No change to the command line.
- Cons: one policy per image version, generated after the build, stored outside the root.

### Option 2: root signature given to the kernel

`systemd.verity_root_options=root-hash-signature=base64:<signature>` on the command line.

- Pros: one fixed policy in `/usr`, the same rule for the root and the bundles.
- Cons: the signature is only known after the build, so it needs a signed UKI addon, delivered by sysupdate. The command line is limited to 2048 bytes on x86. On a physical workstation, `db` also holds Microsoft certificates, trusted for the root signature.

## Decision

Option 1. The policy allows:

- the initrd (`boot_verified=TRUE`);
- the root by its hash (`dmverity_roothash`);
- the bundles by their signature (`dmverity_signature=TRUE`).

It covers `EXECUTE`, `KMODULE` (kernel modules) and `FIRMWARE`.

Implementation:

1. **Build**: `mkosi.postoutput` writes the root hash into the policy, signs it with `mkosi.key`, copies it to `/ipe/` on the ESP of the disk image, and updates `SHA256SUMS`.
2. **Boot**: `ipe-policy.service`, before `sysinit.target`, loads `/boot/ipe/CCBDos_<version>.ipe.p7s`, the version being read from `/usr/lib/os-release`.
3. **Updates**: a sysupdate transfer downloads the policy with the UKI.
4. **Failure**: `ipe-policy.service` is required by `boot-complete.target`. If it fails, the version is not marked good, and systemd-boot goes back to the previous one ([ADR-0005](0005-uki-file-mode-boot-counting.md)).
5. **Mode**: audit (`ipe.enforce=0`) until denials are fixed, then enforce. `dev` and `test` stay in audit, since autopkgtest runs scripts from `/tmp`.

## Consequences

- Any binary outside `/usr` and the signed bundles is denied in enforce mode.
- A script given to an interpreter (`sh script.sh`) still runs: IPE only checks executed files.
- Each build produces one more file to publish and download.
- The installer must copy `/ipe/` to the ESP of the installed disk (with work package B).
- Root can switch `enforce` off. An AppArmor rule must deny writes to `/sys/kernel/security/ipe/` (with work package G).
