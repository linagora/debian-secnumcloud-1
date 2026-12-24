# Key management

| Keys | Where | Created by | Used for |
|---|---|---|---|
| Dev keys: `mkosi.key`, `mkosi.crt`, `mkosi.gnupg/`, `.tls/` | each developer machine, never copied | `just dev-setup` | dev builds, `just serve-updates`, `just deploy-test` |
| Release keys: `release/` | publishing workstation, offline backup | `just release-keys` | `just release`, `just deploy` |
| SSH keys `~/.ssh/ccbdos-release`, `~/.ssh/ccbdos-test` | publishing workstation / each developer machine | `ssh-keygen` | upload to the update server only |

Release keys: verity and Secure Boot (`release/mkosi.key`, `mkosi.crt`), GPG key signing `SHA256SUMS`
(`release/mkosi.gnupg/`, public key shipped in the image). The update server holds no signing key.
See [ADR-0012](../adr/0012-update-server-release-keys.md).
Unlock keys of the encrypted partitions: TPM2 enrollment, recovery key, removal of a slot.

## Keys of a volume

`systemd-repart` creates `/var` and `/home` as two LUKS2 volumes, at the installation or at the first boot of a raw image ([Partitions](../installation/partition-schemes.md)). LUKS2 stores the key that encrypts
the data (the volume key) in keyslots. Each slot holds a copy of the volume key, protected by one
unlock method. Each volume has its own slots, so its own recovery key.

| Slot type | Unlocks | Created by |
|---|---|---|
| `tpm2` | at each boot, in the initrd, without input | `systemd-repart` (`Encrypt=tpm2`) |
| `recovery` | when the TPM2 refuses: typed on the console | the installer ([ADR-0023](../adr/0023-recovery-keys-at-installation.md)) or the first boot after a factory reset ([ADR-0025](../adr/0025-recovery-keys-after-factory-reset.md)), which show it once, or the administrator with `systemd-cryptenroll` |

The TPM2 slot is sealed to PCR 7 (Secure Boot state and keys) and to the PCR 11 policy signed by
`mkosi.key` ([ADR-0009](../adr/0009-tpm2-pcr-policy.md)). The TPM2 refuses the key if Secure Boot is
disabled, if its keys change, or if the boot entry is a recovery entry ([Recovery](recovery.md)).
The console then asks for the recovery key.

The commands below use `/var`. For the `/home` partition, replace `CCBDos-var` with `CCBDos-home`.
They run as root on the machine. `systemd-cryptenroll` reads the public key of `mkosi.key` and the
PCR 11 signature from `/run/systemd/tpm2-pcr-public-key.pem` and `/run/systemd/tpm2-pcr-signature.json`,
placed there at boot.

```sh
dev=/dev/disk/by-partlabel/CCBDos-var
```

## List the slots

```sh
systemd-cryptenroll "$dev"
```

Expected result, once a recovery key is added:

```text
SLOT TYPE
   0 tpm2
   1 recovery
```

In a `dev` image, `cryptsetup` (package `cryptsetup-bin`) shows the PCRs of the TPM2 slot:

```sh
cryptsetup luksDump "$dev" 2>&1 | grep -E 'systemd-tpm2|tpm2-hash-pcrs|tpm2-pubkey-pcrs'
```

The token details are printed by the systemd plugin of `cryptsetup` on the error output, hence `2>&1`.
They come before the token line. Expected result:

```text
    tpm2-hash-pcrs:   7
    tpm2-pubkey-pcrs: 11
  0: systemd-tpm2
```

`tpm2-hash-pcrs` lists the PCRs bound to their value at enrollment. `tpm2-pubkey-pcrs` lists the PCRs
bound to the signed policy. Without `tpm2-pubkey-pcrs: 11`, the slot was enrolled without the public key:
any UKI with the same Secure Boot state unlocks it.

## Add a recovery key

The installer adds one to each volume. After a factory reset, or with a raw image, the first boot does it, in gnome-setup (`desktop`) or on the console.
Use this command if a volume has a TPM2 slot only, for example a VM created with `just vm-create no-firstboot`.
The TPM2 unlocks the volume, then `systemd-cryptenroll` adds a slot with a generated key.

```sh
systemd-cryptenroll --unlock-tpm2-device=auto --recovery-key "$dev"
```

Expected result: the key is printed once, as 8 groups of 8 letters, followed by
`New recovery key enrolled as key slot <n>.` Store the key outside the machine.
`systemd-cryptenroll "$dev"` lists a `recovery` slot.

!!! warning
    Without a recovery key, a change of PCR 7 (firmware update, new Secure Boot keys) makes the volume
    unreadable. The only way out is a factory reset, which erases `/var` and `/home`.

## Replace the recovery key

Use it when the recovery key is lost, or may have been read by someone else. The TPM2 must still unlock
the volume.

```sh
systemd-cryptenroll --unlock-tpm2-device=auto --recovery-key --wipe-slot=recovery "$dev"
```

`systemd-cryptenroll` adds the new slot first, then wipes the old `recovery` slots only if the
enrollment succeeded. The new slot is never wiped.

Expected result: a new key is printed, then `New recovery key enrolled as key slot <new>.` and
`Wiped slot <old>.` `systemd-cryptenroll "$dev"` lists one `recovery` slot, at the new index.

## Enroll the TPM2 again

Needed after a change of PCR 7: firmware update, update of the Secure Boot db or dbx, enrollment of the
production Secure Boot keys. At the next boot, the TPM2 refuses and the console asks for the recovery key.
Once the system is up, check that the public key of `mkosi.key` and the PCR 11 signature are present:

```sh
ls /run/systemd/tpm2-pcr-public-key.pem /run/systemd/tpm2-pcr-signature.json
```

Expected result: both files are listed. If one is missing, do not enroll. Without the public key, the
new slot is bound to PCR 7 only, without error. Without the signature, the enrollment is not checked
against the current state.

Replace the TPM2 slot:

```sh
systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 --wipe-slot=tpm2 "$dev"
```

`systemd-cryptenroll` asks for a current key: type the recovery key. `--tpm2-pcrs=7` is required: without
it, the new slot is bound to no fixed PCR. The PCR 11 policy is added from the public key in
`/run/systemd/`. Before writing the slot, `systemd-cryptenroll` checks that the signature in
`/run/systemd/tpm2-pcr-signature.json` unlocks it in the current state.

If PCR 7 has not changed, the policy is the same as the current slot: `systemd-cryptenroll` answers
`This PCR set is already enrolled, executing no operation.` and keeps the slot.

Expected result: `systemd-cryptenroll "$dev"` lists one `tpm2` slot, bound to PCR 7 and PCR 11
([List the slots](#list-the-slots)). After a reboot, `/var` opens without input:

```sh
journalctl -b | grep -E 'Finished systemd-cryptsetup@var|Please enter'
```

Only the `Finished systemd-cryptsetup@var.service` line is expected.

## Remove a slot

Use it for a slot that should not be there, or whose key may be known by someone else.
Check first that another slot still unlocks the volume. `systemd-cryptenroll` only refuses to wipe every
slot: it does not check that the remaining ones work.

```sh
systemd-cryptenroll "$dev"                      # note the index of the slot
systemd-cryptenroll --wipe-slot=<index> "$dev"
```

Expected result: `Wiped slot <index>.` No key is asked. The slot is no longer listed.

Wiping a slot does not change the volume key. Someone who read it while the volume was open (as root on
the running machine, for example) can still decrypt a copy of the disk. Changing the volume key means
re-encrypting the volume (`cryptsetup reencrypt`), which is not covered here.

## Not covered

- Home directories created by `systemd-homed` (`--storage=luks`) are unlocked by the user password, not by
  these slots.
- FIDO2 keys (YubiKey) as an unlock method: [YubiKey](yubikey.md).
- Build keys (`mkosi.key`, the GPG key of `SHA256SUMS`): [Build](../getting-started/build.md).
