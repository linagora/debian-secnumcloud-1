# Recovery

The boot menu (systemd-boot) offers two recovery entries for each installed version, next to the
normal one. They come from UKI profiles: one UKI file (kernel, initrd, `roothash=` of its root) holds
several command lines, and systemd-boot shows one entry per profile. The profiles are defined in
`mkosi.uki-profiles/`.

| Entry | Profile | Added to the command line |
|---|---|---|
| `Reset System to Factory Defaults [CAUTION!]` | `factory-reset` | `systemd.factory_reset=1` |
| `Boot into Emergency Mode` | `emergency` | `systemd.unit=emergency.target` |
The installer drive adds `Live System` and `Install CCBDos` ([Installation](../installation/index.md)). They are in
the drive UKI only: an installed workstation does not have them, also after an update
([ADR-0017](../adr/0017-separate-workstation-installer-uki.md)).

To show the menu in a VM, open its screen (`just vm-gui`) and press a key during the boot. On the
machine, `bootctl list` shows the entries and `bootctl set-oneshot <id>` selects one for the next boot only.

## Factory reset

!!! warning
    A factory reset erases `/var` and `/home`: users and their files, `/root`, logs, the machine ID and every file
    redirected from `/etc` to `/var/etc`. There is no confirmation.

`systemd.factory_reset=1` makes `systemd-repart` in the initrd delete and recreate the partitions marked
`FactoryReset=yes`. `/var` and `/home` are marked (`40-var.conf` and `50-home.conf` in `usr/lib/repart.d/`). The ESP and the two root
slots are kept, so the machine stays on the version it booted.

The entry also sets `rd.luks=no`, so that the initrd does not ask for the recovery key of the old `/var`, and
`rd.systemd.unit=ccbdos-factory-reset.target`: this boot stays in the initrd. It mounts
the root, recreates `/var` and `/home`, marks the reset as complete and reboots. It never mounts `/var`: the mount of
the old partition would be cancelled when `systemd-repart` deletes it, and the boot would end in
emergency mode. The next boot uses the normal entry. The new `/var` holds a machine ID set to
`uninitialized`, so this boot is a first boot: `systemd-firstboot` runs again, or reads its credentials
(see [VM](../getting-started/vm.md)). If `systemd-repart` fails, the initrd opens an emergency shell.

The new volumes have no recovery key, and the old keys no longer open anything. The next boot gives a new key for
`/var` and one for `/home`, before any account is created. The keys are shown only once. If the machine is switched off
before the confirmation, the next boot shows new ones.

- `desktop`: gnome-setup shows the keys, then powers off the machine once they are confirmed. The administrator hands it
  over. At the next boot, the user creates their account and does not see the keys
  ([ADR-0026](../adr/0026-graphical-assistant-after-factory-reset.md)).
- `cloudimg`, `baremetal`: the console shows the keys and waits until `yes` is typed, then the boot continues
  ([ADR-0025](../adr/0025-recovery-keys-after-factory-reset.md)).

!!! warning
    The administrator does the factory reset and stores the new keys. This is an instruction: the boot menu does not
    ask for a password, so anyone at the machine can start a reset and read the keys. If someone else has seen them,
    [replace them](keys.md#replace-the-recovery-key).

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
