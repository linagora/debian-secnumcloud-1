# Extensions

A bundle adds tools for one use (development, blue team, office...) to the read-only root, without
rebuilding it. Each bundle is a system extension (sysext): a disk image holding a `/usr` tree that
`systemd-sysext` merges over the root `/usr` with an overlay. A bundle that needs configuration in `/etc`
adds a configuration extension (confext) named `<bundle>-config`, merged by `systemd-confext`.

| Bundle | Content |
|---|---|
| `devel` | `curl`, `gdb`, `strace` |

The dependencies of each bundle, and the ones it takes from core, are listed in
[Image contents](../getting-started/image-contents.md).

## How a bundle is built

Each bundle has its directory in `mkosi.images/<bundle>/`. Its `mkosi.conf` includes `extension.conf`,
sets `Format=sysext` (or `confext`) and lists its packages. mkosi installs them on top of `core` and keeps
only the files that `core` does not have (`Overlay=yes`). The image is protected by dm-verity, and its
verity root hash is signed with the same key as the root partition (`mkosi.key`).

The build writes `mkosi.output/<bundle>/`: `<bundle>_<version>.raw.zst`, `SHA256SUMS` and
`SHA256SUMS.gpg`. The bundle has the version of the disk image built with it.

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
`/var/lib/extensions/devel.raw` at it. The bundle is merged at the next boot by `systemd-sysext.service`.
`systemd-sysupdate-notify-sysext.socket` is masked, so a download never changes `/usr` under running
programs.

```sh
systemd-sysext status
strace -V
dpkg -l strace       # the dpkg status includes the packages of the merged bundles
```

Once a bundle is enabled, every update downloads the new root and the bundle together, at the same version.

## Disable a bundle

```sh
/usr/lib/systemd/systemd-sysupdate disable-feature devel
rm /var/lib/extensions/devel.raw /var/lib/extensions.d/devel_*.raw
systemctl reboot
```

## Limits

- One image refused by the image policy makes the whole merge fail: at boot, no bundle is merged until
  it is removed (`systemd-sysext list` shows it).
- `systemd-sysext` does not check that a bundle has the version of the root. After a fallback to the
  previous root, `/var/lib/extensions/<bundle>.raw` still points to the bundle of the newer version.

## Add a bundle

1. Create `mkosi.images/<bundle>/mkosi.conf` with `Include=%D/extension.conf`, `Format=sysext` and the
   packages.
2. A sysext ships `/usr` only. A package that needs a system user or a file in `/etc` to work also needs
   a confext `<bundle>-config`.
3. Build and publish. The transfers of the new bundle are generated: nothing else to declare.
