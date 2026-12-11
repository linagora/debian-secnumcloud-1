# 2026-12-11: Secure Boot db change and TPM2 unlock of /var

- **Author**: crocogab
- **Related issue**: #57
- **Outcome**: Works

## Goal

Verify that adding a certificate to the Secure Boot database (`db`) changes PCR 7 and prevents the TPM2 from unlocking `/var`.
The TPM2 slot is bound to PCR 7 and to the PCR 11 policy signed by `mkosi.key` ([ADR-0009](../adr/0009-tpm2-pcr-policy.md)).

## Experiment

Tested in a `desktop` VM with OVMF, an emulated TPM2 (`swtpm`), systemd 262.2 and kernel 7.3.6. systemd-boot enrolled the project keys at first boot.

1. On the host, generate a temporary test certificate in DER format (required by the OVMF enrollment menu):

    ```sh
    d=$(mktemp -d)
    openssl req -x509 -newkey rsa:2048 -nodes -days 30 \
        -subj "/CN=Secure Boot db test" \
        -keyout "$d/test-db.key" -outform DER -out "$d/test-db.cer"
    ```

2. In the VM, record the initial measurements and enroll a recovery key while TPM2 unlock still works:

    ```sh
    dev=/dev/disk/by-partlabel/CCBDos-var
    db=/sys/firmware/efi/efivars/db-d719b2cb-3d3a-4596-a3bc-dad00e67656f
    systemd-analyze pcrs 7 11
    wc -c "$db"
    systemd-cryptenroll --unlock-tpm2-device=auto --recovery-key "$dev"
    ```

3. Transfer `test-db.cer` to the VM, copy it to the ESP, and reboot to firmware setup:

    ```sh
    cp /path/to/test-db.cer "$(bootctl -p)/"
    systemctl reboot --firmware-setup
    ```

4. In OVMF, switch Secure Boot to Custom Mode and enroll the certificate under `Custom Secure Boot Options` > `DB Options` > `Enroll Signature`. Commit and reset.
5. At the initrd prompt, use the recovery key, then repeat the measurements from step 2.

## Outcome

TPM2 unlock failed with this `systemd-cryptsetup` message; the recovery key unlocked `/var` and boot continued:

```text
TPM policy does not match current system state. Either system has been tampered with or policy out-of-date: Operation not permitted
```

| Measurement | Before | After |
|---|---|---|
| Secure Boot | `enabled (user)` | `enabled (user)` |
| PCR 7 | `036c290b97eaa545e99cee458f1a47bf24c07ad124b488bd1eb768993ec8806f` | `dbb20d00835ca486db4dde3627973399fea063cfbf1809d0a9fca57bee253812` |
| PCR 11 | `a82afb3b3e0338fa225d795b81a67c78c484e705e30f51929b7724f2c9df3cb4` | unchanged |
| `db` size | 787 bytes | 1628 bytes |

The PCR values matched across two VMs built with the same firmware, keys and UKI. The added certificate accounts for the entire 841-byte increase in `db` (797-byte certificate, 28-byte `EFI_SIGNATURE_LIST` header and 16-byte owner GUID).

One recovery-key entry detail: the initrd console uses US QWERTY, regardless of the installed system keymap. Enter the key with its dashes; on AZERTY, the dash key sends `6`. After three incorrect attempts, press Enter in emergency mode to restart the unlock prompt. Sending the key from the VM host with `virsh send-key` also worked; use the VM name and key-file path for your setup, and keep the recovery key private.

## Cause

The firmware measures Secure Boot variables, including `db`, into PCR 7. Adding a certificate changes `db` and therefore PCR 7, so the TPM2 policy no longer matches. PCR 11, which measures the UKI, stayed unchanged.

## Next steps

- Consider documenting the initrd keymap and recovery-key dash behavior in [Key management](../administration/keys.md).
- Test [enrolling the TPM2 again](../administration/keys.md#enroll-the-tpm2-again) after a real `db` change, and whether deleting the certificate restores the original PCR 7 value.
