# ADR-0021: Bundle management from a GNOME application, through systemd units and polkit

- **Status**: Proposed
- **Date**: 2026-12-17
- **Deciders**: Baptiste Sibellas
- **Related issue**: #125

## Context

A bundle is a system extension (sysext) merged over `/usr` at boot ([ADR-0009](0009-bundles-sysext-sysupdate-features.md)).
Enabling one with `systemd-sysupdate` needs root. On the desktop target, the user must be able to add and remove a
bundle without being root.

A plain directory in `/var/lib/extensions/` is merged without any check (ADR-0009): users cannot get write access
to it. The workstation will run IPE, which executes native binaries from signed volumes only. Build tools must
not end up in the image.

## Considered options

Interface:

- **Panel in GNOME Settings**: the panels of `gnome-control-center` are compiled in, with no plugin interface.
  It means a forked Debian package, rebased on every update.
- **Separate application in C, GTK 4, libadwaita**: same stack as GNOME Settings, a native binary, no new runtime.
- **GNOME Shell extension**: JavaScript, a second stack, tied to the Shell version.

Privileged operations:

- **systemd template units started through D-Bus, authorized by a polkit rule**: no code runs as root apart from
  `systemd-sysupdate`, `rm`, `find` and a short script that reads the free space of `/var`. Nothing to audit
  besides this script and the unit and rule files.
- **Helper started by `pkexec`**: setuid, and root code that must validate its arguments.
- **Own D-Bus service in C**: root code to write, harden and audit.
- **Write access to `/var/lib/extensions/`**: rejected, see the context.

## Decision

An application in C with GTK 4 and libadwaita, and systemd template units authorized by polkit.

- `ccbdos-bundles` has no privilege. It reads the state from files and starts
  `ccbdos-bundle-enable@<bundle>.service` or `ccbdos-bundle-disable@<bundle>.service` through D-Bus.
- Enable runs `systemd-sysupdate enable-feature <bundle>` then `update %A`. `%A` is the version of the running
  image: a newer root is never installed. A bundle that does not fit in `/var` is
  refused ([ADR-0024](0024-bundle-size-check.md)). Disable runs `disable-feature` and removes the links and images of the
  bundle and of its `<bundle>-config`.
- The polkit rule answers `auth_self` (the user's own password) for these two units only, for a local user with
  an active session. Any other unit keeps the default policy.
- The application never runs `systemd-sysext refresh`: the merge stays at boot. A banner offers a restart.
- A mkosi build script of the `desktop` profile compiles the application. Build packages stay in the build
  overlay, the image receives the installed files.

## Consequences

- The user chooses the bundles of the machine, not of an account: a sysext is global.
- The bundle must be listed by `systemd-sysupdate features`, published on the update server and signed: a user
  cannot install an image of their own.
- If the update server no longer has the running version, enabling fails until the root is updated.
- The polkit rule is checked at test time: a local user starts these two units only.
