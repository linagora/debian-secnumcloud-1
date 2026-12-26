# ADR-0020: First boot account created by gnome-setup in the GDM initial-setup session

- **Status**: Proposed
- **Date**: 2026-12-12
- **Deciders**: Baptiste Sibellas
- **Related issue**: #110

## Context

A workstation is installed without any account. The person who receives it creates their `systemd-homed` account at
the first boot. `systemd-homed-firstboot` asks for it on the console, before GDM. The account must have a home encrypted
with LUKS2 and may use a FIDO2 security key.

gnome-initial-setup, the first boot wizard of GNOME, cannot do it: it creates accounts through accountsservice, which
runs `adduser` and fails on the read-only `/etc`. gnome-setup, the installer of the drive
([ADR-0018](0018-graphical-installer-gnome-setup.md)), already runs in the GDM `gnome-initial-setup` session. GDM opens
this session when no account exists.

The workstation root is the root of the drive, so it holds gnome-setup when it was installed from a `desktop` drive.

## Considered options

### Option 1: gnome-setup in initial-setup mode

gnome-setup gets a mode without `ccbdos.installer` on the kernel command line: language, keyboard, timezone, then a
user page that runs `homectl create --storage=luks`, with `--fido2-device=auto` when a security key is used. homectl
enrolls the key itself (libfido2), so gnome-setup has no FIDO2 code. The last page starts a root unit that writes
`/var/lib/ccbdos/firstboot-done`.

- Pros: no new program; same session and polkit setup as the installer; the account is created by homed, as on the console.
- Cons: the fork carries the page and its translations; the session needs a polkit grant for account creation.

### Option 2: accountsservice built with homed support

- Pros: the unchanged gnome-initial-setup.
- Cons: a package built and maintained by the project; the creation path through homed does not exist in accountsservice.

### Option 3: keep the console wizard

- Pros: nothing to write.
- Cons: the first boot needs a keyboard on a text console; no guidance for the security key.

## Decision

Option 1.

- The mode is chosen from the kernel command line: `ccbdos.installer` gives the installer, otherwise `initial-setup`.
- The first boot asks again for the language, keyboard and timezone. The drive is set up by an administrator and the
  workstation by the person who receives it: each one picks their own.
- `gnome-setup.service` starts with `ccbdos.installer` or while the marker is absent. gnome-initial-setup and
  `systemd-homed-firstboot` are skipped while gnome-setup is installed (drop-ins of the package).
- polkit grants `org.freedesktop.home1.create-home`, the locale, keyboard and timezone actions, and the start of
  `ccbdos-firstboot-done.service` to the `gnome-initial-setup` account, only while the marker is absent. Once it exists,
  removing every account does not let the session create a new one.
- The marker is written at the end of the wizard only: a power cut in the middle starts the wizard again.
- The `gnome-initial-setup` session refuses to log out, so `gnome-session` waits 90 s when it is stopped. A drop-in
  sets `TimeoutStopSec=5s` on `gnome-session-manager@gnome-initial-setup.service`.

gnome-setup stays in the root, as for the installer. Moving it to an extension merged only while the marker is absent
gives nothing as long as the root holds it for the drive: it is built together with the installer bundle of
[ADR-0019](0019-installer-bundle-drive-only.md).

## Consequences

- The first boot has no account question on the console. The recovery key of `/var` is still offered there
  (`systemd-cryptenroll-firstboot`).
- A `desktop` image built without the `usb` option has no gnome-setup and keeps the console wizard.
- The FIDO2 enrollment is not tested in a VM: it needs a physical key passed to the VM.
- Follow-up: the `firstboot` bundle with the installer bundle; the recovery key page of gnome-setup for `/var`.
