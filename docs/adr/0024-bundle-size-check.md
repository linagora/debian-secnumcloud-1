# ADR-0024: Refuse a bundle that does not fit in /var, with sizes recorded at build time

- **Status**: Proposed
- **Date**: 2026-12-24
- **Deciders**: Baptiste Sibellas
- **Related issue**: #132

## Context

A desktop user adds a bundle without being root ([ADR-0021](0021-bundle-management-desktop-app.md)). The image of
the bundle is downloaded to `/var`, which also holds the journal and the data of the services. A full `/var` can
prevent services from starting at the next boot.

The check must run before the download and needs the size of the bundle once decompressed. The update server does
not give it: `SHA256SUMS` has no sizes, and the `.raw.zst` files do not record their decompressed size.

## Considered options

### Option 1: fixed free space threshold

- Pros: one comparison, nothing to do at build time.
- Cons: a bundle larger than the threshold passes the check and fills `/var`.

### Option 2: size recorded in the image at build time

- Pros: exact size, protected by the signed root, known without network. The application can display it.
- Cons: the image knows the bundles of its own version only.

### Option 3: size published on the update server

- Pros: also covers the bundles of a newer version.
- Cons: one more file to publish, sign and verify, outside of what `systemd-sysupdate` reads.

### Option 4: go back to the previous root when the boot fails

- Pros: would also react to other boot failures.
- Cons: does not free any space. Both roots (A and B) use the same `/var` and the same bundles. Adding a bundle
  installs no new UKI (the signed boot file), so no boot counter runs and nothing triggers the fallback.

## Decision

Option 2, with a reserve.

- mkosi builds the bundles before the disk image. `finalize-bundle-sizes` decompresses each one and writes its size
  in bytes to `/usr/lib/ccbdos/bundle-sizes/<bundle>`. The confext `<bundle>-config` is counted with its bundle. The
  build fails if a bundle is missing.
- `ccbdos-bundle-enable@.service` runs `check-var-space <bundle>` as `ExecCondition=`, a command that decides whether
  the unit runs. The bundle is refused if the free space of `/var` is below its size plus the reserve. Nothing is
  enabled or downloaded.
- The reserve is 512 MiB, in `/usr/lib/ccbdos/var-reserve`. The smallest `/var` is 1 GiB: a larger reserve would leave
  little room for bundles on it.
- The unit downloads the version of the running image (`update %A`), so the recorded size is the size of the file
  downloaded.
- The application displays the size of each bundle and, after a refusal, the space needed and the space free.

## Consequences

- Adding a bundle from the application leaves at least the reserve free at the time of the check.
- Limit, A/B updates: `systemd-sysupdate update` also downloads the enabled bundles at the new version, and two versions
  of a bundle can be present at once. The running image does not know the size of the new ones, and this download is
  not checked. The sizes of the current version plus the reserve are a usable estimate for such a check, without
  publishing sizes on the server.
- Limit, other writers: the check does not reserve the space. Another program can fill `/var` during the download, and
  user files do too when `/home` is in `/var`.
- Each build decompresses every bundle once more.
