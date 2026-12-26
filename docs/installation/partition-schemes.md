# Partitions

The workstation has one partition scheme. The installer offers no choice: `/home` is always on its own partition, never in `/var` ([ADR-0022](../adr/0022-single-partition-scheme.md)).

| Partition | Size | Encrypted |
|---|---|---|
| ESP | 512 MB | No |
| Root A and B, with their verity and signature partitions | 3 GB per root | No |
| `/var` (`CCBDos-var`) | One third of the free space, at least 1 GB | LUKS2, sealed to the TPM2 |
| `/home` (`CCBDos-home`) | Two thirds of the free space, at least 1 GB | LUKS2, sealed to the TPM2 |

## Where the definitions are

`systemd-repart` creates the partitions from definition files (`*.conf`) found in one directory.

| Directory | Used by |
|---|---|
| `/usr/lib/repart.d/` | First boot, of the raw image (`just vm-create`) or of a disk written by `systemd-sysinstall` |
| `/usr/lib/repart.sysinstall.d/` | `systemd-sysinstall`, in the text and graphical installers |

In the repository, these directories are under `mkosi.images/core/mkosi.extra/usr/lib/`.

| Prefix | Partition |
|---|---|
| `00` | ESP |
| `10` to `12` | Root A: signature, verity, root |
| `20` to `22` | Root B (A/B updates) |
| `40` | `/var` |
| `50` | `/home` |

In `repart.d/`, `/var` and `/home` are marked `FactoryReset=yes`: a factory reset erases both ([Recovery](../administration/recovery.md#factory-reset)). The ESP is created empty (`00-esp.conf` has no `CopyFiles=`): `bootctl` installs the boot loader and the UKI in it.

!!! warning
    `repart.d/` and `repart.sysinstall.d/` hold the same definitions, except the encryption and `FactoryReset=` of `/var` and `/home` ([ADR-0023](../adr/0023-recovery-keys-at-installation.md)). `systemd-repart` reads one directory only: a change to one copy must be made in the other, otherwise the installer and the first boot create different partition tables. The size of the root partition is also set in `mkosi.repart/12-root.conf`.

## How `/home` is mounted

- `systemd-gpt-auto-generator` finds the partition by its GPT type (`home`), opens it with the TPM2 and mounts it. The image policy on the kernel command line (`mkosi.conf`) requires it encrypted: `home=encrypted+absent`. `absent` is for the installer drive, which has no `/home` partition.
- No `home.mount` unit may be added to the image: the generator writes its own in `/run/systemd/generator.late/`, the directory with the lowest priority, so a unit of `/usr/lib/systemd/system/` would hide it.
- `/root` is a bind mount of `/var/roothome` (`/etc/fstab` of the root).

## Check in a VM

As root:

```sh
lsblk -o NAME,SIZE,FSTYPE,PARTLABEL,MOUNTPOINTS
findmnt /home
systemd-cryptenroll /dev/disk/by-partlabel/CCBDos-home
```

`findmnt` shows a `/dev/mapper/` device, `lsblk` shows it on `CCBDos-home` (`crypto_LUKS`), and `systemd-cryptenroll` lists a `tpm2` slot, and a `recovery` slot on an installed workstation.
