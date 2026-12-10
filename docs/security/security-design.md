# Security design

This page describes what the workstation protects, against whom, and which part of the image does it. It follows the structure of the [security model of apparmor.d](https://apparmor.pujol.io/security/) (reference R4 of the specification): ecosystem, threat model, security model, implementation. Each change to the image is tied to this page (rule RG-02 of the specification).

The priority is the chain of trust from power-on to the session, and the theft of the workstation.

| Version | Date | Describes `main` at |
|---|---|---|
| 1 | 2026-12-07 | [`63ee99f`](https://github.com/linagora/debian-secnumcloud-1/commit/63ee99f1e358e3dd9621998e969df013304ccb81) (merge of #30) |
| 1.1 | 2026-12-07 | [`5dc72d0`](https://github.com/linagora/debian-secnumcloud-1/commit/5dc72d05599526130fe8e5169582e281aa295312) (merge of #36) |

## Ecosystem

The workstation is a dedicated, hardened machine used by one administrator to connect to SecNumCloud qualified infrastructures. SecNumCloud requires administrators to work from such machines.

- **User**: one administrator per workstation. Shared workstations are out of scope.
- **Use**: remote administration (SSH, web consoles) from a GNOME session. No general-purpose use.
- **Hardware**: x86_64 laptops or desktops with UEFI Secure Boot and a TPM 2.0.
- **Operating system**: an immutable Debian image built with mkosi. Every workstation runs the image that was built and signed; the workstation keeps its own state apart from it.
- **Lifecycle**: the image is installed from a USB drive holding the signed image ([ADR-0016](../adr/0016-usb-installer-uki-profiles.md), [ADR-0015](../adr/0015-separate-workstation-installer-uki.md)), then replaced as a whole by A/B updates. Nothing is installed or changed by hand on the workstation (rule RG-01).

## Threat model

| Attacker | Access | Goals | Examples |
|---|---|---|---|
| Thief | Physical, workstation powered off | Read data, credentials, SSH keys | Stolen laptop; disk removed and read on another machine |
| Physical attacker | Physical, short access, workstation left unattended | Make the workstation run attacker code, then let the administrator use it | Boot another system; modify the disk or the ESP; reset the firmware |
| Network attacker | Network, no account | Run code on the workstation, intercept sessions | Exposed service; malicious update server |
| Local attacker | Code running as the administrator or as a service | Persist across reboots, gain root, hide | Malicious tool or extension; exploited browser |

Out of scope:

- attacks on the firmware or the hardware themselves (malicious firmware, hardware implants, DMA without IOMMU protection, side channels);
- an attacker who knows the administrator's credentials and has the workstation or the YubiKey;
- the security of the administered infrastructures and of the connection to them;
- compliance and general hardening measures (project 2);
- AppArmor confinement (SEC-01, SEC-02): removed from this project, LINAGORA will add it back later.

## Security model

### Trust boundaries

| Trusted | Not trusted |
|---|---|
| UEFI firmware and its Secure Boot keys | The ESP (not encrypted, not integrity-protected) |
| The signing keys of the project (`mkosi.key`) | The `/var` partition, read from the disk |
| The signed image: `systemd-boot`, the UKI, the root partition | The network |
| The TPM 2.0 | Removable devices |

The boundary is the signature: what the firmware, `systemd-boot` and systemd accept is what the signing key produced. Everything written on the workstation is untrusted until it is checked.

### Rules

1. The firmware only starts code signed with the project keys (Secure Boot).
2. The system only mounts a root partition whose dm-verity root hash is signed.
3. The system is read-only: `/usr` and `/etc` cannot be changed on the workstation, even by root.
4. The only writable area is `/var`. It holds data and state, never code that is run at boot.
5. The image holds no secret and no identifier specific to a machine.
6. Data at rest is encrypted, and unlocked automatically only if the boot chain was not altered (TPM2).
7. The session is opened without a password, with an encrypted home and a YubiKey.
8. Only code from the verified `/usr` and from signed extensions runs (IPE).

## Implementation

| Rule | Component | Covers | Status |
|---|---|---|---|
| 1 | Secure Boot, signed `systemd-boot` and UKI | Physical attacker booting modified code | Done in VM (PRI-01); key enrollment on hardware not covered |
| 2, 3 | Signed dm-verity root, read-only `/etc` | Physical attacker modifying the disk, local attacker persisting in the system | Done |
| 4 | `/var` partition, created at first boot | Separates state from the image | Partial: `/var` is not encrypted yet (KEY-01), and nothing prevents running code from it (SEC-03) |
| 5 | Per-machine identity | Two workstations never share keys or identifiers | Done |
| 6 | LUKS2 with TPM2 and recovery key, see [Data at rest](#data-at-rest) | Thief reading the disk | Decided ([ADR-0008](../adr/0008-encryption-scope.md)), not implemented (KEY-01) |
| 7 | systemd-homed, FIDO2 | Thief reading the home directory; stolen password | Planned (AUT-01, FID-02) |
| 8 | Signed extensions, IPE | Local attacker running or installing code | Planned (EXT-01, SEC-03) |

- `/var` is a LUKS2 volume. The initrd opens it with the TPM2 (`/etc/crypttab` of the initrd) and mounts it (`x-initrd.mount` entry in the `/etc/fstab` of the root, [ADR-0013](../adr/0013-var-mount-in-fstab.md)), so the links to `/var/etc` work from the very start of the system.
- `/root` is a bind mount of `/var/roothome`. `/home` is a bind mount of `/var/home`, or a dedicated partition with the separate home scheme (see [Partition schemes](../installation/partition-schemes.md)).
- The system journal is persistent and limited to 1 GB.
- The partition is declared with `FactoryReset=yes`. A factory reset erases it and recreates it empty at the next boot, which brings the machine back to the state of the image.
- 
### Boot chain

TODO

### Disk layout

| Partition | Size | Content | Protection |
|---|---|---|---|
| ESP | 512 MB | `systemd-boot` and the UKI | Signatures checked by the firmware; the partition itself is not protected |
| `root` | 3 GB | The operating system (ext4) | Read-only, verified by dm-verity |
| `root-verity` | 128 MB | dm-verity hash tree of `root` | Used for verification |
| `root-verity-sig` | Small | Signature of the root hash | Signed with the project key |
| `var` | Rest of the disk (at least 1 GB) | Machine state: `/var`, `/home`, `/root`, mutable `/etc` entries | Writable, LUKS2 sealed to the TPM2 |

The first four partitions are produced by the build (`mkosi.repart/`). `systemd-repart` creates `var` on the target disk at first boot (`usr/lib/repart.d/40-var.conf`). The root size is fixed to leave room for a second root slot (A/B updates).

### Data at rest

[ADR-0008](../adr/0008-encryption-scope.md) sets what is encrypted. Everything specific to the workstation is encrypted. The public image stays in clear, protected by Secure Boot and dm-verity.

| Volume | Encrypted | Unlocked by |
|---|---|---|
| ESP | No | Read by the firmware; the UKI it holds is signed |
| Root A and B, verity, signature | No: public image, no secret | Checked by dm-verity |
| `/var` | LUKS2 | TPM2 in the initrd, without input; recovery key as fallback |
| `/home` (`home-separe` scheme) | LUKS2 | Same as `/var` |
| Home of each account | LUKS2 image managed by `systemd-homed` | User credentials at login (password, then YubiKey) |

The root is not encrypted, unlike the wording of section 3.3 of the specification: its content is public, and `systemd-sysupdate` cannot write to an encrypted slot. The TPM2 releases the key only if PCR 7 (Secure Boot state and keys) is unchanged and PCR 11 (the UKI) carries a signature by the project key, see [ADR-0009](../adr/0009-tpm2-pcr-policy.md).

The image includes `cryptsetup` (package `cryptsetup-bin`). `systemd-cryptenroll` lists the slots of a volume but not the PCRs a TPM2 slot is bound to. `cryptsetup luksDump` shows them, so the administrator can check a TPM2 enrollment ([Key management](../administration/keys.md)). It needs root, and gives root nothing new: root can already add and remove slots with `systemd-cryptenroll`.

A thief who boots the workstation reaches GDM with `/var` unlocked by the TPM2. The homes stay closed until the user logs in.

### Read-only `/etc`

`/etc` is on the verified root. The few entries that must stay writable are symbolic links to `/var/etc`, created at build time:

- the links are part of the signed root: the workstation cannot redirect anything that was not redirected at build time;
- the list is `usr/lib/tmpfiles.d/01-var-etc.conf`; default contents are in `/usr/share/factory/var/etc/` and copied to `/var/etc` at boot if missing;
- on `desktop`, `/etc/colord` is a link to `/var/etc/colord`, shipped in the profile (`mkosi.extra/etc/colord`) because the directory does not exist at build time; `usr/lib/tmpfiles.d/01-var-etc-desktop.conf` creates `/var/etc/colord` at boot, before `colord.service` (`ConfigurationDirectory=colord`) starts;
- the build fails (`finalize-tmpfiles-etc`) if a package would create something in `/etc` without a redirection;
- `systemd-hostnamed`, `systemd-timedated`, `systemd-localed` and `systemd-firstboot` write to `/var/etc`;
- a bundle redirects its own entries the same way: the links are in its confext, signed with the same key, and merged over `/etc` with a read-only overlay ([ADR-0014](../adr/0014-bundle-writable-etc-confext.md), [Extensions](../administration/extensions.md#writable-etc-entries)).

Tools that write `/etc/passwd`, `/etc/shadow` or `/etc/group` (`passwd`, `useradd`) do not work on the workstation.

### Package database

The dpkg database is on the verified root, in `/usr/lib/sysimage/dpkg`. `/var/lib/dpkg` holds symbolic links to it, created at boot by `tmpfiles.d/dpkg.conf`, and a `status` file rebuilt at each boot. The package inventory therefore matches the signed image. The links are on `/var`: root can redirect them, and a redirected link is kept across reboots.

### Per-machine identity

| Item | In the image | Created at first boot |
|---|---|---|
| Machine ID | `uninitialized` | Generated by systemd, saved in `/var/lib/dbus/machine-id` |
| SSH host key | Removed | `sshd-keygen.service` generates an Ed25519 key in `/var/etc/ssh/` |
| Hostname, timezone | Not set | Asked by `systemd-firstboot`, or read from systemd credentials |
| SSH access | No authorized key | Given as a credential (`ssh.authorized_keys.root`), see `just vm-create` |

### Development profiles

`dev` and `test` weaken the image on purpose and must never be delivered:

- `dev`: root shell without password on the consoles, emergency and rescue shells without `sulogin` in the initrd, trust in the dev CA of `just serve-updates`;
- `test`: root shell on the `hvc1` virtio console and an account with a known password, for the autopkgtest bench.

Content of both profiles: [Build](../getting-started/build.md#options).

## Known gaps

- **No disk encryption.** `/var`, with `/home`, the SSH host key and the writable `/etc` entries, can be read or changed offline. The scope is decided ([Data at rest](#data-at-rest)), the implementation is KEY-01.
- **TPM 2.0 not used yet.** It is present and usable (`systemd-analyze has-tpm2`), but nothing is sealed to it.
- **Development keys only.** Each developer generates their own key (`just genkey`); there is no production key nor key management process (see [Key management](../administration/keys.md)).
- **No IPE policy.** Any code reachable from `/var` or `/tmp` can run. Covered by SEC-03.
- **A/B updates not tested end to end.** `systemd-sysupdate` downloads the root partitions and the UKI, and checks them against a signed `SHA256SUMS`, but a full update has not been tested yet.
