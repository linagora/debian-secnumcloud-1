# Building the image

The image is built with [mkosi](https://github.com/systemd/mkosi) (version 27 or later). All commands go through the `Justfile`: run `just` alone to list them.

Two build locations are supported, producing the same image:

| Location | Command | Where mkosi runs |
|---|---|---|
| Local (default) | `just build` | in a privileged Docker container (`env/Dockerfile`) |
| Remote build server | `just build srv` | directly on the server, over SSH |

## Prerequisites

Local (Docker)

    - [`just`](https://github.com/casey/just)
    - Docker, with permission to run privileged containers

    mkosi itself is not needed on the host: it is installed in the `ccbdos-build` image, rebuilt automatically when `env/Dockerfile` changes.

Remote server

    - `just`, `rsync`, `zstd` on the workstation
    - A user account on the build server, with your SSH public key in its `~/.ssh/authorized_keys`: every recipe opens
      several SSH connections and none of them can ask for a password
    - On the server: mkosi 27 or later, `rsync`, `zstd`; mkosi runs as this user, without `sudo`
    - An SSH alias for the server in `~/.ssh/config` (default name: `ccbd`)

    The project build server is `ccbd` (TELECOM Nancy, school VPN required): ask its administrator for an account and
    send them your public key. Without access to `ccbd`, any Debian server that meets the conditions above works the same
    way: create the account, install the packages, add your key, then point `CCBD_REMOTE` to its SSH alias.

    ```
    Host ccbd
        HostName 193.50.40.75
        User <login>
        IdentityFile ~/.ssh/id_ed25519
    ```

    Test: `ssh ccbd 'mkosi --version'` must print the version without asking for a password.

### Local settings

Per-user settings are read from environment variables, or from a `.env` file at the repository root (ignored by git):

```sh
CCBD_REMOTE=ccbd                  # SSH alias of the build server
CCBD_SSH_KEY=~/.ssh/id_ed25519    # key injected into the VM (the .pub must exist)
```

## Secure Boot signing keys

The UKI and systemd-boot are signed for UEFI Secure Boot (`[Validation] SecureBoot=yes` in `mkosi.conf`). The build needs a key pair at the repository root:

- `mkosi.key`: private key
- `mkosi.crt`: X.509 certificate

These files are **never committed** (see `.gitignore`) and are **not sent** by `just sync`. Generate them once on each machine that builds:

Local (Docker)

```sh
just docker-image
docker run --rm -v "$PWD":/work ccbdos-build genkey
sudo chown "$(id -u):$(id -g)" mkosi.key mkosi.crt
```

Remote server

```sh
just sync
ssh ccbd 'cd ccbdos && ls mkosi.key mkosi.crt 2>/dev/null || mkosi genkey'
```

The keys stay on the server and survive later `just sync` runs (files ignored by git are neither sent nor deleted).

!!! warning "Development keys only"
    These self-signed keys are for development and VM testing. Each build machine has its own keys, so a local image and a server image are not signed by the same key.

## Building

Local (Docker)

```sh
just build
```

Previous images in `mkosi.output/` are deleted, then the build runs in the container. Files created by the container are given back to the current user at the end.

Remote server

```sh
just build srv   # sync + build on the server
just fetch       # download the latest server image
```

`just build srv` sends the working tree with `just sync` (without `.git` or ignored files), then builds in `~/ccbdos` on the server. `just fetch` downloads the compressed files into `mkosi.output/` and updates the local `mkosi.version`.

Each build gets a new version (`mkosi.bump`, format `YY.MMDD.HHMMSS`), written to `mkosi.version`. The disk image is:

```text
mkosi.output/CCBDos_<version>_x86-64.raw.zst
```

This workstation disk is the one checked by `SHA256SUMS`; `just vm-create` decompresses it. With the `usb` option, `mkosi.postoutput` also writes the installer drive image, `CCBDos_<version>_x86-64.usb.raw.zst`, which `just burn` and `just vm-usb` decompress and write with `systemd-repart --copy-from=` ([Installation](../installation/index.md)). The update server gets neither the drive image nor the raw files.

The full build log is saved with a timestamp in `logs/`.

## Profiles

The image is built for one target, chosen with an mkosi profile in `mkosi.profiles/`. Options are added after the target, separated by a comma.

| Profile | Kind | Content |
|---|---|---|
| `cloudimg` | target (default) | VM or cloud: kernel `linux-image-cloud-amd64`, `qemu-guest-agent` |
| `baremetal` | target | physical machine: kernel `linux-image-amd64` (full hardware drivers) |
| `desktop` | target | administration workstation: kernel `linux-image-amd64`, GNOME desktop and GDM login screen, sound, wifi, media and sensor drivers |
| `dev` | option | root shell without password, trust in the dev CA (never delivered, see [Options](#options)) |
| `test` | option | autopkgtest bench, with `baremetal` only (never delivered, see [Options](#options)) |
| `usb` | option | installer drive image, with `desktop` or `baremetal` (see [Options](#options)) |

```sh
just build desktop          # local build of the desktop target
just build desktop,dev srv  # desktop target with the dev option, on the server
```

The profiles come before the location: `just build srv` would look for a profile named `srv`.

The `desktop` target has no user account: GDM shows its login screen, but nobody can log in. Creating a `systemd-homed` account at first boot is tracked in [#38](https://github.com/linagora/debian-secnumcloud-1/issues/38). AppArmor (apparmor.d) is not installed.

### Options

`dev` and `test` weaken the image on purpose ([Development profiles](../security/security-design.md#development-profiles)).

`dev` has a part in each image:

- `mkosi.images/core/mkosi.profiles/dev/`: root logs in without password on the consoles (`Autologin=yes`, and a drop-in of `serial-getty@ttyS0.service` for `just vm-console`). The emergency shell opens without password (`SYSTEMD_SULOGIN_FORCE=1`). The public certificate of the dev CA (`.tls/ca`, created by `just tls`) goes to `/usr/local/share/ca-certificates`, so the image trusts `just serve-updates`. `cryptsetup-bin` is added to read the LUKS header of `/var`.
- `mkosi.initrd.conf/mkosi.profiles/dev/`: the emergency and rescue shells of the initrd run `bash` on `/dev/console`, without `sulogin`.

`test` is in `mkosi.profiles/test/` and is described in [Tests](../development/tests.md):

- output name `CCBDos-test_<version>_x86-64.raw`, so `just vm-create` does not take it for a normal image;
- `systemd.firstboot=no` on the kernel command line: autopkgtest waits for the login prompt on `ttyS0`;
- `autopkgtest@hvc1.service`: root shell on the `hvc1` virtio console, used by autopkgtest;
- account `test` with password `test` (`mkosi.postinst.chroot`), its `/home/test` created by `tmpfiles.d`;
- packages needed by the tests: `apt`, `python3`, `cryptsetup-bin`, `tpm2-tools`.

`usb` is in `mkosi.profiles/usb/` and builds the installer drive ([ADR-0017](../adr/0017-separate-workstation-installer-uki.md)):

- `ccbdos-sysinstall`, the unit that runs `ccbdos-recovery-keys` for gnome-setup, the drop-in of `systemd-sysinstall.service` that runs it, `systemd-repart` and `dosfstools` in the root (`mkosi.installer/extra/`);
- `mkosi.postoutput` runs `build-installer-image`: the drive UKI (`build-installer-uki` appends the profiles of `mkosi.installer/uki-profiles/` to the workstation UKI, then `sbsign`) and `CCBDos_<version>_x86-64.usb.raw.zst`;
- with `desktop`, the system extension `ccbdos-setup` is written to the drive ESP. It holds the polkit rule that lets gnome-setup install a system ([ADR-0026](../adr/0026-graphical-assistant-after-factory-reset.md)). gnome-setup itself is in every `desktop` image (`mkosi.profiles/desktop/mkosi.conf.d/10-gnome-setup.conf`).

### Network

Each target chooses its network daemon. `core` enables none.

- `cloudimg` and `baremetal` use `systemd-networkd`. Both profiles add the shared tree `mkosi.networkd/` with `ExtraTrees=`: `80-ethernet.network` (DHCP on every Ethernet interface) and `10-networkd.preset`, which enables `systemd-networkd`.
- `desktop` uses NetworkManager, through which GNOME configures wifi and VPN. `systemd-networkd` ships in the `systemd` package, so it stays in the image, and Debian's `90-systemd.preset` enables it. The profile ships `10-desktop-network.preset`, read first, which disables `systemd-networkd`, its sockets and `systemd-networkd-wait-online`. mkosi applies the presets (`systemctl preset-all`) after the postinstall scripts.
- `/etc` is read-only, so NetworkManager saves its connections in `/var/lib/NetworkManager/system-connections` (`[keyfile] path=` in `/usr/lib/NetworkManager/conf.d/`).

### Kernel modules

`clean.conf` removes kernel modules that a server does not need, for every target: sound (`/sound/`), sensors (`/drivers/iio/`), cameras and video (`/drivers/media/`), wifi (`/drivers/net/wireless/`) and InfiniBand (`/drivers/infiniband/`).

The `desktop` target restores all of them except InfiniBand, with its own `KernelModules=` list. mkosi reads the profile after `mkosi.conf`, and for `KernelModules=` the last matching pattern wins (see `mkosi(1)`): the positive patterns of the profile override the exclusions of `clean.conf`. The profile also installs the firmware (`firmware-iwlwifi`, `firmware-realtek`, `firmware-atheros`, `firmware-sof-signed`, `firmware-intel-sound`) and the user space services that use these drivers: `wpasupplicant`, `wireless-regdb`, `iio-sensor-proxy`.

A module excluded by `clean.conf` stays in the image when a kept module depends on it. GPU drivers keep part of `/drivers/media/`, and `nvme-rdma` keeps the RDMA core (`ib_core`, `rdma_cm`). This applies to every target.

## Image structure

| Image | Configuration | Content |
|---|---|---|
| `core` | `mkosi.images/core/` | base system shared by the disk image and the extensions (directory tree) |
| main | `mkosi.conf` | bootable disk image: kernel, systemd-boot, signed UKI |
| `devel` | `mkosi.images/devel/` | developer extension: sysext and confext `devel-config` (see [Extensions](../administration/extensions.md)) |
| `monitoring` | `mkosi.images/monitoring/` | test extension, example of [Create an extension](../development/extensions.md) |

The `core` image is built with `WithRecommends=no`: a dependency that a package only *recommends* must be listed explicitly (e.g. the `libtss2-*` libraries used by systemd for the TPM2, in `04-tpm2.conf`).

## Cleaning up

```sh
just clean
```

Deletes `mkosi.output/`, the package cache and the tools tree. The signing keys are kept.

## Next step

[Test the image in a VM](vm.md).
