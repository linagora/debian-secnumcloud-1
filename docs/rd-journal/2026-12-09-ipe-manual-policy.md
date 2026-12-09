# 2026-12-09: IPE policy loaded by hand

- **Author**: raphael
- **Related issue**: #76
- **Outcome**: Works

## Goal

Check that IPE (Integrity Policy Enforcement, a kernel security module) works on the image: only code from the verified root and from signed system extensions (sysext) may run.

## Experiment

- `baremetal` VM, Debian forky kernel, systemd 262.2-1, Secure Boot on (`bootctl status`: `enabled (user)`).
- Policy written by hand, with the root hash of the VM (`roothash=` in `/proc/cmdline`):

```text
policy_name=ccbdos policy_version=0.1.0
DEFAULT action=ALLOW
DEFAULT op=EXECUTE action=DENY
op=EXECUTE boot_verified=TRUE action=ALLOW
op=EXECUTE dmverity_roothash=sha256:<roothash> action=ALLOW
op=EXECUTE dmverity_signature=TRUE action=ALLOW
```

- Signed on the host with the development key (the key never goes into the VM):

```sh
openssl smime -sign -in ccbdos.pol -signer mkosi.crt -inkey mkosi.key \
  -noattr -nodetach -binary -outform der -out ccbdos.p7s
```

- Loaded in the VM, in audit mode (denials are logged, not applied):

```sh
echo 0 > /sys/kernel/security/ipe/enforce
cat ccbdos.p7s > /sys/kernel/security/ipe/new_policy
echo -n 1 > /sys/kernel/security/ipe/policies/ccbdos/active
```

- Tests: a binary copied to `/var/tmp`, the `devel` bundle merged with `systemd-sysext refresh`, then the same tests in enforce mode (`echo 1 > /sys/kernel/security/ipe/enforce`).

## Outcome

- IPE is active in the Debian kernel: `ipe` is listed in `/sys/kernel/security/lsm`. No custom kernel is needed.
- The signed policy is accepted.
- Files of the root (`dev="dm-0"`) match the `dmverity_roothash` rule.
- `/var/tmp/true` hits `DEFAULT op=EXECUTE action=DENY`:

```text
IPE_ACCESS ipe_op=EXECUTE ipe_hook=BPRM_CHECK enforcing=0 comm="bash" path="/var/tmp/true" dev="vda8" rule="DEFAULT op=EXECUTE action=DENY"
```

- In enforce mode:

| Test | Result |
|---|---|
| `/var/tmp/true` | Denied, exit code 126 |
| `/var/tmp/x.sh` (script with shebang) | Denied, exit code 126 |
| `sh /var/tmp/x.sh` | Runs |
| Binaries of `/usr` | Run |
| `strace` from the `devel` bundle | Runs |

## Cause

- **Root**: the kernel checks it against `roothash=`, which is part of the signed UKI. The signature partition `root-verity-sig` is not given to the kernel (no `root_hash_sig_key_desc` in `dmsetup table`), so the root does not match `dmverity_signature`. It is allowed by its hash.
- **Bundles**: `systemd-sysext` gives the signature to the kernel (`root_hash_sig_key_desc` is present). The kernel checks it with the platform keyring, which holds the Secure Boot `db` certificates, `mkosi.crt` included. Bundles match `dmverity_signature=TRUE`.
- **Policy signature**: also checked with the platform keyring.
- **`sh script.sh`**: the script is read as data by the interpreter, not executed. IPE does not see it.

## Next steps

- Generate and load the policy at build and boot: [ADR-0013](../adr/0013-ipe-policy-delivery.md), done in #76 ([IPE](../security/ipe.md)).
- Test GNOME Shell (JIT of `gjs`) in enforce mode on a `desktop` image.
- Document the limit on interpreted scripts in [IPE](../security/ipe.md).
