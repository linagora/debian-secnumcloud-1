# IPE

IPE (Integrity Policy Enforcement) is a Linux security module. It allows a file to run according to where it comes from, not its path. The Debian kernel enables it: `ipe` is listed in `/sys/kernel/security/lsm`. Decision: [ADR-0013](../adr/0013-ipe-policy-delivery.md).

## Policy

Only three sources may run code, load a kernel module or load a firmware:

| Source | IPE property |
|---|---|
| The initrd, inside the signed UKI | `boot_verified=TRUE` |
| The root of the booted version | `dmverity_roothash=sha256:<root hash>` |
| Signed bundles (sysext) | `dmverity_signature=TRUE` |

Everything else is denied: a binary in `/var`, `/tmp` or a home cannot run.

The root is allowed by its hash because the kernel never sees the root signature: it checks the root against `roothash=`, which is part of the signed UKI. Bundles are allowed by their signature: `systemd-sysext` gives it to the kernel, which checks it with the Secure Boot `db` certificates.

## Build

`publish-ipe` (run by `mkosi.postoutput`):

1. writes the root hash into the policy;
2. signs it with `mkosi.key`;
3. copies it to `/ipe/<IMAGE_ID>_<IMAGE_VERSION>.ipe.p7s` on the ESP of the disk image;
4. adds it to `SHA256SUMS` and signs `SHA256SUMS` again.

The policy is also published as `<output>.ipe.p7s`. `25-ipe.transfer` downloads it with each A/B update.

## Boot

`ipe-policy.service` runs `/usr/lib/ccbdos/ipe-load` before `sysinit.target`. The script loads the policy of the booted version and checks that it holds the `roothash=` of the command line. The service is required by `boot-complete.target`: if it fails after an update, the new version is not marked good and systemd-boot goes back to the previous one.

## Audit and enforce

The image boots with `ipe.enforce=0`: denials are logged but not applied. Enforce mode will be the default once the denials are fixed.

```sh
cat /sys/kernel/security/ipe/enforce                   # 0: audit, 1: enforce
cat /sys/kernel/security/ipe/policies/ccbdos/active    # 1: policy loaded
journalctl -b | grep IPE_ACCESS | grep -v ALLOW        # denials
```

## Not covered

- **Interpreted scripts.** `sh script.sh` or `python3 script.py` runs: the interpreter reads the script as data, IPE only checks executed files. A script run directly (`./script.sh`) is denied.
- **Root can switch enforce off** by writing `0` to `/sys/kernel/security/ipe/enforce`.
- **No policy loaded means no control**: IPE allows everything until a policy is active.
