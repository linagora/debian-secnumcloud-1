# Installation

The system is installed from a USB drive that holds the `desktop` or `baremetal` image. The drive boots the same signed root as the installed workstation. `systemd-sysinstall` copies this root to the internal disk, then installs the boot loader and the UKI (unified kernel image: kernel, initrd and command line in one signed file). The drive has its own UKI, with the installer entries; the workstation gets a UKI without them. The design is described in [ADR-0016](../adr/0016-usb-installer-uki-profiles.md) and [ADR-0015](../adr/0015-separate-workstation-installer-uki.md).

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

The drive shows the systemd-boot menu for 10 s. Besides the usual entries ([Recovery](../administration/recovery.md)), it has two entries, each one a UKI profile of the drive UKI only:

| Entry | Profile | Result |
|---|---|---|
| `Install CCBDos` | `install` | Starts `systemd-sysinstall` on the console |
| `Live System` | `live` | Root shell without password on the console, `ccbdos-sysinstall` run by hand |

Both entries ignore `/etc/fstab` and the crypttab of the initrd, keep `/var` in memory and mask `systemd-repart`: nothing is written to the drive.

## Install

Choose `Install CCBDos`. `systemd-sysinstall` asks for the target disk, whether to erase it, then installs the `standard` scheme and reboots. Remove the drive before the reboot.

`ccbdos-sysinstall` runs `systemd-sysinstall` with `--kernel=` set to the workstation UKI of the drive ESP. It takes the same options. Without it, `systemd-sysinstall` installs the running UKI, the one of the drive.

From `Live System`, the same installation with the `standard` scheme:

```sh
lsblk
KERNEL_INSTALL_CONF_ROOT=/boot ccbdos-sysinstall --erase=yes --variables=yes --reboot=no /dev/<disk>
```

With a separate `/home` ([Partition schemes](partition-schemes.md)):

```sh
KERNEL_INSTALL_CONF_ROOT=/boot ccbdos-sysinstall --definitions=/usr/lib/ccbdos/repart/home-separe --erase=yes --variables=yes --reboot=no /dev/<disk>
```

`KERNEL_INSTALL_CONF_ROOT=/boot` is required by hand. `bootctl install` writes its entry token (the name of the boot entry directory, `CCBDos`) to `/etc/kernel/` of the target root, which is read-only. The variable sends it to the ESP of the target, mounted on `/boot`. The `install` profile sets it for its service; a login shell does not get it. The workaround can go with systemd 263, which accepts the `/etc/kernel/entry-token` shipped in the image.

The installation ends with `Installation succeeded` and an EFI boot entry `Linux Boot Manager`.

## First boot

Without the drive, the machine boots the internal disk. The first boot is the one of a raw image:

1. `systemd-repart` in the initrd creates root B and `/var` (LUKS2, sealed to the TPM2);
2. the recovery key is shown once;
3. `systemd-firstboot` asks for the hostname, locale, keymap and timezone, then the homed account is created.

The boot menu is hidden. Press Space during the boot to show it. It has no `Live System` or `Install CCBDos` entry.

Check, as root:

```sh
for m in /var /root /home; do findmnt "$m"; done
lsblk -o NAME,SIZE,PARTLABEL,MOUNTPOINTS /dev/<disk>
systemctl --failed
```

`/var` is on `/dev/mapper/var`, and the disk holds the ESP, root A and B with their verity and signature partitions, and `CCBDos-var`.

## Test in a VM

`just vm-usb` writes the drive image of the last `usb` build to an 8 GB file the same way and creates the VM `os-ccbdos-usb`: the file is a removable USB disk (first in the boot order), with a blank 16 GB disk `/dev/vda`. Secure Boot and TPM2 are set as for `just vm-create`.

```sh
just build desktop,usb
just vm-usb
```

Install on `/dev/vda`. Before the reboot, remove the drive from the running VM:

```sh
virt-xml --connect=qemu:///system os-ccbdos-usb --remove-device --disk path=$HOME/.vm/os-ccbdos-usb.raw --update
virsh --connect=qemu:///system domblklist os-ccbdos-usb
```

Only `vda` is left. Then reboot from the installer, and follow the first boot with `just vm-gui os-ccbdos-usb`. `just vm-destroy os-ccbdos-usb` deletes the VM and its two disks.

## Limits

- No graphical installer yet: a GNOME interface can use the `io.systemd.SysInstall` Varlink API of `systemd-sysinstall`.
