# 2026-12-17: Language and keyboard in the graphical installer

- **Author**: Baptiste Sibellas
- **Related issue**: #101
- **Outcome**: Partially works

## Goal

Find why the language and keyboard chosen in gnome-setup are not applied (`LANG=C.UTF-8`, `us` keyboard), while
the timezone is.

## Experiment

`feat/116-setup-sysext` (`cce8f97`), gnome-setup `0.1.0+git20261212.14f2752`, image `26.1217.164029`
(`just build desktop,dev,usb`), with one change: `RemoveFiles=` of
`/usr/share/dbus-1/system.d/org.freedesktop.locale1.read-only.conf` in `mkosi.images/core/mkosi.conf.d/02-config.conf`.
Graphical install in a VM with Français and French (alt.), then first boot, account creation and login.

## Outcome

| Step | Language | Keyboard in `localed` | Keyboard actually typed |
|---|---|---|---|
| Installer (live) | `fr_FR.UTF-8` | `fr` (`oss`) | `us` |
| Installed system, before the first boot pages | `C.UTF-8` | unset | |
| First boot pages | `fr_FR.UTF-8` | `fr` (`oss`) | `us` |
| Login screen and user session | French | `fr` (`oss`) | `fr` (`oss`) |

The gnome-setup pages stay in English.

## Cause

1. Debian ships a D-Bus policy that denies `SetLocale`, `SetVConsoleKeyboard` and `SetX11Keyboard` to everyone,
   root included. Without it, `localed` accepts both calls.
2. gnome-setup only calls `localed`: the keyboard of its own GNOME session does not change. A password typed
   during the first boot uses `us`, the login screen then uses `fr`.
3. The installer passes `firstboot.locale` and `firstboot.keymap` credentials, but `systemd-firstboot` skips them
   because `finalize-etc` ships `locale.conf` and `vconsole.conf`. The timezone works because `localtime` is not
   shipped. The first boot pages ask again, which hides it in the graphical flow.
4. `po/LINGUAS` of gnome-setup is empty: it has no translation.

## Next steps

- Image: remove the Debian policy, so that `localed` writes to `/var/etc`.
- gnome-setup fork: apply the chosen layout to the running session.
- Decide whether the installer choices must reach the installed system before the first boot pages.
- Translations of gnome-setup.
