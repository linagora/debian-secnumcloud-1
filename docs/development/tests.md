# Tests

The image is tested with [autopkgtest](https://manpages.debian.org/autopkgtest), the Debian tool that boots a VM, runs scripts in it and reports `PASS`, `FAIL` or `SKIP`.

!!! warning
    The `test` profile adds a root shell on the `hvc1` virtio console and an account with a known password. Never deliver an image built with it.

## Prerequisites

```sh
sudo apt install autopkgtest qemu-system-x86 qemu-utils ovmf swtpm
```

`/dev/kvm` must be writable by the user.

## Running the tests

```sh
just build baremetal,test
just test
```

The target is `baremetal`: autopkgtest shares a directory with the VM over 9p, which the cloud kernel does not include. The target comes before `test`, which overrides the output name (`CCBDos-test_*`). Do not add `dev`: its autologin hides the login prompt autopkgtest waits for on `ttyS0` before it uses the root shell on `hvc1`.

`just test` converts the image to qcow2 and runs `tests/autopkgtest/autopkgtest.sh`. autopkgtest works on a temporary overlay and leaves the qcow2 unchanged. `tests/autopkgtest/qemu.sh` starts QEMU with Secure Boot firmware in setup mode and an emulated TPM2. The disk overlay, UEFI variables and TPM state are new at each run.

Results are in `logs/autopkgtest/<date>/`. The exit code is not zero when a test fails or is skipped.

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
