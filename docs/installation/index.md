# Installation

The system is installed from a USB drive that holds the `desktop` or `baremetal` image. The drive boots the same signed root as the installed workstation. `systemd-sysinstall` copies this root to the internal disk, then installs the boot loader and the UKI (unified kernel image: kernel, initrd and command line in one signed file). The drive has its own UKI, with the installer entries; the workstation gets a UKI without them. The design is described in [ADR-0016](../adr/0016-usb-installer-uki-profiles.md) and [ADR-0017](../adr/0017-separate-workstation-installer-uki.md).

## Requirements

- x86_64 machine with UEFI Secure Boot and a TPM 2.0.
- Firmware in setup mode, or already holding the project keys: on first boot, systemd-boot enrolls the keys found on the ESP, as in the [VM](../getting-started/vm.md#firmware-in-setup-mode).
- A USB drive of at least 8 GB. All its content is erased.

## Write the drive

Build the target with the `usb` option, then write it to the whole drive (not a partition):

```sh
just build desktop,usb
lsblk
just burn /dev/sdX
```

The `usb` option writes `mkosi.output/CCBDos_<version>_x86-64.usb.raw.zst`, the drive image. Its ESP holds the drive UKI in `/EFI/Linux/` and the workstation UKI in `/EFI/CCBDos-station/`. `just burn` decompresses it, checks that the device is a disk with nothing mounted, asks for confirmation, then writes it with `systemd-repart --copy-from=`, the command of `mkosi burn`. The GPT of the image is adjusted to the size of the drive.

A release has a drive only when built with `just release <target> usb`.

The drive is never modified when it boots, so it can install several workstations.

## Boot menu

The drive shows the systemd-boot menu for 10 s. Besides the usual entries ([Recovery](../administration/recovery.md)), it has the installer entries, each one a UKI profile of the drive UKI only:

| Entry | Profile | Result |
|---|---|---|
| `Install CCBDos` | `install` | Starts `systemd-sysinstall` on the console |
| `Install CCBDos (graphical)` | `install-gui` | Starts GDM and the gnome-setup installer (`desktop` only) |
| `Live System` | `live` | Root shell without password on the console, `ccbdos-sysinstall` run by hand |

These entries ignore `/etc/fstab` and the crypttab of the initrd, keep `/var` in memory and mask `systemd-repart`: nothing is written to the drive.

## Install

### Graphical installer

On a `desktop` drive, choose `Install CCBDos (graphical)`. GDM opens the `gnome-initial-setup` session, where gnome-setup asks for the language, the keyboard, the timezone and the target disk, then confirms before erasing it. It calls `systemd-sysinstall` through its Varlink API with the [partition definitions](partition-schemes.md) of `repart.sysinstall.d/` and the workstation UKI of the drive ESP ([ADR-0018](../adr/0018-graphical-installer-gnome-setup.md)). The disk page lists only the disks large enough for these partitions. The language, keyboard and timezone are set on the live system (`localed`, `timedated`), then copied to the workstation by `systemd-sysinstall` as `firstboot.*` credentials. The homed account comes at the first boot.

Once the system is copied, gnome-setup shows two recovery keys, one for `/var` and one for `/home` ([ADR-0023](../adr/0023-recovery-keys-at-installation.md)). They are shown only once: save them outside the workstation, then confirm.

The last page asks to remove the USB drive. `Restart` stays disabled while the disk that holds the running root is present in `/sys/block/`, so the computer cannot restart on the drive. The page finds that disk when it is built, from the dm-verity device of `/` and its underlying partition. In a VM, `just vm-usb-eject` removes the drive (see [Text installer](#text-installer)).

Once the drive is removed, the running root is gone: every program start fails with `Input/output error`, and the user managers can no longer load `exit.target`. A clean stop of the session is not possible, so the drive profiles (`live`, `install`, `install-gui`) pull `ccbdos-live-shutdown.service` in the initrd. It copies a drop-in into `/run/systemd/system/user@.service.d/` that sets `TimeoutStopSec=5s`, and the restart takes a few seconds instead of the 120 s of `user@.service`. The installed workstation never runs this unit.

gnome-setup is a fork kept in the `gnome-setup-ccbdos-v2` branch of this repository. It is shipped as the Debian package `ccbdos-gnome-setup`, published on the project server. The image build does not compile it: `mkosi.installer/gnome-setup/mkosi.prepare` downloads the package pinned by its `deb=` and `sha256=` lines, checks the checksum and installs it with `dpkg`. Each branch carries its own pin, so it always builds the same gnome-setup.

### Publish a new gnome-setup

On the publishing workstation, which holds the `ccbdos-release` SSH key. The package is built in a clone of the fork branch, the publication runs in this repository:

```sh
just deb                                                    # in the gnome-setup-ccbdos-v2 branch
just gnome-setup-publish <fork>/ccbdos/out/ccbdos-gnome-setup_<version>_amd64.deb
```

`just deb` builds the package of the current commit of the fork in a Debian forky container (`ccbdos/Dockerfile`, `ccbdos/build-deb` of the fork): it takes the committed tree (`git archive HEAD`), runs `cargo vendor --locked`, compiles offline and computes the dependencies with `dpkg-shlibdeps`. The version is the one of `Cargo.toml`, then the date and the commit of the fork, for example `0.1.0+git20261211.bc682f0`. `just gnome-setup-publish` sends it to `images/packages/gnome-setup/`, checks that the served file is the local one, and prints the two lines to put in `mkosi.prepare`. A published package is never replaced: older branches must still find theirs. Then change the pin in a PR.

### Text installer

Choose `Install CCBDos`. `systemd-sysinstall` asks for the target disk, whether to erase it, then installs the system ([Partitions](partition-schemes.md)) and shows the recovery keys of `/var` and `/home`. Save them, remove the drive, then type `yes`: the machine reboots.

`ccbdos-sysinstall` runs `systemd-sysinstall` with `--kernel=` set to the workstation UKI of the drive ESP. It takes the same options, except `--reboot=yes`: the reboot would hide the recovery keys. Without it, `systemd-sysinstall` installs the running UKI, the one of the drive.

From `Live System`, the same installation:

```sh
lsblk
KERNEL_INSTALL_CONF_ROOT=/boot ccbdos-sysinstall --erase=yes --variables=yes --reboot=no /dev/<disk>
```

`KERNEL_INSTALL_CONF_ROOT=/boot` is required by hand. `bootctl install` writes its entry token (the name of the boot entry directory, `CCBDos`) to `/etc/kernel/` of the target root, which is read-only. The variable sends it to the ESP of the target, mounted on `/boot`. The `install` profile sets it for its service; a login shell does not get it. The workaround can go with systemd 263, which accepts the `/etc/kernel/entry-token` shipped in the image.

The installation ends with `Installation succeeded` and an EFI boot entry `Linux Boot Manager`.

## Before handing over the workstation

Power the workstation off completely (no restart, no suspend) and wait one minute. The recovery keys were in memory during the installation, and a restart does not necessarily erase it ([ADR-0023](../adr/0023-recovery-keys-at-installation.md)).

## First boot

Without the drive, the machine boots the internal disk. `/var` and `/home` already exist and open with the TPM2. The first boot does the rest:

1. `systemd-repart` in the initrd creates root B;
2. `systemd-firstboot` takes the locale, keymap and timezone from the `firstboot.*` credentials written by the installer;
3. GDM opens the `gnome-initial-setup` session, where gnome-setup asks for the language, the keyboard, the timezone and the account ([ADR-0020](../adr/0020-first-boot-account-gnome-setup.md)).

The account is a `systemd-homed` account: its home is a LUKS2 image in `/home`, unlocked by the password. homed refuses a password that fails its quality checks (libpwquality, 8 characters at least) and the page shows the reason. The `Security Key` switch also enrolls a FIDO2 key (`homectl create --fido2-device=auto`); touch the key when it blinks. The last page writes `/var/lib/ccbdos/firstboot-done` and closes the session, then GDM shows the login screen. The next boots go straight to the login screen.

gnome-setup is not in the root. It comes with the system extension `ccbdos-setup` of the drive, which the installer copies to the ESP of the workstation (`/loader/extensions/`) ([ADR-0019](../adr/0019-installer-bundle-drive-only.md)). The last page deletes it: from the next boot, the workstation has neither gnome-setup nor `gnome-initial-setup`. A workstation without this extension (a `desktop` image without the `usb` option) asks for the account on the console (`systemd-homed-firstboot`).

The boot menu is hidden. Press Space during the boot to show it. It has no `Live System` or `Install CCBDos` entry.

Check, as root:

```sh
for m in /var /root /home; do findmnt "$m"; done
lsblk -o NAME,SIZE,PARTLABEL,MOUNTPOINTS /dev/<disk>
systemctl --failed
```

`/var` and `/home` are on two `/dev/mapper/` devices. The disk holds the ESP, root A and B with their verity and signature partitions, `CCBDos-var` and `CCBDos-home`.

Check the keys, as root. Each volume has two slots, `tpm2` and `recovery`:

```sh
for v in var home; do systemd-cryptenroll /dev/disk/by-partlabel/CCBDos-$v; done
```

Check the account, as root:

```sh
homectl inspect <user>          # Storage: luks; with a security key, a FIDO2 token is listed
ls -l /var/lib/ccbdos/firstboot-done
```

## Test in a VM

`just vm-usb` writes the drive image of the last `usb` build to an 8 GB file the same way and creates the VM `os-ccbdos-usb`: the file is a removable USB disk (first in the boot order), with a blank 16 GB disk `/dev/vda`. Secure Boot and TPM2 are set as for `just vm-create`.

```sh
just build desktop,usb
just vm-usb
```

Install on `/dev/vda`. Before the reboot, remove the drive from the VM, then start it on the internal disk:

```sh
just vm-usb-eject
just vm-start os-ccbdos-usb
```

`just vm-usb-eject` removes the drive from a running VM (hot unplug) or from a stopped one, then lists the disks left: only `vda`. The drive file stays in `~/.vm`. `just vm-start` starts the VM if it is stopped and opens its screen. `just vm-destroy os-ccbdos-usb` deletes the VM and its two disks.

## Limits

- The extension `ccbdos-setup` stays merged until the reboot that follows the first boot.
- An installation interrupted before the recovery keys are shown must be started again.
- The graphical installer has no network page.
- `timedatectl` shows `Time zone: n/a` on a workstation whose time zone came from a `firstboot.timezone` credential (graphical or text installer). The time zone is applied: `systemd-firstboot` writes the relative link `../../usr/share/zoneinfo/<zone>` in `/var/etc/localtime`, which `systemd-timedated` does not parse. `timedatectl set-timezone` rewrites the link and fixes the display.
