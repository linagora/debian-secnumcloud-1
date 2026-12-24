# Extensions

A bundle adds tools for one use (development, blue team, office...) to the read-only root, without
rebuilding it. Each bundle is a system extension (sysext): a disk image holding a `/usr` tree that
`systemd-sysext` merges over the root `/usr` with an overlay. A bundle that needs configuration in `/etc`
adds a configuration extension (confext) named `<bundle>-config`, merged by `systemd-confext`.

| Bundle | Content |
|---|---|
| `devel` | `curl`, `gdb`, `strace`, `systemd-coredump`; confext `devel-config`, writable `/etc/gdb` |

The dependencies of each bundle, and the ones it takes from core, are listed in
[Image contents](../getting-started/image-contents.md).

## How a bundle is built

Each bundle has its directory in `mkosi.images/<bundle>/`. Its `mkosi.conf` includes `extension.conf`,
sets `Format=sysext` (or `confext`) and lists its packages. mkosi installs them on top of `core` and keeps
only the files that `core` does not have (`Overlay=yes`). The image is protected by dm-verity, and its
verity root hash is signed with the same key as the root partition (`mkosi.key`).

A bundle and its confext install the same packages (`mkosi.images/<bundle>/packages.conf`). mkosi
keeps `/usr` of the sysext and `/etc` of the confext.

The build writes `mkosi.output/<bundle>/`: `<bundle>_<version>.raw.zst`, `SHA256SUMS` and
`SHA256SUMS.gpg`. The bundle has the version of the disk image built with it.

## Writable `/etc` entries

`/etc` stays read-only with a bundle, as without one (see [Read-only /etc](../security/security-design.md#read-only-etc)
and [ADR-0014](../adr/0014-bundle-writable-etc-confext.md)). An entry that an application of the bundle
writes is listed by a `C! /var/etc/<entry>` line in
`mkosi.images/<bundle>/mkosi.extra/usr/lib/tmpfiles.d/01-var-etc-<bundle>.conf`. At build time,
`finalize-extension-etc`:

- copies the entry to `/usr/share/factory/var/etc/<entry>`, in the sysext;
- replaces `/etc/<entry>` by a link to `/var/etc/<entry>`, in the confext;
- keeps only these links in the confext. The other files that the packages put in `/etc` are dropped, as
  from the sysext: merged over `/etc`, they would hide files of the root (`/etc/hosts`, a link to
  `/var/etc/hosts`);
- refuses an entry that core already redirects or ships;
- fails, through `finalize-tmpfiles-etc`, if a package of the bundle creates something in `/etc` without
  a redirection.

The other files that the packages add to `/etc` are lost on the workstation. The build fails rather than
ship a bundle that breaks there:

- a package adds a system user or group (`/etc/passwd`, `/etc/group`) and the bundle has no userdb record
  for it (see [System users](#system-users));
- a package adds a file to `/etc` that core does not have, and the file is neither redirected nor listed in
  `mkosi.images/<bundle>/etc-drop.conf`. The error gives the line to add. A link of
  `update-alternatives` (`/etc/alternatives/<x>`) leaves the command broken. A unit enabled by the
  package scripts (`/etc/systemd/system/*.wants/`) does not start: enable it with a link under
  `usr/lib/systemd/system/` in `mkosi.extra/` of the bundle.

`etc-drop.conf` lists the accepted losses, one path relative to `/etc` per line, with the reason in a
comment. A directory covers its contents.

`systemd-confext` merges the confext over `/etc` with a read-only overlay, so the links appear in `/etc`.
At boot, `systemd-tmpfiles` copies the default contents to `/var/etc/<entry>` if it is missing. The copy is
owned by root: a service running as another user needs a `z /var/etc/<entry>` line that sets the owner.

Before adding an entry, check whether the application can do without it: an option or an environment
variable in a drop-in under `usr/lib/systemd/system/<unit>.d/`, or its state in `StateDirectory=`.

## System users

A package that creates a system user or group writes it to `/etc/passwd` and `/etc/group`, which the
sysext does not keep. The `mkosi.postinst` of the bundle runs `generate-userdb`: for each user or group that
core does not have, it writes a JSON userdb record `/usr/lib/userdb/<name>.user` or `.group`, and a link
named after its UID or GID. The records are in the sysext. `nss-systemd` (`libnss-systemd`, in core) reads
them, so `getent passwd <name>` and the services of the bundle find the user once the bundle is merged
([ADR-0015](../adr/0015-bundle-system-users-userdb.md)).

```sh
getent passwd systemd-coredump
userdbctl user systemd-coredump
```

The UID or GID is the one given at build time, on core alone: two bundles can get the same one. A bundle
whose user owns persistent files sets its ID in `mkosi.postinst` (`mkosi-chroot groupmod --gid <gid> <group>`)
before `generate-userdb`.

A group of a bundle has no members. To add an account, write a membership file in `/etc/userdb`
(a link to `/var/etc/userdb`):

```sh
echo '{}' > '/etc/userdb/alice:docker.membership'
```

## Signature check

`/usr/lib/systemd/sysext.conf.d/10-os.conf` and `confext.conf.d/10-os.conf` set the image policy of the
merge: only an image whose verity root hash is signed is accepted. The signature is checked against the
certificates in `/usr/lib/verity.d/` (`mkosi.crt`). The policy applies to images only: a plain directory
in `/var/lib/extensions/` has no verity and is not checked.

## Enable a bundle

Each bundle is a sysupdate *feature*: an optional set of transfers, disabled by default. The transfers
(`/usr/lib/sysupdate.d/30-<bundle>.transfer` and `<bundle>.feature`) are written at build time by
`finalize-sysupdate`. They download from `<update server>/<bundle>/` and use the same signed
`SHA256SUMS` check as the root (see [Updates](updates.md)).

Debian ships no `updatectl`: use `systemd-sysupdate`.

```sh
/usr/lib/systemd/systemd-sysupdate features              # lists the bundles
/usr/lib/systemd/systemd-sysupdate enable-feature devel  # writes /etc/sysupdate.d/devel.feature.d/
/usr/lib/systemd/systemd-sysupdate update                # downloads the bundle at the running version
systemctl reboot
```

`enable-feature` writes a drop-in under `/etc/sysupdate.d/`, which is redirected to `/var/etc/` and stays
writable. `update` downloads `devel_<version>.raw` into `/var/lib/extensions.d/` and points the link
`/var/lib/extensions/devel.raw` at it, and does the same for `devel-config` in `/var/lib/confexts/`. The
bundle is merged at the next boot by `systemd-sysext.service` and `systemd-confext.service`.
`systemd-sysupdate-notify-sysext.socket` is masked, so a download never changes `/usr` under running
programs.

```sh
systemd-sysext status
systemd-confext status
readlink /etc/gdb    # /var/etc/gdb
strace -V
dpkg -l strace       # the dpkg status includes the packages of the merged bundles
```

Once a bundle is enabled, every update downloads the new root and the bundle together, at the same version.

## Disable a bundle

```sh
/usr/lib/systemd/systemd-sysupdate disable-feature devel
rm /var/lib/extensions/devel.raw /var/lib/extensions.d/devel_*.raw
rm /var/lib/confexts/devel-config.raw /var/lib/confexts.d/devel-config_*.raw
systemctl reboot
```

The files of the bundle in `/var/etc` are kept, as `apt remove` keeps configuration files: they are no
longer linked from `/etc`, and are found again if the bundle is enabled again. To remove them:

```sh
rm -r /var/etc/gdb
```

## Manage bundles from the desktop

On the `desktop` target, the **Bundles** application (`ccbdos-bundles`, in the GNOME application grid) adds and
removes a bundle without a root account ([ADR-0021](../adr/0021-bundle-management-desktop-app.md)). It lists the
bundles of the image with their state: not installed, added (active after restart), active, removed (inactive
after restart). A banner asks for a restart when a change is pending, as the merge happens at boot only.

The application has no privilege. **Add** and **Remove** start the units `ccbdos-bundle-enable@<bundle>.service`
and `ccbdos-bundle-disable@<bundle>.service`, which run the commands of the two sections above. A polkit rule
(`/usr/share/polkit-1/rules.d/10-ccbdos-bundles.rules`) lets a local user with an active session start these
two units only, after typing their own password. The same units work from a terminal:

```sh
systemctl start ccbdos-bundle-enable@devel.service     # asks the password of the user
journalctl -u ccbdos-bundle-enable@devel.service       # output of the operation
```

`enable` downloads the bundle at the version of the running image (`systemd-sysupdate update %A`), so it never
installs a newer root.

`enable` is refused when the free space of `/var` is below the size of the bundle plus a reserve of 512 MiB, kept
for the journal and the services ([ADR-0024](../adr/0024-bundle-size-check.md)). Nothing is enabled or downloaded,
and the application shows the space needed and the space free. The sizes are written in the image at build time:

```sh
cat /usr/lib/ccbdos/bundle-sizes/devel          # bytes, devel and devel-config
/usr/lib/ccbdos/check-var-space devel; echo $?  # 0: fits, 1: refused, 255: error
```

systemd skips a refused unit without marking it as failed, so `systemctl start` returns 0: the reason is in the
journal of the unit.

## Limits

- An A/B update also downloads the enabled bundles at the new version, next to the current ones. The running image
  does not know their size: the free space is not checked, and the update can fill `/var`. The same applies to
  `systemd-sysupdate update` run by root.
- One image refused by the image policy makes the whole merge fail: at boot, no bundle is merged until
  it is removed (`systemd-sysext list` shows it).
- `systemd-sysext` does not check that a bundle has the version of the root. After a fallback to the
  previous root, `/var/lib/extensions/<bundle>.raw` still points to the bundle of the newer version.

## Add a bundle

1. Create `mkosi.images/<bundle>/mkosi.conf` with `Include=%D/extension.conf`, `Format=sysext` and the
   packages.
2. A sysext ships `/usr` only. If a package needs a file in `/etc`, list it in
   `01-var-etc-<bundle>.conf` and add `mkosi.images/<bundle>-config/mkosi.conf` with `Format=confext`
   (copy `devel-config`); move the packages to `packages.conf`, included by both. If a package adds a
   system user or group, add `mkosi.images/<bundle>/mkosi.postinst` that runs `generate-userdb` (copy
   `devel`).
3. Build and publish. The transfers of the new bundle are generated: nothing else to declare.
