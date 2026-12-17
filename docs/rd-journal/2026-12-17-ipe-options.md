# 2026-12-17: IPE options for execution control, tested

- **Author**: raphael
- **Related issue**: #126
- **Outcome**: TODO (set with the `result:` label of #126 once both options are tested)

## Goal

The R&D entry of 2026-12-11 on IMA appraisal (branch `feat/104-ima-appraisal`) rejects two IPE options on paper: strict IPE, and IPE for kernel loading with `noexec` mounts. This entry tests both on the image, to support or correct that choice.

IPE (Integrity Policy Enforcement) is a Linux security module. It allows or denies an operation according to the volume a file comes from. Kernel documentation: <https://docs.kernel.org/admin-guide/LSM/ipe.html>.

## Experiment

### Strict IPE

Environment: `baremetal,test` image built on the build server, kernel `7.3.8+deb14-amd64`, systemd 262.2-1, VM started by `just test` (Secure Boot, TPM2, kernel lockdown active).

Policy: the one of [ADR-0013](../adr/0013-ipe-policy-delivery.md), generated at build by `publish-ipe` and loaded at boot by `ipe-policy.service`. For `EXECUTE` (also `KMODULE` and `FIRMWARE`):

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

TODO: branch `feat/126-ipe-kernel-noexec`, from `main`.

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

TODO.

## Cause

### Strict IPE

IPE evaluates `execve` (`BPRM_CHECK`), `mmap` with `PROT_EXEC` (`MMAP`) and `mprotect` to `PROT_EXEC` (`MPROTECT`) as the same operation, `op=EXECUTE`. Anonymous memory has no file (`path=?`), so no property can match it and the default action applies. A policy that refuses unsigned files therefore also refuses JIT code. IPE properties have no negation, so no rule can allow anonymous memory alone.

A `memfd` is a file on an internal tmpfs, not on a dm-verity volume. The `memfd` fallback that LLVM uses on strict W^X systems is refused like any unsigned file.

`ld.so` and `LD_PRELOAD` map the file themselves instead of calling `execve`. IPE catches them at the `MMAP` hook.

`sh script.sh` runs: the interpreter reads the script as data and never asks the kernel to execute it.

GNOME Shell needs anonymous executable memory from its start: the JavaScript engine of `gjs` and Mesa `llvmpipe` generate code at run time. The IMA appraisal entry of 2026-12-11 counts 77 such regions in a running `gnome-shell`. Under strict IPE, the login screen dies and is started again in a loop, without a visible error. Strict IPE is therefore not usable on the `desktop` image as long as GNOME Shell runs a JIT.

## Next steps

- Test IPE for kernel loading with `noexec` mounts (`feat/126-ipe-kernel-noexec`).
- Link this entry from the IMA appraisal entry of 2026-12-11, in place of "evaluated on paper".
