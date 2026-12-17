# Tests

The image is tested with [autopkgtest](https://manpages.debian.org/autopkgtest), the Debian tool that boots a VM, runs scripts in it and reports `PASS`, `FAIL` or `SKIP`.

!!! warning
    The `test` profile adds a root shell on the `hvc1` virtio console and an account with a known password. Never deliver an image built with it.

## Prerequisites

```sh
sudo apt install autopkgtest qemu-system-x86 qemu-utils ovmf swtpm
```

`/dev/kvm` must be writable by the user.

### Without the Debian packages

On NixOS and other distributions, `autopkgtest`, `swtpm` and the Secure Boot OVMF firmware are missing or not at their Debian paths. Run `just test` in a Debian container instead. Build the container image once:

```sh
docker build -t ccbdos-autopkgtest - <<'EOF'
FROM debian:trixie
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        autopkgtest qemu-system-x86 qemu-utils ovmf swtpm swtpm-tools just python3 ca-certificates zstd \
    && rm -rf /var/lib/apt/lists/*
EOF
```

Then, from the repository, after `just build desktop,test`:

```sh
docker run --rm -it --device /dev/kvm --group-add "$(stat -c %g /dev/kvm)" \
    --user "$(id -u):$(id -g)" -e HOME=/tmp/home -v "$PWD":/work -w /work \
    ccbdos-autopkgtest bash -c 'mkdir -p "$HOME" && just test'
```

The container runs with your uid and the group of `/dev/kvm`, so the logs in `logs/autopkgtest/` belong to you. The qcow2 that `just test` writes under `$HOME` is removed with the container.

`just test-all` does not work in this container: it builds with Docker, which the container does not have. For the [A/B update](#ab-update) test, run the builds and `just test-keep` on the host, and only `just test` in the container:

```sh
just build desktop,test
just test-keep
just build desktop,test
# then the docker run command above
rm -rf test-previous
```

Remove `test-previous/` afterwards, as `just test-all` does: while it holds a different version, `just test` tests that version instead of the last build.

## Running the tests

```sh
just build desktop,test
just test
```

The target is `desktop`: autopkgtest shares a directory with the VM over 9p, which the cloud kernel does not include. The target comes before `test`, which overrides the output name (`CCBDos-test_*`). Do not add `dev`: its autologin hides the login prompt autopkgtest waits for on `ttyS0` before it uses the root shell on `hvc1`.

`just test` converts the image to qcow2 and runs `tests/autopkgtest/autopkgtest.sh`. autopkgtest works on a temporary overlay and leaves the qcow2 unchanged. `tests/autopkgtest/qemu.sh` starts QEMU with Secure Boot firmware in setup mode and an emulated TPM2. The disk overlay, UEFI variables and TPM state are new at each run.

Results are in `logs/autopkgtest/<date>/`. The exit code is not zero when a test fails or is skipped.

The directory of the build is also shared with the VM, read only, so that tests can use the extensions (`devel`, `monitoring`). Writing an extension test: [Create an extension](extensions.md#10-add-a-test).

### A/B update

`ab-update` needs two versions. Without them it is skipped. `just test-all` builds both, runs every test and removes `test-previous/`.

!!! note
    `just test-all` runs locally only, not on the build server (`srv`): it builds with Docker and boots a VM with `/dev/kvm`.

The same steps one by one:

```sh
just build desktop,test   # version N
just test-keep            # copies it to test-previous/
just build desktop,test   # version N+1
just test                 # boots N, updates to N+1, goes back to N
```

### Emergency mode

`uki-emergency` only checks that the boot entry exists: in `emergency.target` the autopkgtest shell is not started. Check the boot by hand with a `dev` image:

1. `just build desktop,dev`, then `just vm-create no-firstboot`.
2. Select "Boot into Emergency Mode" in the boot menu.
3. `systemctl is-system-running` prints `maintenance`.

### Installer entries

`installer-entries` checks that `bootctl list` has no `Live System` or `Install CCBDos` entry, and `ab-update` checks it again after the update. The test image is built without `usb`. On a workstation installed from the drive, check it by hand: `just build desktop,usb`, `just vm-usb`, install, then `bootctl list` on the installed system ([Installation](../installation/index.md#test-in-a-vm)).

## Tests that reboot

Add `needs-reboot` to the `Restrictions` of the test. `/tmp/autopkgtest-reboot <mark>` stops the script, reboots the VM and runs the script again with `AUTOPKGTEST_REBOOT_MARK=<mark>`. Keep state in `/var` or in `$AUTOPKGTEST_ARTIFACTS`. A test that changes the system for the next ones also needs `breaks-testbed`.

## Adding a test

1. Write an executable script in `debian/tests/` (`chmod +x`). It fails on a non-zero exit code or on any output to stderr.
2. Add its name to `Tests` in `debian/tests/control`.
3. Add the packages it needs to `mkosi.profiles/test/mkosi.conf`: the root is read-only, so apt cannot install them in the VM ([ADR-0003](../adr/0003-test-dependencies-in-image.md)).

Template, based on `debian/tests/readonly-etc`:

```sh
#!/bin/sh
set -eu
# Property checked, in one line (comments in French in the repository)

# Print the values used by the checks: they are in the log when the test fails
target=$(readlink /etc/hosts)
echo "/etc/hosts -> $target"

# Each check fails the test through set -e
[ "$target" = /var/etc/hosts ]

# Expected failure: test it with if, and print why on stdout
if touch /etc/test-etc 2>/dev/null; then echo "/etc is writable"; exit 1; fi
```
