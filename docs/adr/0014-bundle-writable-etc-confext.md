# ADR-0014: Writable /etc entries of a bundle, through its confext

- **Status**: Proposed
- **Date**: 2026-12-09
- **Deciders**: Baptiste Sibellas
- **Related issue**: #83

## Context

`/etc` is read-only. Its writable entries are links `/etc/<x> -> /var/etc/<x>`, created at build time
in the signed root (see [Read-only /etc](../security/security-design.md#read-only-etc)). A bundle is a
sysext and ships `/usr` only ([ADR-0009](0009-bundles-sysext-sysupdate-features.md)): an application of
a bundle cannot write its configuration in `/etc`.

## Considered options

### Option 1: links declared in core

- Pros: no new mechanism.
- Cons: core must know every bundle and change with them.

### Option 2: mutable confext

`systemd-confext --mutable=auto` keeps every write to `/etc` in `/var/lib/extensions.mutable/etc`.

- Pros: any application works.
- Cons: the whole `/etc` becomes writable (`passwd`, `sudoers`, `pam.d`).

### Option 3: links shipped by the confext of the bundle

The confext `<bundle>-config` (an image of `/etc`) ships the links. When the bundle is enabled,
`systemd-confext` mounts a read-only overlay on `/etc`: the root `/etc` with the confext on top. The
links appear in `/etc` without anything written to it, and writes go through them to `/var/etc`. The sysext ships the defaults in `/usr/share/factory/var/etc/` and the `C!` lines in
`usr/lib/tmpfiles.d/01-var-etc-<bundle>.conf`.

- Pros: `/etc` stays read-only; the links are signed with the confext; core does not change.
- Cons: two images per bundle, built from the same packages.

## Decision

Option 3: an entry is writable only if a signed image redirects it, as for core. Bundles already have a
confext in the same sysupdate feature.

## Consequences

- The confext holds only the links: the other files of the packages in `/etc` are dropped, as from a
  sysext, so that a bundle never hides a file of the root `/etc`.
- The build fails if a package of a bundle writes to `/etc` without a redirection, adds a system user
  without a userdb record ([ADR-0015](0015-bundle-system-users-userdb.md)), or adds a file to `/etc` that
  is neither redirected nor listed in `etc-drop.conf` (accepted loss, with its reason). A dropped file never breaks a bundle on the workstation without notice.
- `/var/etc/<x>` is owned by root: a service running as another user needs a `z` line in tmpfiles.
- Disabling a bundle keeps its files in `/var/etc`, as `apt remove` keeps configuration files: they are
  no longer linked from `/etc` and are found again if the bundle is enabled again. Removing them is a
  manual step (`rm -r /var/etc/<x>`).
- Files read by a generator (`fstab`, `crypttab`) are not covered. System users: [ADR-0015](0015-bundle-system-users-userdb.md).
