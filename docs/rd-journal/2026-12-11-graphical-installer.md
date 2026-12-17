# 2026-12-11: Graphical installer with gnome-setup

- **Author**: Baptiste Sibellas
- **Related issue**: #101
- **Outcome**: Partially works

## Goal

Install a workstation from the USB drive with a GNOME graphical installer
([ADR-0018](../adr/0018-graphical-installer-gnome-setup.md)), the installer files being on the drive only
([ADR-0019](../adr/0019-installer-bundle-drive-only.md)).

## Experiment

Branch `feat/101-installer-gui` on `fix/95-station-uki`. Debian forky, systemd 262.2, GNOME 51, kernel 7.3.6.
`just build desktop,dev,usb`, then `just vm-usb`. gnome-setup is a local fork of the `utah` branch of
[hanthor/gnome-setup](https://github.com/hanthor/gnome-setup), branch `ccbdos`, built in a `debian:forky` container
(`meson --buildtype=release --libdir=lib`, `cargo vendor` for an offline build) and added to the drive root with
`ExtraTrees=` (local, not committed). A new UKI profile `install-gui` (`30-install-gui.conf`) boots the drive into GDM
with `ccbdos.installer` on the command line.

## Outcome

| # | Result | Log |
|---|---|---|
| 1a | Fails: the drive boots the workstation entry by default and partitions itself | |
| 1b | The serial console ignores arrow keys in systemd-boot; number keys select an entry | |
| 1c | Works: Varlink API of `systemd-sysinstall` and `systemd-cryptenroll` present | `..._12-30-00_installer-gui-essai1-varlink-introspect.log` |
| 2a | Fails: gnome-initial-setup cannot create the account | `..._12-55-00_installer-gui-essai2-gis-homed.log` |
| 2b | Works: a `home.create.<user>` credential creates a `luks` homed account without prompt | `..._13-10-00_installer-gui-essai2b-home-create-credential.log` |
| 3a | Works: gnome-setup builds on forky | `..._11-59-26_installer-gui-essai3-build-gnome-setup.log` |
| 4a-1, 4b-1 | Fails: two build errors in the fork patches (`E0716`, `E0432`), fixed | |
| 4a-2 | Works: release binary 5.9 MB, every library already in the `desktop` image | |
| 4a-3 | Partial: gnome-setup starts, but gnome-initial-setup runs in the same session on top of it | |
| 4a-4 | Partial: full graphical install and first boot; wrong UKI, no recovery key, localed refused | `..._13-45-00_installer-gui-essai4a-boot2.log`, `..._14-05-00_installer-gui-essai4a-installed-disk.log` |
| 4c | Fix of the workstation UKI path; menu of the installed workstation to check | `..._13-40-07_installer-gui-essai4c-build-fork-fixe.log` |
| 4c-1 | Partial: the reboot after the install waits up to 1 min 49 s for the installer session | |

Logs are in `logs/`, prefixed `2026-12-11`. Screenshots: `logs/2026-12-11_installer-gui-screenshots/`.

**1a, 1b.** The drive menu lists the workstation entry first, then Factory Reset, Emergency, `Live System`,
`Install CCBDos` and `Install CCBDos (graphical)`. With no key pressed, the workstation entry boots after 10 s and
`systemd-repart` creates `/var` on the drive.

**1c.** Both sockets listen in `/run/systemd/` (static units). The drive ESP is mounted on `/boot`.

- `io.systemd.SysInstall.Run(node, definitions, erase, variables, kernelImagePath, copyLocale, copyKeymap,
  copyTimezone, credentials)`; `credentials` is a list of `{id, value}` (base64) installed on the target.
- `ListCandidateDevices` returns `/dev/vda` (`fit: enough_free_space`), minimum 8.3 GB for `repart.sysinstall.d`,
  9.4 GB for `home-separe`. The drive is not a candidate.
- `io.systemd.CryptEnroll.Enroll(mechanism=recovery)` returns the generated key. There is no `MakeRecoveryKey`
  method, which gnome-setup calls.

**2a.** `desktop` with `gnome-initial-setup` 51.1-2. GDM starts it as `gnome-initial-setup` (UID 60578, a GDM dynamic
user). The account page fails: `Failed to run adduser`, `groupadd: cannot lock /etc/group`. Debian accountsservice
26.27.3 reads homed users but creates accounts with `adduser` only.

**2b.** `homectl firstboot` with `ImportCredential=home.*` creates the account from `home.create.<user>`. The record
needs `privileged.hashedPassword` (SHA-512 crypt); `secret.password` alone gives `Invalid argument`. Result:
`Storage: luks`, `/home/<user>.home`.

**3a.** rustc 1.99.1, meson 1.12.1, blueprint-compiler 0.22.2, GTK 4.24.1, libadwaita 1.10.0, gnome-desktop 51.0. The
default meson build type gives a 165 MB debug binary.

**Fork patches (4a to 4c).**

- `pages.conf`: `[page:installer]` with `definitions=/usr/lib/repart.sysinstall.d` and
  `kernel-image=/boot/EFI/CCBDos-station/CCBDos_{IMAGE_VERSION}.efi`, the version read from `/etc/os-release`.
- `Run` gets the `credentials` argument; `Enroll` matches the systemd 262 interface (no `recoveryKey` input, TPM2
  unlock).
- The live system is detected by `ccbdos.installer` (`ConditionKernelCommandLine=`, polkit rule) instead of
  `/run/gnomeos/is-live`.
- `gnome-initial-setup.service.d/50-gnome-setup.conf` skips gnome-initial-setup on the drive (4a-3: both programs
  were required by `gnome-session@gnome-initial-setup.target`).
- No recovery key page (decision below).

**4a-4.** gnome-setup shows language, keyboard, Try or Install, disk, `Use Entire Disk`, `Erase and Install`. The
install takes 19 s. Just after it, `/dev/vda` holds ESP, signature, verity and root A, and the ESP holds the
`firstboot.locale`, `keymap` and `timezone` credentials. At the first boot the initrd creates root B and `CCBDos-var`
(9.2 GB, TPM2), then `systemd-cryptenroll-firstboot` offers the recovery key on the console. Problems:

- `No kernel image matches /boot/EFI/CCBDos-station/*.efi`: the session user cannot read the ESP (`drwx------`), so
  sysinstall installs the drive UKI and its installer entries. Fixed in 4c.
- The recovery key page is empty: `Permission denied` on the CryptEnroll socket (`SocketMode=0644`).
- localed refuses the language and keyboard (`org.freedesktop.DBus.Error.AccessDenied`).
- The blank disk is shown as `This disk contains existing data`, with a USB icon.
- gnome-initial-setup shows up on the installed workstation: it is in the root through the `usb` option.

**4c-1.** The reboot waits on `gnome-session-manager@gnome-initial-setup.service` (1 min 30 s) and
`user@60578.service` (1 min 49 s), then continues.

**4b (written, not tested).** Drive-only bundle: `mkosi.images/installer/` sysext with the fork, copied to
`/EFI/CCBDos-installer/` of the drive ESP and merged by a unit pulled by the `install-gui` profile.

### Diagrams

How the graphical installation works after attempt 4c. Dashed boxes are temporary; the red box blocks today.

```mermaid
flowchart TB
    subgraph drive["1. USB drive, Install CCBDos (graphical)"]
        setup["gnome-setup, fork ccbdos<br/>language, keyboard, disk, confirmation<br/>in the root (usb option) for now"]
        localed["localed<br/>AccessDenied"]
        sysinstall["systemd-sysinstall Run()<br/>definitions, workstation UKI,<br/>copyLocale/Keymap/Timezone, credentials"]
        disk1[("Disk after install<br/>ESP, workstation UKI, firstboot.*.cred<br/>signature, verity, root A")]
        setup -- "D-Bus" --> localed
        setup -- "Varlink, polkit" --> sysinstall
        sysinstall -- "block copy, bootctl" --> disk1
    end
    subgraph first["2. First boot"]
        repart["initrd: systemd-repart<br/>root B, CCBDos-var LUKS2 + TPM2"]
        cryptfb["systemd-cryptenroll-firstboot<br/>recovery key, console"]
        sysfb["systemd-firstboot<br/>.cred files"]
        homedfb["systemd-homed-firstboot<br/>account (home.create or prompt)"]
        repart --> cryptfb --> sysfb --> homedfb
    end
    subgraph run["3. In service"]
        gdm["GDM, homed account"]
        bundles["Bundles: sysupdate enable-feature"]
    end
    disk1 -- "drive removed" --> repart
    homedfb --> gdm --> bundles

    classDef todo stroke-dasharray: 5 4,stroke:#b75f00
    classDef risk stroke:#bd3326,stroke-width:2px
    class setup todo
    class localed risk
```

| Plan before the experiments | Observed | # |
|---|---|---|
| gnome-initial-setup creates the homed account | Debian accountsservice uses `adduser`; the account comes from `home.create` or a prompt at the first boot | 2a, 2b |
| gnome-setup shows the recovery key | `/var` does not exist during the install; the key is shown at the first boot | 4a-4 |
| sysinstall creates every partition | It copies the OS partitions; root B and `/var` are created at the first boot | 4a-4 |
| gnome-initial-setup configures the network | No network in the installer; bundles after the first boot | decision |
| gnome-setup in a drive-only bundle | In the root for now | 4b |

## Cause

- 1a: the drive `loader.conf` has `timeout 10` and no `default`.
- 2a: Debian builds accountsservice without homed account creation, and `/etc` is read-only.
- 2b: homed creates an account only from a record that holds the hashed password.
- 4a-4: `systemd-sysinstall` copies the partitions that carry the OS and leaves the empty B slot and `CCBDos-var`
  (`FactoryReset=yes`) to `systemd-repart` at the first boot, so the installer has no `/var` to enroll a key into.
  The installer runs as an unprivileged user: it cannot read the ESP nor connect to the CryptEnroll socket of Debian.
- 4c-1: not analysed. Lead: gnome-initial-setup, whose unit closes the session, is skipped on the drive.

Decision on 2026-12-11: the recovery key stays on the console at the first boot (ADR-0018).

## Next steps

- ADR: preparation mode (the person who receives the workstation creates the account at the first boot, FIDO2
  included) and who keeps the `/var` recovery key.
- Build gnome-setup with mkosi from vendored sources; host the fork.
- Last installer page: remove the USB drive, `Restart` button.
- Slow reboot after the install (4c-1).
- Timezone and partition scheme pages; graphical account creation at the first boot.
- Drive-only bundle (4b), localed `AccessDenied`, `default` entry of the drive menu, blank disk label.
- Recovery key in the graphical installer (postponed).
