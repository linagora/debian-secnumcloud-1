# ADR-0019: Graphical installer in a bundle present on the drive only

- **Status**: Superseded by [ADR-0026](0026-graphical-assistant-after-factory-reset.md)
- **Date**: 2026-12-12
- **Deciders**: Baptiste Sibellas
- **Related issue**: #101

## Context

The graphical installer ([ADR-0018](0018-graphical-installer-gnome-setup.md)) needs files that a workstation must not
have: the gnome-setup binary and its libraries, `gnome-initial-setup` (whose GDM session hosts gnome-setup), polkit
rules that let the session user call
`io.systemd.SysInstall` and `io.systemd.CryptEnroll` as root, and units that start it.

[ADR-0017](0017-separate-workstation-installer-uki.md) puts the installer tools of the `usb` option in the root.
`systemd-sysinstall` copies the root of the drive to the target disk, so an installed workstation gets them too.
Polkit rules that allow erasing a disk must not reach a workstation.

A bundle is a system extension (sysext) or configuration extension (confext): a signed dm-verity image merged over
`/usr` or `/etc` at boot ([ADR-0009](0009-bundles-sysext-sysupdate-features.md)). `systemd-sysext` merges the images
found in `/var/lib/extensions/`. On the drive, `/var` is a tmpfs filled by `ccbdos-live-var.service`.

## Considered options

### Option 1: installer in the root, behind the `usb` option

- Pros: no new mechanism.
- Cons: the user, the polkit rules and the binary are on every workstation installed from the drive.

### Option 2: installer bundle built like `devel`

A sysext built by mkosi on `core`, like `devel`.

- Pros: the bundle mechanism of ADR-0009, unchanged.
- Cons: `core` has no GNOME packages, so the bundle holds the whole desktop stack that `gnome-initial-setup`
  depends on (GTK, gnome-shell libraries, mesa). It does not fit in the free space of the drive ESP (about 150 MB).

### Option 3: files of the installer packages taken out of the root into a sysext

The disk image installs gnome-setup and `gnome-initial-setup` as before. At the end of the build, a finalize script
moves their files, and those of the packages only they depend on, out of the root into a tree. `build-installer-image`
turns the tree into a signed sysext and puts it on the drive ESP. The same sysext serves the first boot of the
workstation ([ADR-0020](0020-first-boot-account-gnome-setup.md)), then is removed.

- Pros: the root of the workstation holds none of the installer. The sysext holds only what the root lacks.
- Cons: a project script computes the packages to move from the dpkg database.

## Decision

Option 3, with one sysext `ccbdos-setup`, for the drive and for the first boot of the workstation.

- `split-setup-sysext` (`mkosi.finalize`, profiles `desktop` and `usb`) starts from the packages of
  `mkosi.installer/setup-sysext/packages` (`ccbdos-gnome-setup`, `gnome-initial-setup`). It adds every package that
  only these depend on, except those of `Packages=`. Their `/usr` files and dpkg records
  (`status.d/ccbdos-setup`) go to the sysext; their `/etc` files are deleted, as a sysext only carries `/usr`.
  The build fails if a package left in the root depends on a moved one.
- `build-installer-image` builds the image with `systemd-repart` (squashfs compressed with zstd, verity signed with
  the key of the root) and writes it to `/loader/extensions/ccbdos-setup.sysext.raw` on the drive ESP.
- `systemd-stub` loads it into the initrd (`/.extra/global_sysext/`). `ccbdos-setup-sysext.service`, in the initrd,
  copies it to `/run/extensions/`, as `/.extra` is lost at the switch to the root. `systemd-sysext.service` merges it
  before GDM. `SYSEXT_SCOPE=system` keeps the initrd from merging it into itself.
- The sysext replaces `00-esp.conf` of each installation scheme with a copy that adds
  `CopyFiles=/var/lib/ccbdos/ccbdos-setup.sysext.raw:/loader/extensions/ccbdos-setup.sysext.raw`.
  `ccbdos-live-var.service` writes this copy to the in-memory `/var` of the drive. Run by the `systemd-sysinstall`
  service, repart skips any file under `/run`, `/tmp` or `/var/tmp` (its denylist), and does not trigger the `/boot`
  automount from its own mount namespace.
  `systemd-sysinstall` creates the ESP of the workstation, so the sysext lands there, written by `mcopy` (`mtools`, in
  the sysext).
  `/var` cannot hold it: `systemd-sysinstall` skips its `FactoryReset=yes` partition, created at the first boot.
- At the first boot of the workstation, the same path as on the drive merges it: `systemd-stub`, then
  `ccbdos-setup-sysext.service`, then `systemd-sysext.service`. A drop-in of `ccbdos-firstboot-done.service`, in the
  sysext, deletes it from the ESP once the account exists. The sysext stays merged until the next boot: unmerging it
  would remove gnome-setup while it runs.
- `rd.systemd.sysext=0` on the kernel command line: the initrd fails to merge it into itself, and needs no extension.

## Consequences

- The root of the drive and of an installed workstation has neither gnome-setup, nor `gnome-initial-setup`, nor the
  polkit rules that allow erasing a disk. Without `gnome-initial-setup`, GDM never starts the initial-setup session
  once the sysext is gone.
- On the workstation, the sysext and its polkit rules exist only until the end of the first boot. Its installer rule
  requires `ccbdos.installer` on the kernel command line, which the signed workstation UKI does not have.
- The sysext is loaded by `systemd-stub` and measured into PCR 13, which the TPM2 policy of `/var` does not use.
- After the first boot, a factory reset finds no sysext: the account is then created on the console, or the
  workstation is reinstalled from the drive.
- The sysext is rebuilt with the drive and not published on the update server.
- `split-setup-sysext` keeps the caches built from the whole root (`gschemas.compiled`, `ld.so.cache`, icon caches):
  they list files that only the sysext has.
