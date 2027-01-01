# Extensions

An extension adds the tools of one use (development, monitoring...) to the read-only root, without
rebuilding it. An extension is made of one or two images that share its name:

- a system extension (sysext) `<name>`: an image of `/usr`, merged over the `/usr` of the root by
  `systemd-sysext`;
- a configuration extension (confext) `<name>-config`, when the extension has files in `/etc`: an image of
  `/etc`, merged over `/etc` by `systemd-confext`.

Both are merged with a read-only overlay. They are enabled, updated and disabled together.

| Extension | Content |
|---|---|
| `devel` | `curl`, `gdb`, `strace`, `systemd-coredump`; confext `devel-config`, writable `/etc/gdb` |
| `monitoring` | test extension, not for delivered workstations: `prometheus-node-exporter`; confext `monitoring-config`, writable `/etc/default/prometheus-node-exporter` |

The packages of each extension are listed in [Image contents](../getting-started/image-contents.md). To add
an extension: [Create an extension](../development/extensions.md).

## Signature check

Each image is protected by dm-verity (a hash tree checked by the kernel on every read), and its verity root
hash is signed with the key that signs the root. The image policy
(`/usr/lib/systemd/sysext.conf.d/10-os.conf` and `confext.conf.d/10-os.conf`) accepts only an image with a
signed root hash. The signature is checked against the certificate in `/usr/lib/verity.d/`.

## Enable an extension

Each extension is a sysupdate *feature*: an optional set of transfers, disabled by default. Its transfers
download the images from `<update server>/<name>/` with the same signed `SHA256SUMS` check as the root
(see [Updates](updates.md)). The extension is published with the root it was built with
([Build and update servers](../getting-started/update-servers.md)).

Run as root. Debian ships no `updatectl`: use `systemd-sysupdate`.

```sh
/usr/lib/systemd/systemd-sysupdate features              # lists the extensions
/usr/lib/systemd/systemd-sysupdate enable-feature devel
/usr/lib/systemd/systemd-sysupdate update                # downloads the extension, with a newer root if one is published
systemctl reboot
```

`enable-feature` writes `/etc/sysupdate.d/devel.feature.d/50-systemd-sysupdate-enabled.conf` (redirected to
`/var/etc/`). `update` downloads `devel_<version>.raw.zst`, decompresses it into `/var/lib/extensions.d/` and
points the link `/var/lib/extensions/devel.raw` at it. It does the same for `devel-config` in
`/var/lib/confexts.d/` and `/var/lib/confexts/`. The extension is merged at the next boot only:
`systemd-sysupdate-notify-sysext.socket` is masked, so a download never changes `/usr` under running programs.

```sh
systemd-sysext status
systemd-confext status
strace -V
dpkg -l strace       # the dpkg status includes the packages of the merged extensions
```

Once an extension is enabled, every update downloads the new root and the extension together, at the same
version.

## Writable `/etc` entries

`/etc` stays read-only with an extension (see [Read-only /etc](../security/security-design.md#read-only-etc)).
A file that the administrator changes is a link from `/etc` to `/var/etc`, shipped by the confext
([ADR-0014](../adr/0014-bundle-writable-etc-confext.md)). At boot, `systemd-tmpfiles` copies its default
contents to `/var/etc` if it is missing.

```sh
readlink /etc/gdb    # /var/etc/gdb
```

The other files that the packages put in `/etc` are not on the workstation.

## System users

A user or group created by a package of the extension is a userdb record (a JSON user record read by
systemd) in `/usr/lib/userdb/`, in the sysext. `nss-systemd` reads it once the extension is merged
([ADR-0015](../adr/0015-bundle-system-users-userdb.md)).

```sh
getent passwd systemd-coredump
userdbctl user systemd-coredump
```

A group of an extension has only the members it had at build time. To add an account, write a membership
file in `/etc/userdb` (a link to `/var/etc/userdb`):

```sh
echo '{}' > '/etc/userdb/alice:docker.membership'
```

## Disable an extension

```sh
/usr/lib/systemd/systemd-sysupdate disable-feature devel
rm /var/lib/extensions/devel.raw /var/lib/extensions.d/devel_*.raw
rm /var/lib/confexts/devel-config.raw /var/lib/confexts.d/devel-config_*.raw
systemctl reboot
```

The files of the extension in `/var/etc` are kept, as `apt remove` keeps configuration files: they are no
longer linked from `/etc`, and are used again if the extension is enabled again. To remove them:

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

- The image policy applies to images only. A plain directory in `/var/lib/extensions/` has no verity: it is
  merged without any check. Root can add one.
- An A/B update also downloads the enabled bundles at the new version, next to the current ones. The running image
  does not know their size: the free space is not checked, and the update can fill `/var`. The same applies to
  `systemd-sysupdate update` run by root.
- The image policy applies to images only. A plain directory in `/var/lib/extensions/` has no verity: it is
  merged without any check. Root can add one.
- One image refused by the image policy makes the whole merge fail: at boot, no extension is merged until
  the refused image is removed. `systemd-sysext list` shows it.
- `systemd-sysext` does not check that an extension has the version of the root. After a fallback to the
  previous root, `/var/lib/extensions/<name>.raw` still points to the extension of the newer version.
