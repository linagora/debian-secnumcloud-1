# Recovery

The boot menu (systemd-boot) offers two recovery entries for each installed version, next to the
normal one. They come from UKI profiles: one UKI file (kernel, initrd, `roothash=` of its root) holds
several command lines, and systemd-boot shows one entry per profile. The profiles are defined in
`mkosi.uki-profiles/`.

| Entry | Profile | Added to the command line |
|---|---|---|
| `Reset System to Factory Defaults [CAUTION!]` | `factory-reset` | `systemd.factory_reset=1` |
| `Boot into Emergency Mode` | `emergency` | `systemd.unit=emergency.target` |
| `Live System` | `live` (`desktop`, `baremetal`) | root shell, `/var` in memory ([Installation](../installation/index.md)) |
| `Install CCBDos` | `install` (`desktop`, `baremetal`) | `systemd.unit=system-install.target` ([Installation](../installation/index.md)) |

!!! warning
    `Live System` and `Install CCBDos` are also in the menu of an installed workstation, because it runs the UKI of
    the installer drive. Someone at the console gets a root shell without password, or can erase the disk. `/var`
    stays locked: the TPM2 releases nothing to these profiles ([ADR-0014](../adr/0014-usb-installer-uki-profiles.md)).

To show the menu in a VM, open its screen (`just vm-gui`) and press a key during the boot. On the
machine, `bootctl list` shows the entries and `bootctl set-oneshot <id>` selects one for the next boot only.

## Factory reset

!!! warning
    A factory reset erases `/var`: users, `/home`, `/root`, logs, the machine ID and every file
    redirected from `/etc` to `/var/etc`. There is no confirmation.

`systemd.factory_reset=1` makes `systemd-repart` in the initrd delete and recreate the partitions marked
`FactoryReset=yes`. Only `/var` is marked (`usr/lib/repart.d/40-var.conf`). The ESP and the two root
slots are kept, so the machine stays on the version it booted.

The entry also sets `rd.systemd.unit=ccbdos-factory-reset.target`: this boot stays in the initrd. It mounts
the root, recreates `/var`, marks the reset as complete and reboots. It never mounts `/var`: the mount of
the old partition would be cancelled when `systemd-repart` deletes it, and the boot would end in
emergency mode. The next boot uses the normal entry. The new `/var` holds a machine ID set to
`uninitialized`, so this boot is a first boot: `systemd-firstboot` runs again, or reads its credentials
(see [VM](../getting-started/vm.md)). If `systemd-repart` fails, the initrd opens an emergency shell.
Why the reset boot stays in the initrd: [ADR-0006](../adr/0006-factory-reset-initrd-only-boot.md).

```sh
bootctl list                                    # note the id of the factory-reset entry
bootctl set-oneshot '<id of the factory-reset entry>'
systemctl reboot
```

## Emergency mode

The initrd starts as usual (verity root, `/var`), then the system stops at `emergency.target`: a root
shell on the console, with no service started. `sulogin` asks for the root password. In a `dev`
image, `SYSTEMD_SULOGIN_FORCE=1` opens the shell without a password, since `just vm-create no-firstboot`
sets none.

## TPM

Both recovery profiles are built with `SignExpectedPcr=no`: mkosi signs the expected PCR 11 policy of
the normal entry only. A secret sealed in the TPM against that signed policy (the `/var` and `/home` keys,
[ADR-0009](../adr/0009-tpm2-pcr-policy.md)) is not released when the machine boots a recovery entry.
