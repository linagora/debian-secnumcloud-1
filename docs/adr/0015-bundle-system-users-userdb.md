# ADR-0015: System users of a bundle as userdb records

- **Status**: Proposed
- **Date**: 2026-12-10
- **Deciders**: Baptiste Sibellas
- **Related issue**: #90

## Context

Some packages create a system user or group (`systemd-coredump`, `docker.io`). In a bundle, it is written to
`/etc/passwd` and `/etc/group`, which a sysext does not ship
([ADR-0009](0009-bundles-sysext-sysupdate-features.md)) and which are read-only on the workstation.
A userdb record is a JSON file describing a user or a group; `nss-systemd` reads those of `/usr/lib/userdb/`
like lines of `/etc/passwd` ([nss-systemd(8)](https://www.freedesktop.org/software/systemd/man/latest/nss-systemd.html)).

## Considered options

### Option 1: users of the bundles shipped by core

- Pros: no new mechanism.
- Cons: core changes with every bundle.

### Option 2: writable /etc/passwd and /etc/group

- Pros: packages work unchanged.
- Cons: the user database leaves the signed image.

### Option 3: userdb records in the sysext

`generate-userdb` writes `/usr/lib/userdb/<name>.user` or `.group` for each user or group that the bundle
adds to core. Method of the reference prototype.

- Pros: records signed with the sysext; `/etc` stays read-only.
- Cons: the UID or GID is given at build time, on core alone.

## Decision

Option 3. Core installs `libnss-systemd` and `systemd-userdbd`.

## Consequences

- The build fails if a user or group of a bundle has no record.
- Two bundles, or a bundle and a target, can get the same ID: a bundle sets it in its `mkosi.postinst`
  (`groupmod --gid`) when needed.
- A group of a bundle has no members; an administrator adds one with a membership file in `/etc/userdb`.
