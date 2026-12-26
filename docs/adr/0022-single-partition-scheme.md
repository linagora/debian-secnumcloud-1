# ADR-0022: One partition scheme, /home on its own partition

- **Status**: Proposed
- **Date**: 2026-12-23
- **Deciders**: Baptiste Sibellas
- **Related issue**: #138
- **Supersedes**: [ADR-0006](0006-repart-scheme-layout.md)
- **Amended by**: [ADR-0023](0023-recovery-keys-at-installation.md) (the installer creates `/var` and `/home`, without `FactoryReset=yes`)

## Context

The installer uses `systemd-sysinstall` to write the image (INS-02). By default, it reads the partition definitions of `/usr/lib/repart.sysinstall.d/`, falling back to `/usr/lib/repart.d/` if that directory is empty. The `--definitions=` option selects another directory (`systemd-sysinstall(8)`).

[ADR-0006](0006-repart-scheme-layout.md) defines two schemes, `standard` (`/home` in `/var`) and `home-separe`, and lets the installer choose. LINAGORA requires `/home` on its own partition, never in `/var` (meeting of 2026-12-17).

Constraints:

- `/usr/lib/repart.d/` creates the missing partitions at first boot, of a raw image (`just vm-create`) and of an installed disk.
- Root partitions A and B (#31) must stay identical on every machine for A/B updates.
- [ADR-0008](0008-encryption-scope.md) decides the encryption, [ADR-0011](0011-tpm2-pcr-policy.md) the TPM2 policy.

## Considered options

### Number of schemes

- **One scheme, with a `/home` partition**: the requirement holds on every machine. One layout to test, no question in the installer.
- **Two schemes, with a choice in the installer**: the administrator can select a layout that breaks the requirement.

### Where to put the definitions

- **`/usr/lib/repart.sysinstall.d/`**: read by `systemd-sysinstall` without option. The definitions are copies of `repart.d/`, to keep identical.
- **`/usr/lib/repart.d/` only**: no copy, `systemd-sysinstall` falls back to it. The installer then cannot differ from the first boot, but the `ccbdos-setup` extension replaces `00-esp.conf` for the installer only ([ADR-0019](0019-installer-bundle-drive-only.md)).

### Factory reset of `/home`

- **Erase `/home` with `/var`** (`FactoryReset=yes`): no user data is left. The `systemd-homed` records and signing key are in `/var`, so a home kept alone could not be opened as is.
- **Keep `/home`**: the data survives, but the machine is not back to the state of the image.

## Decision

- One scheme, the same in `repart.sysinstall.d/` and `repart.d/`. The installer offers no choice.
- `/home` is a partition of GPT type `home`, opened and mounted by `systemd-gpt-auto-generator`. No bind mount of `/var/home`.
- `/var` takes one third of the free space (`Weight=10000`), `/home` two thirds (`Weight=20000`), at least 1 GB each.
- `/var` and `/home` have `FactoryReset=yes`: created at the first boot, erased together by a factory reset.
- File-number prefixes:

| Prefix | Partition |
|---|---|
| `00` | ESP |
| `10` to `12` | Root A: signature, verity, root |
| `20` to `22` | Root B: signature, verity, root |
| `40` | `/var` |
| `50` | `/home` |

## Consequences

- Raw images, VMs and installed workstations have the same partitions.
- A change to `repart.d/` must be made in `repart.sysinstall.d/`. The `repart-schemes` test checks that both give the same partition types.
- `/home` has its own LUKS2 slots, so its own recovery key.
- Multi-disk and LVM (INS-06, INS-07) are not covered.
