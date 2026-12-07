# ADR-0004: dpkg database reached through symlinks in /var/lib/dpkg

- **Status**: Accepted
- **Date**: 2026-12-07
- **Deciders**: CCBD group
- **Related issue**: #28

## Context

The dpkg database lives on the dm-verity root, in `/usr/lib/sysimage/dpkg` (#18). At boot, `tmpfiles.d/dpkg.conf` creates symlinks from `/var/lib/dpkg` to it, and `dpkg-status.service` rebuilds `/var/lib/dpkg/status` from `status.d/`.

dpkg 1.23 (forky) checks the layout of its database directory in `dpkg --audit`. It inspects each entry without following symlinks, so it reports the 9 symlinks:

```text
pathname 'info' in database directory is not a directory
pathname 'available' in database directory is not a regular file
```

The package checks of `dpkg --audit` report nothing, and `dpkg-query` works. The `dpkg-db` test (TST-01) runs `dpkg --audit` and must decide what to do with these lines.

## Considered options

### Option 1: accept these lines in the test

The test ignores a layout line only for an entry that is a symlink to `/usr/lib/sysimage/dpkg/<same name>`.

- Pros: no change to the image; any other audit problem still fails the test, including a symlink redirected elsewhere.
- Cons: `dpkg --audit` still reports the lines on the workstation; an administrator or a compliance tool must know they are expected.

### Option 2: replace the symlinks with read-only bind mounts

- Pros: dpkg sees real directories and files, `dpkg --audit` is clean; root cannot redirect an entry without unmounting it.
- Cons: changes the boot of every image and the design of #18; 9 mount units or an equivalent to write and test.

### Option 3: drop `dpkg --audit` from the test

- Pros: simplest.
- Cons: the package checks are lost.

## Decision

Option 1. The layout lines are a consequence of the #18 design, not a defect of the installed packages. Option 2 remains open if a compliance check requires a clean `dpkg --audit`.

## Consequences

- `debian/tests/dpkg-db` passes on the current image and fails on any other audit problem.
- The symlinks are on the writable `/var`: root can redirect one, for instance to fake the package inventory. `tmpfiles.d` uses `L`, so a redirected symlink is kept across reboots. The test detects it, since a symlink to another target is not ignored. The security design must state this limit.
- `dpkg --audit` on the workstation prints these 9 lines: to document for administrators.
