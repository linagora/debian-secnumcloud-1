# Updates

Installed machines update with `systemd-sysupdate` (A/B slots: root, verity, signature, UKI) from the project update
server, written into the image at build time: `https://51.195.222.221/ccbdos/images/<target>/`.

## Update a machine

```sh
/usr/lib/systemd/systemd-sysupdate check-new
/usr/lib/systemd/systemd-sysupdate update
systemctl reboot
```

Debian ships no `updatectl` ([ADR-0010](../adr/0010-systemd-from-debian.md)). The new version boots from the other
slot; after three failed boots, systemd-boot goes back to the previous one.

## Publish a version

On the publishing workstation (release keys in `release/`, [ADR-0012](../adr/0012-update-server-release-keys.md)).

The upload needs an SSH key for the `ccbdos-release` account, authorized on the VPS by its administrator. It exists
on the publishing workstation only:

```sh
ssh-keygen -t ed25519 -f ~/.ssh/ccbdos-release -C "ccbdos-release@$(hostname)"
# send ~/.ssh/ccbdos-release.pub to the VPS administrator
```

```
Host ccbdos-release
    HostName 51.195.222.221
    User ccbdos-release
    IdentityFile ~/.ssh/ccbdos-release
    IdentitiesOnly yes
```

Test: `rsync ccbdos-release:` lists the `images/` directory of the server, without asking for a password.
`just deploy` uses this alias (`publish := "ccbdos-release"` in the `Justfile`).

```sh
just release cloudimg      # build signed by the release keys, pointing to the project server
just deploy cloudimg       # publish root, verity, signature, UKI and extensions (account ccbdos-release)
```

`just deploy` refuses a `dev` build, a build of another target and a `SHA256SUMS` not signed by the release key.

## Test an update from the server

Dev builds choose their update server at build time with `CCBD_UPDATE_SERVER`:

- `local` (default): `just build <target>,dev`, then `just serve-updates` serves the build on the libvirt network
  (`dev` required: only `dev` images trust the dev CA of this server);
- `vps`: `CCBD_UPDATE_SERVER=vps just build <target>`, with or without `dev`, then `just deploy-test` (account
  `ccbdos-test`, one SSH key per developer machine, directory `test/<machine>/`).

The URL is fixed in the image: a VM follows the server of the build it runs, and switches to the other one after an
update to a build made for it. Commands for each setup: [Build and update servers](../getting-started/update-servers.md).

## Test a release

`just deploy-test` publishes builds signed by dev keys: it does not test the release keys nor `just deploy`. A release
is tested by publishing it to `images/<target>/`, on the publishing workstation, while no installed machine depends
on that directory:

```sh
just release cloudimg          # version N
just deploy cloudimg
just vm-create no-firstboot
just release cloudimg          # version N+1
just deploy cloudimg
```

In the VM (`just vm-ssh`): the commands of [Update a machine](#update-a-machine), then
`grep IMAGE_VERSION /etc/os-release` shows N+1. Things to check:

- TLS: a release image has no dev CA and must accept the Let's Encrypt certificate of the server;
- the initrd has no emergency shell: a VM that does not boot cannot be inspected;
- a dev VM does not update from `images/`, a release VM does not update from `test/`.

## Server accounts

`ccbdos-release` and `ccbdos-test` log in with a key only, have no terminal nor port forwarding, and can only run
rsync inside their directory (`rrsync` forced in `/etc/ssh/authorized_keys/<account>`).
