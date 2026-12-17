# 2026-12-09: mkosi and systemd-sysinstall

- **Author**: crocogab
- **Related issue**: #43
- **Outcome**: Partially works

## Goal

Check whether mkosi can build an installable ISO, and see how `systemd-sysinstall` behaves on the `desktop` image—including how it uses ADR 0006's `standard` and `home-separe` partition schemes.

## Experiment

Tested with systemd 262.2, kernel 7.3.6, and mkosi 27. I created a VM with `just vm-create no-firstboot` and attached a blank 16 GiB disk as `/dev/vdb`.

The initial `desktop,dev` image lacked `systemd-repart`, so the installer could not run. I rebuilt with `desktop,test` (which includes `systemd-repart` and `dosfstools`), then tested both partition schemes with `systemd-repart`. Finally, I ran `systemd-sysinstall` with its default definitions and booted the installed disk by itself.

## Findings

- mkosi does not support ISO output. Its bootable `disk` format produces a raw image that can be copied to USB. (Corrected by the [2026-12-10 entry](2026-12-10-usb-installer.md): the `disk` image has an El Torito catalog and boots as an ISO, but not from a CD with systemd 262.)
- `systemd-sysinstall` runs without prompting when given a device and `--erase=yes`. The `desktop` image lacks `systemd-repart`, so installation fails unless it is added.
- Both `standard` and `home-separe` work with `systemd-repart` on a blank disk. With `home-separe`, `/var` is 3.1 GiB and `/home` 6.2 GiB; both are LUKS.
- Using the default definitions, the installer copies the running root to the target, formats the ESP, and installs the UKI, credentials, boot entries, and `systemd-boot`. It creates only the ESP, signature, verity, and root A partitions.
- Installation ends with read-only errors while writing the entry token and calling `io.systemd.BootControl.Install()`:

```text
Failed to write entry token 'CCBDos' to '/run/systemd/mount-rootfs/etc/kernel//entry-token': Read-only file system
Failed to issue io.systemd.BootControl.Install() varlink call: Read-only file system
```

- Despite the errors, the target boots on its own with Secure Boot enabled. On first boot, the initrd's `systemd-repart` creates empty root B and `/var`; `/var` is then opened as LUKS and mounted.

## Cause

The `desktop` profile omits `systemd-repart`; the initrd has its own copy for first boot. The entry-token error appears to come from `bootctl install` trying to write into the read-only verity root. Whether shipping `/etc/kernel/entry-token` avoids this remains untested. (Cause and workaround: [2026-12-10 entry](2026-12-10-usb-installer.md).)

## Next steps

- Add `systemd-repart` and `dosfstools` to the `desktop` profile.
- Test whether `/etc/kernel/entry-token` fixes the read-only error.
- Run `systemd-sysinstall` with the `home-separe` definitions; so far, only `systemd-repart` itself has been tested with that scheme.
- Test booting from USB, where first-boot repartitioning would also add root B and `/var` to the stick.
- Open issues for a raw-disk installer image and a graphical front end for `systemd-sysinstall`.
