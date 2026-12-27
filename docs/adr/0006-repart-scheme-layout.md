# ADR-0006: Installer partition scheme layout

- **Status**: Superseded by [ADR-0022](0022-single-partition-scheme.md)
- **Date**: 2026-12-07
- **Deciders**: crocogab
- **Related issue**: #34

## Context

The installer uses `systemd-sysinstall` to write the image (INS-02). By default, it reads `/usr/lib/repart.sysinstall.d/`, falling back to `/usr/lib/repart.d/` if that directory is empty. The `--definitions=` option selects one definitions directory (`systemd-sysinstall(8)`).

We need `standard` and `home séparé` schemes first (INS-03, P1), then multi-disk and LVM (INS-06, INS-07, P3). The GNOME installer (workstream B) will let users choose a scheme, so workstreams B and C need a shared layout.

Constraints:
- `/usr/lib/repart.d/` creates `/var` on first boot (`just vm-create`).
- Root partitions A and B (#31) must stay identical across schemes for A/B updates.
- Issue #40 will decide encryption and key handling.

## Options considered

### Where to put the schemes

Keeping `standard` in `/usr/lib/repart.sysinstall.d/` lets `systemd-sysinstall` use it by default and simplifies #43 tests. Putting every scheme under one parent is more uniform, but requires `--definitions=` every time; otherwise the tool falls back to the first-boot definitions.

For other schemes, the options were:
- `/usr/lib/ccbdos/repart/<scheme>/`: project-owned and alongside systemd definitions in `/usr/lib`.
- `/usr/lib/repart.sysinstall.<scheme>.d/`: nearby, but suggests a systemd convention that does not exist.
- `/usr/share/ccbdos/repart/<scheme>/`: project-owned, but unlike systemd's `/usr/lib` location.

### Sharing partition definitions

Copying shared files into every scheme makes each directory self-contained, but changes must be repeated and copies can drift. Relative symlinks to the standard scheme keep shared definitions in one place; changes then apply to all schemes.

### Encryption

This ADR covers layout only; issue #40 will decide encryption and keys. That keeps the layout work moving while the encryption study (#40, #41) continues. The alternative—deciding `Encrypt=` and initial keys here—would combine two separate decisions and pre-empt that study.

## Decision

- Keep `standard` in `/usr/lib/repart.sysinstall.d/`.
- Put other schemes in `/usr/lib/ccbdos/repart/<scheme>/`, for example `/usr/lib/ccbdos/repart/home-separe/`. The installer selects one with `--definitions=`.
- Each scheme directory must be complete because `systemd-repart` reads only that directory. Use relative symlinks to the standard scheme for shared partitions; keep scheme-specific definitions as regular files. Replace a symlink with a regular file when a scheme needs to diverge.
- Use these file-number prefixes across schemes:

| Prefix | Partition |
|---|---|
| `00` | ESP |
| `10`–`12` | Root A: signature, verity, root |
| `20`–`22` | Root B: signature, verity, root (#31) |
| `40` | `/var` |
| `50` | `/home` |

- Encryption is out of scope. Definitions may include `Encrypt=`, but issue #40 decides which partitions to encrypt and how to manage keys.
- Leave `/usr/lib/repart.d/` unchanged for first boot of the raw image.

## Consequences

- With no options, `systemd-sysinstall` installs `standard`, so #43 can test it before the GNOME interface is ready.
- The installer lists `standard` and the schemes under `/usr/lib/ccbdos/repart/`.
- Update shared partitions once, in `/usr/lib/repart.sysinstall.d/`.
- In #35, implement both schemes and verify that `systemd-repart` follows symlinks and mkosi preserves them in the image.
- `mkosi.conf` ends the kernel command line with `systemd.image_policy=…:=ignore`; #35 must confirm this allows the `home` partition in `home séparé`.
- In #43, check that first-boot definitions in `/usr/lib/repart.d/` find existing partitions without conflicting with them.
