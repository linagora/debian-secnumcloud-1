# Partition schemes

The installer writes the image to a disk with one of two schemes. Both keep the same ESP and root partitions, with the two root slots of the A/B updates. They differ in where `/home` lives.

| Scheme | Partitions | `/home` |
|---|---|---|
| `standard` | ESP, root A and B, verity, `/var` | Bind mount of `/var/home` |
| `home-separe` (separate home) | ESP, root A and B, verity, `/var`, `/home` | Dedicated partition |

`systemd-repart` creates the partitions from definition files (`*.conf`) found in one directory. A scheme is one such directory.

## Where the definitions are

| Directory | Used by | Content |
|---|---|---|
| `/usr/lib/repart.d/` | First boot, of the raw image (`just vm-create`) or of a disk written by `systemd-sysinstall` | ESP, root A and B, verity, `/var` |
| `/usr/lib/repart.sysinstall.d/` | `systemd-sysinstall` by default: the `standard` scheme | ESP, root A and B, verity, `/var` |
| `/usr/lib/ccbdos/repart/home-separe/` | `systemd-sysinstall --definitions=`, or the `Separate /home` choice of the graphical installer | ESP, root A and B, verity (symbolic links), `/var`, `/home` |

In the repository, these directories are under `mkosi.images/core/mkosi.extra/usr/lib/`.

`systemd-sysinstall` creates only the ESP and root A. The first boot adds root B and `/var` (and `/home`), as for a raw image. The ESP is created empty (`00-esp.conf` has no `CopyFiles=`): `bootctl` installs the boot loader and the UKI in it.

!!! warning
    `repart.d/` and `repart.sysinstall.d/` hold identical copies of `00-esp.conf`, `10-root-verity-sig.conf`, `11-root-verity.conf`, `12-root.conf`, `20-root-verity-sig.conf`, `21-root-verity.conf`, `22-root.conf` and `40-var.conf`. `systemd-repart` reads one directory only, and the first boot must not change. A change to one copy must be made in the other, otherwise the installer and the first boot create different partition tables. The size of the root partition is also set in `mkosi.repart/12-root.conf`.

The `home-separe` directory must be complete, because `systemd-repart` reads nothing else. Its shared partitions (`00` to `22`) are relative symbolic links to `repart.sysinstall.d/`, so they exist once. Its `40-var.conf` and `50-home.conf` are regular files.

| Prefix | Partition |
|---|---|
| `00` | ESP |
| `10` to `12` | Root A: signature, verity, root |
| `20` to `22` | Root B (A/B updates) |
| `40` | `/var` |
| `50` | `/home` |

## How `/home` is mounted

- A `home` partition (GPT type `home`) is mounted by `systemd-gpt-auto-generator`. The image policy on the kernel command line (`mkosi.conf`) allows it with `home=unprotected+absent`. Every other partition not listed is ignored.
- Without a `home` partition, `/home` is a bind mount of `/var/home`. The `home.mount` unit of this bind is written by `ccbdos-home-generator` (`usr/lib/systemd/system-generators/`), only when the disk of the root has no partition of GPT type `home`. A static unit is not possible: `systemd-gpt-auto-generator` writes its `home.mount` in `/run/systemd/generator.late/`, the directory with the lowest priority, so any `home.mount` of `/usr/lib/systemd/system/` would hide it.
- `/root` is always a bind mount of `/var/roothome` (`/etc/fstab` of the root).

In the `home-separe` scheme, `/var` takes weight 10000 and `/home` takes weight 20000 of the free space. Both have a minimum of 1 GB.

## Check a scheme in a VM

With the `standard` scheme:

```sh
lsblk
findmnt /home
```

`lsblk` shows no `/home` partition and `findmnt` shows a bind mount of `/var/home`.

With the `home-separe` scheme, on an empty disk (replace `<disk>`):

```sh
ls -l /usr/lib/ccbdos/repart/home-separe/
systemd-repart --definitions=/usr/lib/ccbdos/repart/home-separe --dry-run=no /dev/<disk>
findmnt /home
```

After a reboot, `findmnt /home` shows the dedicated partition and the files in `/home` are still there.

Encryption of these partitions is not part of this layout.
