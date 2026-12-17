# 2026-12-17: IPE options for execution control, tested

- **Author**: raphael
- **Related issue**: #126
- **Outcome**: Partially works
- **Code**: not merged, kept on two branches: [`feat/126-ipe-strict`](https://github.com/linagora/debian-secnumcloud-1/tree/feat/126-ipe-strict) and [`feat/126-ipe-kernel-noexec`](https://github.com/linagora/debian-secnumcloud-1/tree/feat/126-ipe-kernel-noexec)

## Goal

The R&D entry of 2026-12-11 on IMA appraisal (branch `feat/104-ima-appraisal`) rejects two IPE options on paper: strict IPE, and IPE for kernel loading with `noexec` mounts. This entry tests both on the image, to support or correct that choice.

IPE (Integrity Policy Enforcement) is a Linux security module. It allows or denies an operation according to the volume a file comes from. Kernel documentation: <https://docs.kernel.org/admin-guide/LSM/ipe.html>.

The code of each option stays on its branch and is not merged into `main`:

- `feat/126-ipe-strict`: `mkosi.sandbox/usr/bin/publish-ipe` (policy generated and signed at build), `/usr/lib/ccbdos/ipe-load` and `ipe-policy.service` (policy loaded at boot), `debian/tests/ipe-strict`, ADR-0013 and the R&D entry of 2026-12-09;
- `feat/126-ipe-kernel-noexec`: the same loading code with the kernel policy, `/usr/lib/ccbdos/ipe/noexec-setup` and `debian/tests/ipe-kernel-noexec`.

## Experiment

### Strict IPE

Environment: `baremetal,test` image built on the build server, kernel `7.3.8+deb14-amd64`, systemd 262.2-1, VM started by `just test` (Secure Boot, TPM2, kernel lockdown active).

Policy: the one of [ADR-0013](https://github.com/linagora/debian-secnumcloud-1/blob/feat/126-ipe-strict/docs/adr/0013-ipe-policy-delivery.md) (branch `feat/126-ipe-strict`), generated at build by `publish-ipe` and loaded at boot by `ipe-policy.service`. For `EXECUTE` (also `KMODULE` and `FIRMWARE`):

```text
DEFAULT op=EXECUTE action=DENY
op=EXECUTE boot_verified=TRUE action=ALLOW
op=EXECUTE dmverity_roothash=sha256:<roothash> action=ALLOW
op=EXECUTE dmverity_signature=TRUE action=ALLOW
```

The test `debian/tests/ipe-strict` runs every case in audit mode (`enforce=0`, control), then in enforce mode, then restores the boot mode. The cases are those of `debian/tests/ima-appraisal`, so that both mechanisms can be compared. Anonymous memory is tested with a short machine code function (`mov eax, 42; ret`) run from Python:

- `mmap` with `PROT_READ | PROT_WRITE | PROT_EXEC`;
- `mmap` read-write, copy of the code, then `mprotect` read-execute, as JIT compilers do.

A GNOME session was then checked by hand on a `desktop,test` image started with `just vm-create no-firstboot`. With the GDM login screen displayed, `enforce` was set to `1` from an SSH root shell.

### IPE for kernel loading, `noexec` for files

Environment: `desktop,test` image 26.1217.154634 built on the build server, branch `feat/126-ipe-kernel-noexec` (from `main`), same kernel and systemd, VM started by `just test`.

Policy, generated at build by the same `publish-ipe` and loaded at boot. The image boots in enforce mode:

```text
DEFAULT action=ALLOW
DEFAULT op=KMODULE action=DENY
op=KMODULE boot_verified=TRUE action=ALLOW
op=KMODULE dmverity_roothash=sha256:<roothash> action=ALLOW
op=KMODULE dmverity_signature=TRUE action=ALLOW
DEFAULT op=FIRMWARE action=DENY
op=FIRMWARE boot_verified=TRUE action=ALLOW
op=FIRMWARE dmverity_roothash=sha256:<roothash> action=ALLOW
op=FIRMWARE dmverity_signature=TRUE action=ALLOW
DEFAULT op=KEXEC_IMAGE action=DENY
DEFAULT op=KEXEC_INITRAMFS action=DENY
```

How it works. The policy allows every operation by default (`DEFAULT action=ALLOW`), so `EXECUTE` is never checked by IPE. Only the operations where the kernel itself loads code are restricted:

- `KMODULE`: a kernel module loaded by `insmod` or `modprobe`;
- `FIRMWARE`: a firmware file requested by a driver;
- `KEXEC_IMAGE`, `KEXEC_INITRAMFS`: a kernel and initramfs loaded by `kexec` to replace the running kernel without going through the firmware and Secure Boot.

For these operations, IPE checks the volume of the file as for strict IPE: the initrd (`boot_verified`), the booted root (`dmverity_roothash`) or a signed extension (`dmverity_signature`). `kexec` is always denied: the image updates through systemd-boot, never through `kexec`.

Execution of files is left to the mount options. `noexec` is a per-mount flag: the kernel refuses to run a file of that mount (`execve`) and to map it as executable (`mmap` with `PROT_EXEC`). The root is read-only and dm-verity protected, so it keeps `exec`; every writable mount gets `noexec`. Two other paths create executable files outside the mounts, and each has its own setting.

Execution is left to three settings, applied at run time by `/usr/lib/ccbdos/ipe/noexec-setup` (`test` profile):

- `mount -o remount,noexec` on every writable mount, except `autofs` trigger points (the file system mounted behind them is handled) and FUSE mounts, which cannot be remounted;
- `vm.memfd_noexec=2`: `memfd_create` is refused unless the caller asks for a non-executable `memfd` (`MFD_NOEXEC_SEAL`). A `memfd` is an anonymous file in memory, which a program can fill and then run with `execve` (`/proc/self/fd/<n>`). The value cannot be lowered until reboot;
- `kernel.unprivileged_userns_clone=0` (Debian kernel setting): only root can create a user namespace. In a user namespace of its own, an unprivileged account gets `CAP_SYS_ADMIN` over its own mounts and can mount a new tmpfs without `noexec`.

They are not applied at boot because autopkgtest runs its tests from `/tmp`.

The test `debian/tests/ipe-kernel-noexec` runs every case as a control, then after `noexec-setup`. The module case uses `dummy.ko.xz`, a Debian module signed by Debian, copied to `/var/tmp` and loaded with `insmod`. Kernel lockdown accepts it: it only checks the module signature.

## Outcome

### Strict IPE

Every case runs in audit mode. In enforce mode:

| Case | Result | IPE hook |
|---|---|---|
| Copy of `/usr/bin/true` in `/tmp`, `/dev/shm`, `/var/tmp` | Denied | `BPRM_CHECK` |
| Script with shebang run directly (`./script.sh`) | Denied | `BPRM_CHECK` |
| Same copy started through `ld.so` | Denied | `MMAP` |
| `/usr/bin/true` written into a `memfd`, then `execv` | Denied | `BPRM_CHECK` |
| `LD_PRELOAD` of a copy of `libz.so.1` | Denied | `MMAP` |
| Anonymous memory, `mmap` RWX | Denied | `MMAP` |
| Anonymous memory, `mmap` RW then `mprotect` RX | Denied | `MPROTECT` |
| `/usr/bin/true` | Allowed | |
| `sh script.sh` | Allowed | |

Audit records of the denials (`journalctl -b -g IPE_ACCESS`):

```text
IPE_ACCESS ipe_op=EXECUTE ipe_hook=BPRM_CHECK enforcing=1 pid=1321 comm="ipe-strict" path="/tmp/unsigned" dev="tmpfs" ino=124 rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MMAP enforcing=1 pid=1325 comm="ld-linux-x86-64" path="/var/tmp/ipe-strict/unsigned" dev="dm-1" ino=262153 rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=BPRM_CHECK enforcing=1 pid=1326 comm="python3" path=2F6D656D66643A78202864656C6574656429 dev="tmpfs" ino=32 rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MMAP enforcing=1 pid=1327 comm="true" path="/var/tmp/ipe-strict/unsigned.so" dev="dm-1" ino=262158 rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MMAP enforcing=1 pid=1329 comm="python3" path=? dev=? ino=? rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MPROTECT enforcing=1 pid=1330 comm="python3" path=? dev=? ino=? rule="DEFAULT op=EXECUTE action=DENY"
```

The `memfd` path is hex-encoded by the audit subsystem: it reads `/memfd:x (deleted)`.

GNOME in enforce mode: the screen turns black at once, and no session can be opened. Denials in the next three seconds, grouped by process:

```text
      6 ipe_hook=MMAP "gnome-shell"
      6 ipe_hook=MMAP "gnome-session-i"
      6 ipe_hook=MMAP "gnome-session"
      2 ipe_hook=MMAP "gjs"
      1 ipe_hook=MPROTECT "gnome-shell"
```

```text
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MPROTECT enforcing=1 pid=1447 comm="gnome-shell" path=? dev=? ino=? rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MMAP enforcing=1 pid=1657 comm="gjs" path=? dev=? ino=? rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MMAP enforcing=1 pid=2218 comm="gnome-session" path=? dev=? ino=? rule="DEFAULT op=EXECUTE action=DENY"
IPE_ACCESS ipe_op=EXECUTE ipe_hook=MMAP enforcing=1 pid=2257 comm="gnome-shell" path=? dev=? ino=? rule="DEFAULT op=EXECUTE action=DENY"
```

Every denial is on anonymous memory (`path=?`). The running `gnome-shell` of the login screen (pid 1447) is refused an `mprotect` to executable. New `gnome-session` and `gnome-shell` processes then start every second (pids 2218 to 2574), and each is refused an executable `mmap` of anonymous memory. No `gnome-shell` of the `test` account runs, and `systemctl --failed` lists no new unit.

### IPE for kernel loading, `noexec` for files

The whole autopkgtest suite passes with this policy in enforce mode from boot: boot, desktop session, signed bundles, A/B layout, factory reset.

| Case | Control | After | Stopped by |
|---|---|---|---|
| `modprobe dummy` (module from the root) | allowed | allowed | |
| `insmod` of the copy in `/var/tmp` (IPE in enforce mode) | allowed in audit mode | denied | IPE, `KERNEL_READ` hook |
| Copy of `/usr/bin/true` in `/tmp`, `/dev/shm`, `/var/tmp`, `/root` | allowed | denied | `noexec`, at `execve` |
| Script with shebang run directly | allowed | denied | `noexec`, at `execve` |
| Same copy started through `ld.so` | allowed | denied | `noexec`, at `mmap` |
| `memfd` then `execv` | allowed | denied | `vm.memfd_noexec`, at `memfd_create` |
| `LD_PRELOAD` of a copy of `libz.so.1` | allowed | denied | `noexec`, at `mmap` |
| tmpfs mounted in a user namespace by the `test` account, binary run from it | allowed | denied | `unprivileged_userns_clone`, at `unshare` |
| tmpfs mounted by root in a new mount namespace, binary run from it | allowed | allowed | |
| Anonymous memory, `mmap` RWX and `mprotect` RX | allowed | allowed | |
| `/usr/bin/true`, `sh script.sh` | allowed | allowed | |

No case of `FIRMWARE`, `KEXEC_IMAGE` or `KEXEC_INITRAMFS` was tested.

The module denial:

```text
IPE_ACCESS ipe_op=KMODULE ipe_hook=KERNEL_READ enforcing=1 pid=1435 comm="insmod" path="/var/tmp/ipe-noexec/dummy.ko.xz" dev="dm-1" ino=262173 rule="DEFAULT op=KMODULE action=DENY"
```

File denials leave no `IPE_ACCESS` record and no audit record: they come from the mount flags and from `memfd_create`, not from a security module. Only the `memfd` refusal is logged, by the kernel, as for `dbus-broker` below.

After `noexec-setup`, every writable mount has `noexec`, except one:

```text
/run/user/60578/doc fuse.portal rw,nosuid,nodev,relatime,user_id=60578,group_id=983
-rwsr-xr-x 1 root root 43336 Sep 13 06:42 /usr/bin/fusermount3
```

`/run/user/<uid>/doc` is the document portal of the user session (`xdg-document-portal`, a FUSE file system). `mount -o remount,noexec` fails on it: `mount` looks for a `portal` helper. `fusermount3` is setuid root.

GNOME session, checked by hand on the same image started with `just vm-create no-firstboot`:

- with `noexec-setup` applied before login, the `test` account cannot open a session: GDM goes back to the user list. `dbus-broker` (system and user bus) is refused `memfd_create`:

    ```text
    kernel: dbus-broker[1771]: memfd_create() requires MFD_NOEXEC_SEAL with vm.memfd_noexec=2
    dbus-broker-launch[1753]: ERROR misc_memfd @ ../src/util/misc.c +98: Permission denied
    ```

- after a reboot, with `noexec` on every writable mount and `kernel.unprivileged_userns_clone=0` but without `vm.memfd_noexec`, the session opens. GNOME Shell, Settings and Files work, and `systemctl --failed` lists no unit. `gnome-shell` maps `libgallium-26.3.2-2.so` (Mesa `llvmpipe`) and has 44 anonymous executable regions, 66 after opening the applications. No `IPE_ACCESS` denial and no `orcexec.*` file;
- `/run/user/<uid>` of the session, mounted at login after the remount, has no `noexec`:

    ```text
    /run/user/1000 tmpfs
    /run/user/1000/doc fuse.portal
    ```

## Cause

### Strict IPE

IPE evaluates `execve` (`BPRM_CHECK`), `mmap` with `PROT_EXEC` (`MMAP`) and `mprotect` to `PROT_EXEC` (`MPROTECT`) as the same operation, `op=EXECUTE`. Anonymous memory has no file (`path=?`), so no property can match it and the default action applies. A policy that refuses unsigned files therefore also refuses JIT code. IPE properties have no negation, so no rule can allow anonymous memory alone.

A `memfd` is a file on an internal tmpfs, not on a dm-verity volume. The `memfd` fallback that LLVM uses on strict W^X systems is refused like any unsigned file.

`ld.so` and `LD_PRELOAD` map the file themselves instead of calling `execve`. IPE catches them at the `MMAP` hook.

`sh script.sh` runs: the interpreter reads the script as data and never asks the kernel to execute it.

GNOME Shell needs anonymous executable memory from its start: the JavaScript engine of `gjs` and Mesa `llvmpipe` generate code at run time. The IMA appraisal entry of 2026-12-11 counts 77 such regions in a running `gnome-shell`. Under strict IPE, the login screen dies and is started again in a loop, without a visible error. Strict IPE is therefore not usable on the `desktop` image as long as GNOME Shell runs a JIT.

### IPE for kernel loading, `noexec` for files

The `KMODULE` rules work without the `EXECUTE` ones. `kmod` loads a module with `finit_module` on the file, so IPE sees the file (`KERNEL_READ` hook) and its volume. The modules of the root match `dmverity_roothash`, the copy in `/var/tmp` matches no rule. IPE adds a check that lockdown does not make: lockdown accepts any module signed by Debian, IPE only the modules of the booted root.

`noexec` refuses `execve` (`EACCES`) and any `mmap` with `PROT_EXEC` (`EPERM`) of a file on the mount. `ld.so` and `LD_PRELOAD` map the file with `mmap`, so they are stopped as well, as under strict IPE. Anonymous memory has no file and no mount, so `noexec` never applies to it: JIT code runs, which is the point of this option.

`vm.memfd_noexec=2` stops the `memfd` path one step earlier than strict IPE: `memfd_create` itself fails, since Python asks for no seal. The user namespace restriction stops the path of a new tmpfs: `unshare -U` fails for the `test` account, so it never gets the right to mount. Root keeps that right, which is why its tmpfs still runs files.

Limits of this option:

- a file runs because of where it is, not because of its content: the only cryptographic check is dm-verity on the root;
- root can mount a tmpfs without `noexec` and run any file from it;
- `vm.memfd_noexec=2` breaks D-Bus: `dbus-broker` creates `memfd` without `MFD_NOEXEC_SEAL`. The value `1` only seals `memfd` created without flags: a program can still ask for `MFD_EXEC`. The `memfd` path therefore stays open on the desktop;
- systemd-logind mounts `/run/user/<uid>` at each login without `noexec`. A remount at run time does not cover it; it needs a change to how logind mounts it, not tested;
- a FUSE mount escapes the remount. `fusermount3` being setuid, a non-root account can mount its own FUSE file system without `noexec`, if it can run a FUSE daemon from `/usr` (for example written in Python or `gjs`). Not tested;
- `noexec` must be set on each writable mount, including those created later. One mount without it reopens execution;
- interpreted scripts (`sh script.sh`) are not covered, as with IMA and strict IPE.

### Comparison

Results of this entry, and of the IMA appraisal entry of 2026-12-11 for the same cases:

| Case | Strict IPE | IPE kernel + `noexec` | IMA appraisal |
|---|---|---|---|
| Unsigned binary in a writable directory | denied | denied | denied |
| `ld.so`, `LD_PRELOAD` | denied | denied | denied |
| `memfd` then `execve` | denied | denied, but `memfd_noexec=2` breaks D-Bus | denied |
| Anonymous executable memory (JIT) | denied | allowed | allowed |
| GNOME session | does not start | works without `memfd_noexec` | works, ORC denied |
| Module copied out of the root | denied | denied | not tested |
| What allows a file to run | its volume (dm-verity) | its mount | its signature (`security.ima`) |
| Gaps found | none for files | `memfd`, `/run/user/<uid>`, FUSE, root tmpfs | policy loaded after boot, `_ima` keyring created by user space |

## Next steps

- Find how to mount `/run/user/<uid>` with `noexec`, and check whether `dbus-broker` can work with `vm.memfd_noexec=2`.
- Play audio or video with `noexec` active, to see whether ORC (GStreamer) falls back without errors.
- Test the FUSE path: a non-root account mounting a FUSE file system without `noexec` through `fusermount3`.
- Link this entry from the IMA appraisal entry of 2026-12-11, in place of "evaluated on paper".
