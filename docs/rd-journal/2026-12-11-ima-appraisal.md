# 2026-12-11: IMA appraisal instead of IPE for execution control

- **Author**: TODO
- **Related issue**: #104
- **Outcome**: Works

## Goal

Requirement SEC-03 asks that only code from the verified `/usr` and from signed extensions runs. The image must also keep anonymous executable memory: memory that a process allocates and makes executable at run time, without a file behind it. JIT compilers need it: Mesa `llvmpipe` (software rendering of GNOME Shell in a VM without 3D), the JavaScript engines of `gjs` (GNOME Shell), WebKitGTK, Firefox, ...

The goal is a configuration that refuses every file that is not signed, wherever it is written, and leaves anonymous executable memory allowed. Interpreters (`python3 script.py`) are out of scope: they will only be allowed to run in containers, which another part of the project may handles.

## Why IPE alone does not fit

IPE (Integrity Policy Enforcement) is a Linux Security Module that allows or denies execution according to where a file comes from: the initramfs (`boot_verified`), a dm-verity volume with a signed root hash (`dmverity_signature`), or an fs-verity file. Kernel documentation: <https://docs.kernel.org/admin-guide/LSM/ipe.html>.

IPE puts `execve`, `mmap(PROT_EXEC)` and `mprotect(PROT_EXEC)` under one operation, `op=EXECUTE`. Anonymous memory has no file, so no property matches it and IPE applies the default action of `op=EXECUTE`. The documentation says so: "IPE cannot verify the integrity of anonymous executable memory". Properties have no negation and none describes anonymous memory or a mount point. `dmverity_signature=FALSE` is true for an unsigned file and for anonymous memory alike.

An IPE policy therefore either refuses both or allows both. The options below were evaluated on paper. None was run on the image.

| Option | Policy | Why it was not kept |
|---|---|---|
| Strict IPE | `DEFAULT op=EXECUTE action=DENY`, then allow `boot_verified` and `dmverity_signature` | Matches SEC-03 word for word, but refuses all anonymous executable memory. Each JIT user would have to be fixed: `JSC_useJIT=false` for WebKitGTK, Firefox preferences, virgl instead of `llvmpipe`. Not known for `gjs`. The `memfd` fallback that LLVM added for strict W^X systems does not help: a `memfd` file is not on a dm-verity volume, so IPE refuses it too. |
| IPE for kernel loading, `noexec` for files | IPE strict on `KMODULE` and `KEXEC_*`, `DEFAULT action=ALLOW` for `EXECUTE`. `noexec` on every writable mount, `vm.memfd_noexec=2`, unprivileged user namespaces restricted | Executed files are not verified cryptographically: a file runs because it sits on a mount without `noexec`, whatever its content. The only signature check is dm-verity on `/usr`, which protects the partition, not each executed file. One writable mount without `noexec` opens a gap. A user namespace can mount a new tmpfs without `noexec` if the restriction is missing. |
| IPE in permissive mode | Strict policy with `ipe.enforce=0`: denials are logged, nothing is blocked | A way to list what needs anonymous executable memory, not a target. |
| Patched IPE | A new property that matches anonymous memory | Needs a custom kernel instead of the Debian one. |

Other mechanisms were also considered:

| Mechanism | Why it was not kept |
|---|---|
| AppArmor full system policy (apparmor.d) | Path-based: a file under `/usr/**` is trusted whatever its content. Unconfined processes are not covered. Experimental in apparmor.d. |
| BPF LSM program | Kernel code to write and maintain, loaded by an early service. Trusts a device, not a signature. |
| `fapolicyd` | User space daemon: if it stops, pending accesses are allowed. |
| SELinux | Has a permission for anonymous executable memory (`execmem`), but replacing AppArmor is out of scope. |

Few hardened systems use IPE. Azure Linux with OS Guard is the only public one found: IPE allows binaries from dm-verity volumes only. Its documentation says IPE runs in audit mode during the preview, the policy is not published, and AKS stopped producing new images on 2026-12-10. No IPE use was found in the documentation of Bottlerocket, Talos, Flatcar or ParticleOS. The IPE documentation says it "works best in fixed-function devices".

## Experiment

IMA (Integrity Measurement Architecture) is the file integrity subsystem of the kernel. In appraisal mode, it refuses to execute, or to map as executable, a file whose signature is missing or invalid. The signature is stored in the extended attribute `security.ima` of each file. IMA only checks files: anonymous memory has no file, so IMA does not see it.

Environment: `desktop,test` image built in Docker, kernel `7.3.6+deb14-amd64`, systemd 262.2, `ima-evm-utils` 1.5, VM started by `just test` (Secure Boot, TPM2).

Build (`test` profile only):

- `mkosi.sandbox/usr/bin/finalize-ima-sign`, last step of `mkosi.finalize`, signs every file of the tree with `evmctl ima_sign` and the verity key `mkosi.key`. It writes the certificate in DER form to `/usr/lib/ccbdos/ima/ima.der`. A file changed after this step would lose its signature.
- Writing `security.ima` needs `CAP_SYS_ADMIN` in the initial namespace. The Docker build runs mkosi as root and works. The server build runs mkosi without root and cannot sign.
- `systemd-repart` and `mkfs.ext4` keep `security.ima` in the root partition.

Activation at run time, by `/usr/lib/ccbdos/ima/ima-setup`:

1. create the `_ima` keyring in the session keyring and add `ima.der`;
2. lock the keyring: `keyctl restrict_keyring <id> asymmetric builtin_trusted`. From then on, a key can only be added if it is signed by the key built into the Debian kernel. A restriction cannot be removed;
3. load the policy:

    ```text
    appraise func=BPRM_CHECK appraise_type=imasig
    appraise func=MMAP_CHECK mask=MAY_EXEC appraise_type=imasig
    ```

    `BPRM_CHECK` covers `execve`. `MMAP_CHECK` with `MAY_EXEC` covers `mmap` and `mprotect` of a file as executable;
4. run `/usr/bin/true`: IMA looks up `_ima` from this process and keeps that keyring.

The test `debian/tests/ima-appraisal` runs every case before activation, as a control, then again after activation.

## Outcome

| Case | Before | After |
|---|---|---|
| Unsigned copy of `/usr/bin/true` in `/tmp`, `/dev/shm`, `/var/tmp` | allowed | refused |
| Same copy started through `ld.so` | allowed | refused |
| `/usr/bin/true` written into a `memfd`, then `execv` | allowed | refused |
| `LD_PRELOAD` of an unsigned copy of `libz.so.1` | allowed | refused |
| Signed copy with one byte appended | allowed | refused |
| Signed copy, unchanged (`cp --preserve=xattr`) | allowed | allowed |
| `/usr/bin/true` | allowed | allowed |
| Anonymous memory: `mmap` RWX, then `mmap` RW and `mprotect` RX, code run | allowed | allowed |
| Key generated in the VM added to `_ima` by root | | refused |
| Second `_ima` keyring with that key, binary signed with it | | refused |
| `/sys/kernel/security/ima/policy` after loading | | absent: the policy cannot be written again |
| Units failed after activation | | none added |

The key generated in the VM is refused with `add_key: Required key not available`: the restriction looks for the signer of the key in the built-in keyring and does not find it. The full autopkgtest suite passes on the same build.

A GNOME session was then checked by hand. The `desktop,test` image was started with `just vm-create no-firstboot`, `ima-setup` was run as root, then the `test` account logged in through GDM:

- the session works and `systemctl --failed` lists no unit;
- `gnome-shell` maps `libgallium-26.2.8-2.so` (Mesa, `llvmpipe` software rendering) and has 77 anonymous executable regions (`r-xp 00000000 00:00 0` in `/proc/<pid>/maps`): its JIT code runs under the policy;
- IMA refused three files, all from `gst-plugin-scan` (GStreamer):

```text
op=appraise_data cause=IMA-signature-required comm="gst-plugin-scan" name="/run/user/1000/orcexec.SGR4Ob" dev="tmpfs"
op=appraise_data cause=IMA-signature-required comm="gst-plugin-scan" name="/home/test/orcexec.2tktfU" dev="dm-1"
op=appraise_data cause=IMA-signature-required comm="gst-plugin-scan" name="/tmp/orcexec.YDQ2Be" dev="tmpfs"
```

IMA refusals are audit records: `journalctl -b -g appraise_data` shows them, `journalctl -k` does not.

## Cause

IMA appraises files only. Anonymous memory has no file, so it is never appraised: the JIT case works without any exception in the policy. A `memfd` is a file on an internal tmpfs without `security.ima`, so it is refused like any unsigned file.

ORC, the run-time compiler used by GStreamer, does not use anonymous memory. It writes its code to a temporary file (`orcexec.*` in `$XDG_RUNTIME_DIR`, `$HOME`, then `/tmp`) and maps that file as executable. A writable file that becomes executable is exactly what the policy refuses, so the three refusals are expected. ORC is expected to fall back to its C implementation when it cannot map code (to check: audio and video playback).

The signature covers the content. The modified copy is refused even though it keeps the attribute. The unchanged copy is accepted: it is the same signed binary as in `/usr`. Only a process with `CAP_SYS_ADMIN` can write `security.ima`, so a user cannot carry a signature over to a copy.

The locked keyring refuses a key that the Debian kernel key did not sign, root included.

Limits of this setup:

- the policy is loaded after boot: files run before it are not checked;
- signed binaries of the image can still be used for other purposes, and interpreters are not covered (handled by the container work);
- the `_ima` keyring is created by user space. If it is not locked early enough, root can add a key;
- the build needs root.

## IPE alongside IMA

IMA covers execution. IPE can still restrict what the kernel loads, with its trust anchored in kernel keyrings that user space cannot change:

```text
policy_name=ccbdos policy_version=0.1.0
DEFAULT action=ALLOW
DEFAULT op=KMODULE action=DENY
op=KMODULE boot_verified=TRUE action=ALLOW
op=KMODULE dmverity_signature=TRUE action=ALLOW
DEFAULT op=KEXEC_IMAGE action=DENY
DEFAULT op=KEXEC_INITRAMFS action=DENY
```

With Secure Boot, the kernel lockdown already requires signed modules and kexec images, but any image signed by Debian passes, including an old vulnerable one placed outside `/usr`. This policy only accepts modules from the initramfs or from the verified root.

To check before integration:

- the Debian kernel has no IPE boot policy. A policy is loaded through `/sys/kernel/security/ipe/new_policy`, signed in PKCS#7 by a key the kernel trusts. `mkosi.crt` is enrolled in the UEFI `db` by `SecureBootAutoEnroll`, so it should be in the platform keyring, if the image kernel accepts that keyring for IPE policies;
- `dmverity_signature=TRUE` requires the kernel to check the root hash signature itself;
- IMA can also appraise modules and kexec images (`MODULE_CHECK`, `KEXEC_KERNEL_CHECK`). IPE adds a second check that does not depend on the `_ima` keyring.

If JIT users can later be removed, `op=EXECUTE` can move to `DENY` in this same policy.

## Next steps

- Load the key, the lock and the policy from the initrd, before the first file runs.
- Sign the bundles, and check `security.ima` on the `/usr` overlay of `systemd-sysext`.
- Use a dedicated IMA key, kept in `release/` for release builds.
- Run the other tests with IMA active: autopkgtest runs its scripts from `/tmp`, which are not signed.
- Find a way to sign on the build server, or build IMA images in Docker only.
- Check that GStreamer playback works when ORC is refused. If the refusals are only noise, set `ORC_CODE=backup` in the session environment so that ORC does not try to compile.
- Test the IPE policy above.
- Write the ADR "IMA appraisal for execution, IPE for kernel loading", a deviation from the wording of SEC-03.
