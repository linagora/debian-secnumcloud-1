# Create an extension

This guide adds an extension to the image, builds it, publishes it, enables it in a VM and tests it.
[Extensions](../administration/extensions.md) explains how extensions work on the workstation (merge, signature
check, limits).

The example is the `monitoring` extension, in `mkosi.images/monitoring/` and `mkosi.images/monitoring-config/`.
It installs `prometheus-node-exporter`, a service that publishes the metrics of the machine over HTTP on port
9100.

!!! warning "Test extension"
    `monitoring` exists to test the extension mechanisms and to serve as this example. It is not meant for a
    delivered workstation: the exporter listens on every interface by default.

The example covers the usual cases of a package in an extension:

| Case | In `monitoring` | Step |
|---|---|---|
| system user | `prometheus` | [3](#3-system-users) |
| writable file in `/etc` | `/etc/default/prometheus-node-exporter` | [4](#4-etc-files) |
| `/etc` file that can be lost | `/etc/init.d/`, `/etc/logrotate.d/` | [4](#4-etc-files) |
| directory in `/var` | `/var/lib/prometheus/node-exporter` | [5](#5-directories-in-var) |
| service started at boot | `prometheus-node-exporter.service` | [6](#6-services) |

## Prerequisites

- Dev keys: `just dev-setup` ([Build and update servers](../getting-started/update-servers.md#first-time)).
- A VM installed from a `cloudimg,dev` build with the local update server
  ([Testing in a VM](../getting-started/vm.md)). Keep this VM: it receives the extension by an update.

## 1. Create the extension

An extension is a sysext, an image of `/usr` merged over the root, with a confext when it has files in `/etc`
([Extensions](../administration/extensions.md)). Start with the sysext: create its directory and two files.
`packages.conf` holds the packages, so that the confext of [step 4](#4-etc-files) installs the same ones.

The name of the directory is the name of the extension everywhere: sysupdate feature, output files
(`<name>_<version>.raw.zst`), directory on the update server. The suffix `-config` is reserved for the confext
of an extension ([step 4](#4-etc-files)). Every `just build` builds every extension of `mkosi.images/`, with
the disk image.

`mkosi.images/monitoring/mkosi.conf`:

```ini
[Include]
Include=%D/extension.conf
Include=%D/mkosi.images/monitoring/packages.conf

[Output]
Format=sysext
```

`mkosi.images/monitoring/packages.conf`:

```ini
[Content]
Packages=
        prometheus-node-exporter
```

`extension.conf` does the rest: the extension is built on core, keeps only the files that core does not have, and
is signed with the verity key of the root. `finalize-sysupdate` generates the sysupdate transfers of the extension
from `mkosi.images/*/mkosi.conf`, so nothing needs to be declared elsewhere.

## 2. Build and read the errors

```sh
just build cloudimg,dev
```

`finalize-extension-etc` checks what the packages of the extension write to `/etc`, users included. A sysext keeps
`/usr` only, so these files are lost on the workstation. The build fails and lists each file. For `monitoring`:

```text
ERROR: /etc/passwd: 'prometheus' added by a package of the bundle, without a userdb record
ERROR: /etc/group: 'prometheus' added by a package of the bundle, without a userdb record
  Run generate-userdb in mkosi.images/<bundle>/mkosi.postinst (see devel).
ERROR: /etc/default/prometheus-node-exporter, added by a package of the bundle, would be lost
  To keep it writable: 'C! /var/etc/default/prometheus-node-exporter' in 01-var-etc-monitoring.conf.
  To accept the loss: 'default/prometheus-node-exporter' and its reason in mkosi.images/monitoring/etc-drop.conf.
ERROR: /etc/systemd/system/multi-user.target.wants/prometheus-node-exporter.service, added by a package of the bundle, would be lost
  Unit enabled by the postinst: 'Upholds=prometheus-node-exporter.service' in usr/lib/systemd/system/multi-user.target.d/10-monitoring-sysext.conf (mkosi.extra of the bundle, see monitoring).
  To accept the loss: 'systemd/system/multi-user.target.wants/prometheus-node-exporter.service' and its reason in mkosi.images/monitoring/etc-drop.conf.
ERROR: /etc/init.d/prometheus-node-exporter, added by a package of the bundle, would be lost
  SysV script or link, not used with systemd: drop it.
  To accept the loss: 'init.d/prometheus-node-exporter' and its reason in mkosi.images/monitoring/etc-drop.conf.
...
ERROR: /etc/adduser.conf, added by a package of the bundle, would be lost
...
‣ [monitoring] "/work/finalize" returned non-zero exit code 1.
```

The fix depends on the kind of file:

| Error | Fix | Step |
|---|---|---|
| `/etc/passwd`, `/etc/group` | `generate-userdb` in `mkosi.postinst` | [3](#3-system-users) |
| file that an administrator changes | `C!` line in `01-var-etc-<name>.conf`, confext | [4](#4-etc-files) |
| file the workstation does not need | line in `etc-drop.conf`, with the reason | [4](#4-etc-files) |
| `systemd/system/*.wants/` | `Upholds=` drop-in, and a line in `etc-drop.conf` | [6](#6-services) |

`finalize-extension-etc` does not check `/var`: directories that a package creates there are lost without an
error ([step 5](#5-directories-in-var)).

## 3. System users

A package that creates a user writes it to `/etc/passwd`, which the sysext does not keep. `generate-userdb`
writes a userdb record per new user and group in `/usr/lib/userdb/`, read by `nss-systemd`
([System users](../administration/extensions.md#system-users)).

`mkosi.images/monitoring/mkosi.postinst`, executable (`chmod +x`):

```sh
#!/bin/bash
set -eu -o pipefail

mkosi-chroot groupmod --gid 900 prometheus
mkosi-chroot usermod --uid 900 --gid 900 prometheus
generate-userdb
```

The package creates its user at build time, with an ID that core does not use. This ID can change between
builds, when core or the packages of the extension change. Files in `/var` are kept across updates and store the
numeric ID of their owner, so after such a change they would belong to an unknown ID. Fix the ID when the user
owns files in `/var`, as `prometheus` owns `/var/lib/prometheus`, and pick one that core and the other extensions
do not use. To list the IDs in use, on the host after a build:

```sh
cut -d: -f1,3 mkosi.output/core/etc/passwd mkosi.output/core/etc/group   # users and groups of core
grep -h 'userdb: created' logs/<date>_build-docker.log                   # users and groups of the extensions
```

The build prints the records:

```text
userdb: created prometheus.user (uid=900)
userdb: created prometheus.group (gid=900)
```

## 4. `/etc` files

`/etc` stays read-only with an extension. For each `/etc` file reported in [step 2](#2-build-and-read-the-errors),
decide whether the administrator changes it (redirect it) or the workstation does not need it (drop it).
Before redirecting a file, check whether the application can do without it: an option or an environment
variable in a drop-in under `usr/lib/systemd/system/<unit>.d/`, or its state in `StateDirectory=`.

### Redirect a file the administrator changes

`prometheus-node-exporter.service` reads its options from `/etc/default/prometheus-node-exporter`
(`EnvironmentFile=`). Without this file, the service does not start. List it in
`mkosi.images/monitoring/mkosi.extra/usr/lib/tmpfiles.d/01-var-etc-monitoring.conf`:

```text
C! /var/etc/default/prometheus-node-exporter
```

Redirect the file, not `/etc/default/`: core ships this directory, so a link on it would hide its other files,
and the build refuses it.

Then add the confext `mkosi.images/monitoring-config/mkosi.conf`. A configuration extension (confext) is the
`/etc` counterpart of a sysext. Here it holds the link
`/etc/default/prometheus-node-exporter -> /var/etc/default/prometheus-node-exporter`.

```ini
[Include]
Include=%D/extension.conf
Include=%D/mkosi.images/monitoring/packages.conf

[Output]
Format=confext

[Content]
ExtraTrees=%D/mkosi.images/monitoring/mkosi.extra
```

`ExtraTrees=` gives the confext the `01-var-etc-monitoring.conf` file, which lists the links to create.
The name `<name>-config` is required: `finalize-sysupdate` puts the confext in the feature of the extension, so
`enable-feature monitoring` downloads both `monitoring` and `monitoring-config`.

The build then prints the redirection:

```text
finalize-extension-etc: /etc/default/prometheus-node-exporter -> /var/etc/default/prometheus-node-exporter
```

At boot, `systemd-tmpfiles` copies the default contents to `/var/etc/<entry>` if it is missing. The copy is
owned by root: a service running as another user needs a `z /var/etc/<entry>` line that sets the owner.

### Drop a file the workstation does not need

List it in `mkosi.images/monitoring/etc-drop.conf`, one path relative to `/etc` per line, with the reason in a
comment. A directory covers its contents.

```text
# SysV script and links: the workstation boots with systemd, which reads the unit in /usr
init.d/prometheus-node-exporter
rc0.d/K01prometheus-node-exporter
...
# logrotate is not installed: the service logs to the journal
logrotate.d/prometheus-node-exporter
```

## 5. Directories in `/var`

`prometheus-node-exporter` ships `/var/lib/prometheus/node-exporter/`, owned by `prometheus` in its
`postinst`. The sysext does not keep it. Create it at boot with a `tmpfiles.d` line, in
`mkosi.images/monitoring/mkosi.extra/usr/lib/tmpfiles.d/monitoring.conf`:

```text
d /var/lib/prometheus/node-exporter 0755 prometheus prometheus
```

`systemd-tmpfiles-setup.service` runs after the merge of the extension, so the user `prometheus` exists. A `d` line
also fixes the owner of an existing directory, for example after an ID change ([step 3](#3-system-users)).

For a directory that only the service uses, `StateDirectory=` in a drop-in of the unit is enough: systemd creates
the directory, owned by the user of the unit, when the service starts.

## 6. Services

An extension is merged after systemd has chosen the units to start at boot. `.wants/` links of an extension are not
read, and the unit stays `inactive (dead)`. Start it with an `Upholds=` drop-in on a target, in
`mkosi.images/monitoring/mkosi.extra/usr/lib/systemd/system/multi-user.target.d/10-monitoring-sysext.conf`:

```ini
[Unit]
Upholds=prometheus-node-exporter.service
```

`finalize-extension-release` sees the drop-in and adds `EXTENSION_RELOAD_MANAGER=1` to the
`extension-release` file of the extension: systemd reloads its units after the merge, then starts the service.
The build prints:

```text
finalize-extension-release : /usr/lib/extension-release.d/extension-release.monitoring_<version> : EXTENSION_RELOAD_MANAGER=1
```

Also list the `.wants/` link written by the package `postinst` in `etc-drop.conf`.

## 7. Build and check the output

```sh
just build cloudimg,dev
ls mkosi.output/monitoring mkosi.output/monitoring-config
```

Each directory holds `<name>_<version>.raw.zst`, `SHA256SUMS` and `SHA256SUMS.gpg`. Check the hash and the GPG
signature, as `systemd-sysupdate` does:

```sh
cd mkosi.output/monitoring
sha256sum -c --ignore-missing SHA256SUMS    # monitoring_<version>.raw.zst: OK
gpgv --keyring ../../mkosi.gnupg/import-pubring.pgp SHA256SUMS.gpg SHA256SUMS
cd -
```

`--ignore-missing`: `SHA256SUMS` also lists the `.dpkg-status` file, left in `mkosi.output/`.

## 8. Publish

The extension is published with the root, from the same `mkosi.output/`:

- local update server: `just serve-updates`, left running;
- VPS: `just deploy-test`, from a build made with `CCBD_UPDATE_SERVER=vps`.

The server URL is written into the image at build time: a VM installed from a `local` build only reads
`just serve-updates`. See [Build and update servers](../getting-started/update-servers.md).

## 9. Enable in the VM

Run these commands as root in the VM. The VM runs a root built before the extension existed, and the transfers of
the extension come with the new root: update the root first.

```sh
/usr/lib/systemd/systemd-sysupdate update
systemctl reboot
```

```sh
/usr/lib/systemd/systemd-sysupdate features
```

```text
ENABLED SUGGESTED FEATURE    DESCRIPTION       DOCUMENTATION
✗       ✗         monitoring Bundle monitoring -
✗       ✗         devel      Bundle devel      -
```

A feature is disabled by default: the update does not download the extension. Enable it:

```sh
/usr/lib/systemd/systemd-sysupdate enable-feature monitoring
/usr/lib/systemd/systemd-sysupdate update     # * Successfully installed update '<version>'.
systemctl reboot
```

Check each case of the example:

```sh
systemd-sysext status                           # /usr  monitoring
systemd-confext status                          # /etc  monitoring-config
getent passwd prometheus                        # prometheus:x:900:900:...
readlink /etc/default/prometheus-node-exporter  # /var/etc/default/prometheus-node-exporter
ls -ld /var/lib/prometheus/node-exporter        # owner prometheus
systemctl show -p UpheldBy prometheus-node-exporter   # UpheldBy=multi-user.target
systemctl is-active prometheus-node-exporter    # active
systemd-dissect /var/lib/extensions/monitoring.raw    # root: VERITY signed
```

The redirected file is writable. To listen on the loopback only:

```sh
echo 'ARGS="--web.listen-address=127.0.0.1:9100"' >> /etc/default/prometheus-node-exporter
systemctl restart prometheus-node-exporter
ss -ltn | grep 9100                             # 127.0.0.1:9100
```

From then on, each `systemd-sysupdate update` downloads the root and the extension at the same version.

To disable the extension, follow [Disable an extension](../administration/extensions.md#disable-an-extension).
The files in `/var` (`/var/etc/default/prometheus-node-exporter`, `/var/lib/prometheus`) are kept and used again
when the extension is enabled again.

## 10. Add a test

Add a script in `debian/tests/` and its name to the line of `debian/tests/control` that lists the extension
tests (`Restrictions: needs-root, isolation-machine, allow-stderr`). [Tests](tests.md#adding-a-test) gives the
conventions. An extension test:

1. checks that the system does not have the extension yet;
2. merges the images of the build, shared with the test VM in `/run/ccbd/current/` (`share current`);
3. applies the `tmpfiles.d` lines of the extension, which `systemd-tmpfiles-setup` reads at boot only;
4. checks each case, then removes the extension in a `trap`.

`debian/tests/bundle-monitoring`, shortened:

```sh
share current
v="$(image_version)"
mkdir -p /var/lib/extensions /var/lib/confexts
zstd -d -q "/run/ccbd/current/monitoring/monitoring_$v.raw.zst" -o /var/lib/extensions/monitoring.raw
zstd -d -q "/run/ccbd/current/monitoring-config/monitoring-config_$v.raw.zst" -o /var/lib/confexts/monitoring-config.raw
systemd-sysext refresh
systemd-confext refresh
systemd-tmpfiles --create --boot /usr/lib/tmpfiles.d/01-var-etc-monitoring.conf /usr/lib/tmpfiles.d/monitoring.conf

[ "$(getent passwd prometheus | cut -d: -f3)" = 900 ]
[ "$(readlink /etc/default/prometheus-node-exporter)" = /var/etc/default/prometheus-node-exporter ]
systemctl is-active prometheus-node-exporter
```

Run it with the other tests ([Tests](tests.md#running-the-tests)):

```sh
just build desktop,test
just test
```

## Checklist

- [ ] `mkosi.images/<name>/mkosi.conf` (`Format=sysext`) and `packages.conf`.
- [ ] Each user of the extension has a userdb record (`mkosi.postinst`, `generate-userdb`); fixed ID if it owns
      persistent files.
- [ ] Each `/etc` file is redirected (`01-var-etc-<name>.conf` and confext `<name>-config`) or dropped
      with its reason (`etc-drop.conf`).
- [ ] Each directory in `/var` is created by a `tmpfiles.d` line or `StateDirectory=`.
- [ ] Each service starts through `Upholds=`, not a `.wants/` link.
- [ ] The build passes, `SHA256SUMS` and its signature check.
- [ ] In the VM: enabled, merged, service active; then disabled.
- [ ] A test in `debian/tests/`, listed in `control`, passes with `just test`.
- [ ] The extension is in the table of [Extensions](../administration/extensions.md) and in
      [Image contents](../getting-started/image-contents.md) (`just packages`).

## Common errors

| Symptom | Cause | Fix |
|---|---|---|
| `ERROR: /etc/passwd: '<user>' ... without a userdb record` | no `mkosi.postinst` running `generate-userdb` | [step 3](#3-system-users) |
| `ERROR: /etc/<file> ... would be lost` | file neither redirected nor dropped | [step 4](#4-etc-files) |
| feature missing from `systemd-sysupdate features` | the VM runs a root built before the extension | update the root and reboot first |
| service `inactive (dead)` after reboot | `.wants/` link instead of `Upholds=` | [step 6](#6-services) |
| `/var/lib/<x>` missing or owned by a numeric ID with no user name | directory in `/var` not recreated | [step 5](#5-directories-in-var) |
