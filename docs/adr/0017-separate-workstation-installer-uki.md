# ADR-0017: Separate workstation and installer UKIs

- **Status**: Proposed
- **Date**: 2026-12-10
- **Deciders**: raphael
- **Related issue**: #95

## Context

[ADR-0016](0016-usb-installer-uki-profiles.md) adds the `live` and `install` UKI profiles to the `desktop` and
`baremetal` image. The USB drive and the installed workstation boot the same UKI, which sysupdate also delivers.
Every workstation therefore has the `Live System` entry (root shell without password) and the `Install CCBDos`
entry (`systemd-sysinstall`, which can erase the disk). `/var` stays locked, but someone at the console can
erase it. The firmware password does not protect the systemd-boot menu.

The workstation UKI and the drive UKI must carry the same `roothash=`: `systemd-sysinstall` copies the root of
the drive. Two constraints come from the tools:

- mkosi adds every configured profile (`UnifiedKernelImageProfiles=`, `mkosi.uki-profiles/`) to every UKI it
  builds. It has no setting for a second UKI with fewer profiles.
- The root hash is known when the UKI is built, and the ESP is formatted right after. No user script runs
  in between: a second UKI can only be made in `mkosi.postoutput`.

`systemd-sysinstall` (systemd 262) has `--kernel=` to install a given UKI instead of the running one.
`bootctl link` writes one entry per profile of that UKI and has no option to skip one.

Other projects: [ParticleOS](https://github.com/systemd/particleos) ships `live`, `install`, `storagetm`
(disks exported on the network without authentication) and `debug` in every UKI, so every installed system has
them; its README only asks for Secure Boot and a firmware password. GNOME OS builds a separate live installer
image that uses the same `/usr` partition as the installed system.

## Considered options

### Option 1: keep one UKI, as ParticleOS

- Pros: no change.
- Cons: the issue stays: a root shell and a disk eraser in the menu of every workstation.

### Option 2: mkosi builds the drive UKI, the workstation UKI is derived from it

- Pros: the drive image is the mkosi image.
- Cons: the published `.efi` changes after mkosi has computed `SHA256SUMS`: the manifest has to be
  recomputed and signed again. The `.raw.zst` disk image (`just vm-create`, tests) keeps the installer entries.

### Option 3: mkosi builds the workstation UKI, the drive UKI is derived from it

- Pros: the `.efi`, `SHA256SUMS` and sysupdate are unchanged and only deliver the workstation UKI. The
  `.raw.zst` is a workstation disk. The approach of GNOME OS: same root partitions, different ESP.
- Cons: a script appends the profiles to a signed PE file and signs it again.

## Decision

Option 3, behind the `usb` mkosi option (`just build desktop,usb`, `just release desktop usb`).

- `desktop` and `baremetal` have no installer profile. mkosi builds the workstation UKI: `main`,
  `factory-reset`, `emergency`.
- `build-installer-uki` removes the Secure Boot signature of this UKI, then appends one `.profile` and one
  `.cmdline` section per file of `mkosi.installer/uki-profiles/`, as mkosi and `ukify --join-profile` do. The
  `.cmdline` is the base command line followed by the one of the profile. The sections of the workstation,
  its `.pcrsig` included, are not moved: the signed PCR 11 policy of `main` (ADR-0011) stays valid. The added
  profiles must have `SignExpectedPcr=no`.
- `build-installer-image` (`mkosi.postoutput`) signs the result with `sbsign` and the Secure Boot key of the
  build, then writes `<image>_<version>_<arch>.usb.raw.zst`: a copy of the disk image whose ESP holds the drive
  UKI in `/EFI/Linux/`, the workstation UKI in `/EFI/CCBDos-station/` (outside the menu) and `loader.conf`.
- `ccbdos-sysinstall` runs `systemd-sysinstall --kernel=` with the workstation UKI of the drive ESP. A drop-in
  makes `systemd-sysinstall.service` (`install` profile) use it. The `usb` option adds this wrapper and
  `systemd-repart` and `dosfstools` to the root.

## Consequences

- An installed workstation has no `Live System` or `Install CCBDos` entry, also after an A/B update. The
  `installer-entries` test and `ab-update` check it.
- Only the drive has the root shell without password. Someone with the drive can still boot it on a
  workstation unless the firmware is password protected and USB boot is disabled: a deployment requirement.
- The drive UKI is the workstation UKI with four more sections, signed by the same key: it trusts the same
  root and nothing more.
- The `.usb.raw.zst` is not in `SHA256SUMS` and is never published on the update server.
  `just burn` and `just vm-usb` decompress it.
- The ESP (512 MB) holds two UKIs of about 180 MB each. A larger initrd will need a larger ESP.
- A release without `usb` has no drive. A workstation is then installed from the drive of an older
  release, then updated.
- The root depends on the `usb` option: with it, the root holds the installer tools, which an installed
  workstation also gets.
- `build-installer-uki` depends on the UKI layout of ukify (profiles after the base sections, `.pcrsig`
  after the `.profile` of `main`). A change of this layout in ukify needs a check of the script.
