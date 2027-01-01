# 2026-12-17: Language and keyboard in the graphical installer

- **Author**: Baptiste Sibellas
- **Related issue**: #130
- **Outcome**: Works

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

## Solution

The Debian policy stays in the image. Three changes in the gnome-setup package (`0.1.0+git20261223.66001fb`):

- `/usr/share/dbus-1/system.d/org.gnome.Setup.locale1.conf` allows `SetLocale` and `SetX11Keyboard` for the
  `gnome-initial-setup` account only. In D-Bus, a policy for a user takes precedence over the default one.
- `gnome-setup.service` calls `ReloadConfig` on the bus before it starts gnome-setup. GDM creates the
  `gnome-initial-setup` account when the session opens, after the bus has read its configuration, and the bus ignores
  a policy whose user does not exist.
- The keyboard page also writes the layout to `org.gnome.desktop.input-sources`, the GNOME setting of the running
  session.

Tested on 2026-12-23 with `just build desktop,dev,usb` and `just vm-usb`, French chosen at the first boot:

| Installer | First boot pages, keyboard typed | Installed system |
|---|---|---|
| French, `fr` keyboard | `fr` | French, `fr` keyboard |
| English, `us` keyboard | `fr` | French, `fr` keyboard |

From the session of the created account, `SetLocale` called with `busctl` returns `Access denied`, and `localectl`
shows no change.

## Next steps

- Translations of gnome-setup: #131.
- The installer choices do not reach the installed system. The first boot pages ask again
  ([ADR-0020](../adr/0020-first-boot-account-gnome-setup.md)).
