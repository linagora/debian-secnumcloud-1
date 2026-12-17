# ADR-0016: USB installer drive with live and install UKI profiles

- **Status**: Proposed
- **Date**: 2026-12-10
- **Deciders**: raphael
- **Related issue**: #88
- **Amended by**: [ADR-0017](0017-separate-workstation-installer-uki.md) (the profiles are on the drive UKI only)

## Context

OSD-P1-01 asks for an installer: INS-01 "the build produces an ISO bootable with Secure Boot", INS-02
"`systemd-sysinstall` installs on a blank disk". `systemd-sysinstall` copies the running OS to a target disk:
it partitions the disk with `repart.sysinstall.d/`, writes the root partitions, then runs `bootctl install`
and `bootctl link`. Debian ships it in the `systemd` package (262).

The image is a GPT disk image. mkosi also adds an El Torito boot catalog, so the same file boots as an ISO.
Tested on 2026-12-10 as a VM CD-ROM: the firmware and the UKI boot, but the kernel does not see the GPT on a
2048-byte sector device (systemd 263 adds a loop device for this case, Debian has 262). The project only needs
a USB drive, written with `mkosi burn`, which also adjusts the GPT to the drive size.

A USB drive boots the same UKI as an installed workstation. Booted as is, it would partition itself
(`systemd-repart` creates root B and a LUKS2 `/var` sealed to the TPM2 of the machine) and wait for the
`CCBDos-var` partition. The installer must leave the drive unchanged and run without `/var`.
[ADR-0013](0013-var-mount-in-fstab.md) moved the `/var` mount to `/etc/fstab` so that a UKI profile can turn it off.

## Considered options

### Option 1: hybrid ISO

Ship the image as an `.iso` file, booted from a CD-ROM or a virtual drive.

- Pros: matches the wording of INS-01.
- Cons: does not boot with systemd 262 (sector size). The workstations are installed from a USB drive.

### Option 2: separate installer image

A second image, live system and installer, which embeds the workstation image to write.

- Pros: the installer can differ from the workstation.
- Cons: two images to build and sign. `systemd-sysinstall` copies the running root, so the target image would
  have to be passed separately.

### Option 3: UKI profiles on the workstation image, as ParticleOS

The image written with `mkosi burn` gets two more boot menu entries (UKI profiles) for `desktop` and `baremetal`:

- `live`: root shell, `systemd-sysinstall` run by hand;
- `install`: boots into `system-install.target`, which runs `systemd-sysinstall` in text mode.

- Pros: one image, the installed root is the booted root (same signed root hash). The approach of ParticleOS.
- Cons: the profiles must undo, on the command line, what the workstation boot does (`/var`, first boot units).

## Decision

Option 3. Both profiles add to the base command line (`mkosi.installer/uki-profiles/`):

- `fstab=no` and `rd.luks=no`: no LUKS2 `/var`, no `/root` bind mount;
- `/var` on tmpfs, mounted in the initrd (`systemd.mount-extra=`), filled by `ccbdos-live-var.service`
  as `40-var.conf` does (directories, `uninitialized` machine ID);
- `systemd-repart`, `systemd-cryptenroll-firstboot`, `systemd-homed-firstboot` and GDM masked;
- `SignExpectedPcr=no`: the TPM2 releases no secret sealed to the signed PCR 11 policy (ADR-0011);
- `systemd.setenv=KERNEL_INSTALL_CONF_ROOT=/boot`: `bootctl install` writes its entry token to `/etc/kernel/` of the
  target root, which is read-only, and stops. The variable sends it to the target ESP, mounted on `/boot`.

The root ships `/etc/kernel/entry-token` (`CCBDos`, the `IMAGE_ID`). From systemd 263 (systemd PR #44843), `bootctl`
accepts a failed write when this file already holds the token, and the variable can go.

`live` logs root in on the consoles without a password (`agetty.autologin:root`, `login.noauth:yes`): the drive
has no account, and `/root` stays on the read-only root, so no SSH key can be written.
`loader.conf` sets `timeout 10` to show the boot menu. `cloudimg` does not get the profiles.

## Consequences

- No ISO file: INS-01 is met by a USB drive. This deviation from OSD-P1-01 must be accepted by LINAGORA.
- Anyone who boots the drive gets a root shell. The live system holds no secret and keeps nothing after
  shutdown. Someone with the drive can boot any other system on the workstation anyway, unless the firmware
  is password protected and Secure Boot cannot be turned off: both are deployment requirements.
- The drive is never modified, and can install several workstations.
- The UKI of the drive is the UKI of the workstation, also delivered by sysupdate: every `desktop` and
  `baremetal` workstation has the `Live System` and `Install CCBDos` entries. Someone at the console gets a
  root shell without password, or erases the disk with `systemd-sysinstall`. `/var` stays locked, since the TPM2
  releases nothing to these profiles. The firmware password does not protect the systemd-boot menu.
  [ADR-0017](0017-separate-workstation-installer-uki.md) moves the profiles to a separate drive UKI.
- A workstation installed by `systemd-sysinstall` gets the `loader.conf` written by `bootctl install`: the menu
  is hidden unless a key is pressed. An image written directly to the disk keeps `timeout 10`.
- The ESP of the target is created empty (`00-esp.conf` without `CopyFiles=`): `bootctl link` installs the UKI
  as Type #1 entries in `CCBDos/` and `loader/entries/`. Updates add UKIs to `/EFI/Linux` and never remove
  this first one.
- The installed ESP keeps an `entry-token` file at its top level until the variable is removed.
- An installer GUI (INS-02) can use the `io.systemd.SysInstall` Varlink API of `systemd-sysinstall`.
