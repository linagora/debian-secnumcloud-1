# 2026-12-10: Separate workstation and installer UKIs

- **Author**: CCBD group
- **Related issue**: #95
- **Outcome**: Works

## Goal

Build a UKI for the USB drive with the `live` and `install` profiles, and a UKI for the workstation without
them, both for the same root ([ADR-0015](../adr/0015-separate-workstation-installer-uki.md)). An installed
workstation must not show `Live System` or `Install CCBDos`.

## Experiment

- Image: `desktop,dev,usb`, version `26.1210.182736`, built on the server (`just build desktop,dev,usb srv`),
  then `just fetch` and `just vm-usb`. systemd 262 from Debian forky in the image, mkosi 27 in the build container.
- Before the build, `build-installer-uki` was run on the host, with Python, `pefile` and `sbsign` from
  `mkosi.tools/`, on the UKI of build `26.1210.170114` (`desktop,test`, still with the `live` and `install`
  profiles). Removing its last four sections gave a workstation UKI. The script added the two profiles back.
- `build-installer-image` was run on the host on the disk image of the same build, then the ESP of the
  result was listed with `mdir`.
- In the VM: boot the drive, install with `Install CCBDos`, remove the drive (`virt-xml --remove-device ...`),
  reboot on `/dev/vda`.

## Outcome

- The rebuilt UKI differs from the mkosi one only by the 4 bytes of the PE `CheckSum` field, set to 0 as
  ukify does. `sbverify --cert mkosi.crt` accepts the signed result.
- `just vm-usb` first failed with `Image 'main' has not been built yet`.
- The menu of the installed workstation does not open with Space in the VM window.
  `systemctl reboot --boot-loader-menu=30` shows it -> without the `Live System` and `Install CCBDos` entries.

## Cause

- mkosi adds every UKI profile to every UKI it builds, and no script runs between the UKI build and the
  ESP formatting. The drive UKI is therefore made after the build, from the workstation UKI. ukify places
  the profiles after the base sections and `.pcrsig` after the `.profile` of `main`, so appending
  sections at the end does not change the measured sections of the existing profiles.
- `mkosi burn` reads `.mkosi-private/history/latest.json`, the configuration of the last local build
  (`desktop,test`), and not the configuration of the build that `just fetch` downloaded. It looked for
  `CCBDos-test_26.1210.182736_x86-64.raw.zst`. `just burn` and `just vm-usb` now run the command of
  `mkosi burn` (`systemd-repart --copy-from=`) in `mkosi box`, which does not read the history.
- The `loader.conf` written by `bootctl install` hides the menu. systemd-boot checks the keyboard only for
  a short time, which the VM window often misses.

## Next steps

- `just test-all`: `installer-entries`, and `ab-update` after an A/B update.
- Check `build-installer-uki` when ukify changes the layout of multi-profile UKIs.
- Remove `KERNEL_INSTALL_CONF_ROOT=/boot` with systemd 263 (ADR-0014).
