# Build and update servers

Everything can run on your own machine: build in Docker, VM in libvirt, local update server.
Two remote servers are used on top of that:

- the TELECOM Nancy build server (`ccbd`) is the reference build machine: same hardware, same tools, same
  package mirror for everyone, so results do not depend on each developer's machine;
- the update server on the VPS checks that A/B updates also work from a remote HTTPS server, as they will
  for a real machine.

Pick a build location (local or `ccbd`) and an update server (local or VPS). The update server is written into
the image at build time: `CCBD_UPDATE_SERVER=local` (default) or `CCBD_UPDATE_SERVER=vps`.

| | Local update server | VPS update server |
|---|---|---|
| Local build | [1](#1-local-build-local-update-server) | [3](#3-local-build-vps-update-server) |
| Build on `ccbd` (school VPN) | [2](#2-build-on-ccbd-local-update-server) | [4](#4-build-on-ccbd-vps-update-server) |

A VM only accepts updates signed by the keys of the build it was installed from: keep the same build location
for the first image and its updates.

The `dev` profile is required with the local update server only: its certificate is signed by the dev CA, which only
`dev` images trust. The VPS has a Let's Encrypt certificate, trusted by every image, so any target works with or
without `dev`. Without `dev`, the image is closer to a release; with `dev`, the initrd keeps an emergency shell.

## First time

### Every machine

```sh
just dev-setup        # dev keys: mkosi.key/.crt (verity, Secure Boot), mkosi.gnupg/ (SHA256SUMS), .tls/ (dev CA)
```

The host firewall must accept TCP 8443 on `virbr0` (local update server). On NixOS:
`networking.firewall.interfaces.virbr0.allowedTCPPorts = [ 8443 ];`.

### Build on `ccbd`

Conditions: school VPN connected, an account on `ccbd` with your SSH key authorized (or your own build server, see
[Building the image](build.md#prerequisites)) and this entry in `~/.ssh/config`:

```
Host ccbd
    HostName 193.50.40.75
    User <login>
```

```sh
just genkey srv       # verity and Secure Boot key, created on ccbd (one per build location)
just gpgkey srv       # copy of the local GPG key on ccbd
just tls srv          # copy of the dev CA certificate on ccbd
```

### VPS update server

Conditions: an SSH key for the upload account, authorized on the VPS by its administrator, and an alias in
`~/.ssh/config`. The account can only run rsync in `test/<machine>/` (no shell, no port forwarding).

```sh
ssh-keygen -t ed25519 -f ~/.ssh/ccbdos-test -C "ccbdos-test@$(hostname)"
# send ~/.ssh/ccbdos-test.pub to the VPS administrator, with your machine name
```

```
Host ccbdos-test
    HostName 51.195.222.221
    User ccbdos-test
    IdentityFile ~/.ssh/ccbdos-test
    IdentitiesOnly yes
```

!!! warning "SSH alias in the Justfile"
    `just deploy-test` runs rsync through the SSH alias set in the `Justfile`: `publish_test := "ccbdos-test"`
    (and `publish := "ccbdos-release"` for releases). If your `Host` entry or key has another name, change
    these lines, otherwise the upload is refused.

Test:

```sh
echo test > /tmp/t.txt && rsync /tmp/t.txt ccbdos-test:
curl https://51.195.222.221/ccbdos/test/<machine>/t.txt     # test
```

## 1. Local build, local update server

```sh
just build cloudimg,dev               # version N
just vm-create no-firstboot
just build cloudimg,dev               # version N+1, the VM keeps running
just serve-updates                    # keep it running (Ctrl-C to stop)
```

In the VM (`just vm-ssh`):

```sh
/usr/lib/systemd/systemd-sysupdate update
systemctl reboot
```

## 2. Build on `ccbd`, local update server

```sh
just build cloudimg,dev srv           # version N
just fetch
just vm-create no-firstboot
just build cloudimg,dev srv           # version N+1
just fetch
just serve-updates
```

In the VM: same commands as in 1.

## 3. Local build, VPS update server

```sh
CCBD_UPDATE_SERVER=vps just build cloudimg         # version N
just deploy-test
just vm-create no-firstboot
CCBD_UPDATE_SERVER=vps just build cloudimg         # version N+1
just deploy-test
```

In the VM: same commands as in 1. `CCBD_UPDATE_SERVER=vps` can go in `.env` instead.

`just deploy-test` uploads the build in `mkosi.output/` to `test/<machine>/`. It refuses a build that does not point
to this directory (built without `CCBD_UPDATE_SERVER=vps`) or whose `SHA256SUMS` is not signed by your dev GPG key.
Each upload replaces the whole directory: it holds one target at a time, so a VM of another target no longer finds
its update. These builds are signed by dev keys: testing a release is described in
[Updates](../administration/updates.md#test-a-release).

## 4. Build on `ccbd`, VPS update server

The upload goes from your machine: `ccbd` needs no access to the VPS.

```sh
CCBD_UPDATE_SERVER=vps just build cloudimg srv     # version N
just fetch
just deploy-test
just vm-create no-firstboot
CCBD_UPDATE_SERVER=vps just build cloudimg srv     # version N+1
just fetch
just deploy-test
```

In the VM: same commands as in 1.

## Extensions

In the VM, with any of the four setups:

```sh
/usr/lib/systemd/systemd-sysupdate enable-feature devel
/usr/lib/systemd/systemd-sysupdate update
systemctl reboot
systemd-sysext status                 # devel
```

## Releases

Published versions are built and uploaded from the publishing workstation only, with the release keys:
see [Updates](../administration/updates.md) and [Key management](../administration/keys.md).
