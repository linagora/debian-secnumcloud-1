# 2026-12-10: Installer on CD and on a USB drive

- **Author**: raphael
- **Related issue**: #88
- **Outcome**: Partially works

## Goal

Boot an installer that runs `systemd-sysinstall` on a blank disk: first from an ISO on a CD, then from a USB drive written with `mkosi burn`.

## Experiment

systemd 262.2, mkosi 27, `desktop` image, libvirt VM with Secure Boot and an emulated TPM2.

1. The `desktop` image attached as a CD-ROM (`.iso`), VM booted from it.
2. The image written with `mkosi burn` to a file, attached as a removable USB disk (`just vm-usb`), with a blank `/dev/vda`. Boot on the `Live System` and `Install CCBDos` UKI profiles ([ADR-0016](../adr/0016-usb-installer-uki-profiles.md)).
3. `systemd-sysinstall --variables=yes --reboot=no /dev/vda` from the live system, then the `install` profile.
4. Drive removed, boot of `/dev/vda` alone.

## Outcome

- mkosi adds an El Torito boot catalog to the `disk` image, so the file also boots as an ISO. On the CD, systemd-boot and the UKI start, but the kernel finds no GPT partition on `/dev/sr0`: the GPT is written for 512-byte sectors and a CD has 2048-byte sectors. A loop device over `/dev/sr0` works around it by hand. The ISO was dropped for the USB drive.
- From the USB drive, `Live System` boots with `/var` in memory and no failed unit, once the tmpfs is mounted with `systemd.mount-extra=` (the `rd.` form mounts it on the `/var` of the initrd).
- `systemd-sysinstall` partitions and copies the root, then stops in `bootctl install`:

```text
Failed to write entry token 'CCBDos' to '/run/systemd/mount-rootfs/etc/kernel//entry-token': Read-only file system
Failed to issue io.systemd.BootControl.Install() varlink call: Read-only file system
```

- With `KERNEL_INSTALL_CONF_ROOT=/boot`, the installation ends with `Installation succeeded` and an EFI entry `Linux Boot Manager`. The `install` profile works without `Erase Disk` on a blank disk.
- The installed disk boots alone (`BootCurrent` is `Linux Boot Manager`). Its menu lists every entry twice, `Live System` and `Install CCBDos` included.

## Cause

- CD: the kernel reads the partition table with the sector size of the device. systemd 263 changes `systemd-loop@` for this case, Debian has 262.
- Entry token: `bootctl install` writes the token to `/etc/kernel/entry-token` of the target root unless the token is the machine ID. The target root is the read-only verity partition, and the target has no machine ID yet. In 262 the file is written even when it already exists. systemd PR #44843 (for 263) accepts a failed write when the file holds the same token. `KERNEL_INSTALL_CONF_ROOT` moves the file to the target ESP.
- `systemd-sysinstall` calls `bootctl` itself, so it gets the environment of its caller: `systemd.setenv=` reaches the service of the `install` profile, not a login shell.
- Duplicate entries: `repart.sysinstall.d/00-esp.conf` copied the ESP of the drive (`CopyFiles=/boot:/`), UKI included, and `bootctl link` installed the UKI again as Type #1 entries.
- `Live System` and `Install CCBDos` on the installed disk: a UKI profile is a section of the UKI file, and the workstation runs the UKI of the drive.

## Next steps

- `CopyFiles=` removed from `00-esp.conf`: check that each entry appears once.
- Run `systemd-sysinstall` with the `home-separe` definitions.
- Test an A/B update on a workstation installed from the drive: its first UKI is a Type #1 entry, the updates go to `/EFI/Linux`.
- Open an issue for a workstation UKI without the `live` and `install` profiles (`systemd-sysinstall --kernel=`).
- Remove `KERNEL_INSTALL_CONF_ROOT` with systemd 263.
