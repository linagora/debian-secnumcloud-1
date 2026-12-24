# 2026-12-17: gnome-setup fork based on upstream GNOME

- **Author**: Baptiste Sibellas
- **Related issue**: #127
- **Outcome**: Partially works

## Goal

Run the CCBDos installer with a fork of gnome-setup based on the upstream GNOME repository
([ADR-0018](../adr/0018-graphical-installer-gnome-setup.md)).

## Experiment

The branch `gnome-setup-ccbdos-v2` is [gnome-setup](https://gitlab.gnome.org/Teams/STF/setup) `main` at commit
`96acda0`, with the code fixes of the `utah` branch of hanthor/gnome-setup and the CCBDos patches. One conflict, on the
title of the last page.

Package `ccbdos-gnome-setup_0.1.0+git20261217.6d80d8b_amd64.deb`, built by `just deb`. Image of
`feat/110-firstboot-account` with this package, `just build desktop,dev,usb`, then `just vm-usb`.

Choices in the installer: French language, `French (alt.)` keyboard, `Europe/Paris`, separate `/home`, entire disk.

## Outcome

| Step | Result |
|---|---|
| Package and image build | Works |
| Graphical installer, installation on the disk | Works |
| Removal of the USB drive detected, restart enabled | Works |
| First boot, account creation, sign in | Works |
| Separate encrypted `/home`, `luks` homed account | Works |
| Time zone | Works |
| Language and keyboard | Fails |

On the installed workstation:

```sh
localectl
# System Locale: LANG=C.UTF-8
#     VC Keymap: (unset)
#    X11 Layout: (unset)
gsettings get org.gnome.desktop.input-sources sources
# [('xkb', 'us')]
```

The installer and the first boot assistant stay in English.

The blank disk of the VM is reported as containing data.

Not tested: recovery key (enrollment skipped), FIDO2 security key, `standard` scheme.

## Cause

The cause of the language and keyboard failure is not identified. The Rust code of these two pages is the same as in
the fork based on `utah`. The journal of 2026-12-11 (attempt 4a-4) records `localed` refusing the request.

## Next steps

- Read the journal of the installer session and of the first boot as root, look for `locale1` errors.
- Publish a new package with the fix.
