# Architecture Decision Records (ADR)

ADRs record the project's significant architecture decisions, along with their context and consequences.

## Writing an ADR

1. Copy the [template](template.md) to `docs/adr/NNNN-short-title.md`, where `NNNN` is the next number (4 digits).
2. Fill in every section. The initial status is **Proposed**.
3. Add the page to the `ADR` section of `nav` in `zensical.toml`, and to the list below.
4. Open a pull request and list the ADR under `## ADR à valider` in its description, so reviewers
   validate the decision. Once they approve it, set the status to **Accepted** (in the ADR and below) in a
   last commit before merge.

An ADR is never deleted: if it is replaced, its status becomes **Superseded by ADR-NNNN**.

## ADR list

| No. | Title | Status |
|---|---|---|
| [0001](0001-documentation-tool-zensical.md) | Documentation tool: Zensical | Accepted |
| [0002](0002-hosting-github-pages.md) | Documentation hosting: GitHub Pages | Accepted |
| [0003](0003-test-dependencies-in-image.md) | Test dependencies built into a test image | Accepted |
| [0004](0004-dpkg-database-symlinks.md) | dpkg database reached through symlinks in /var/lib/dpkg | Accepted |
| [0005](0005-uki-file-mode-boot-counting.md) | UKI file mode on the ESP: 0644, for boot counting | Accepted |
| [0006](0006-repart-scheme-layout.md) | Layout of the partitioning schemes for the installer | Superseded by [ADR-0022](0022-single-partition-scheme.md) |
| [0007](0007-factory-reset-initrd-only-boot.md) | Factory reset boot stays in the initrd, then reboots | Proposed |
| [0008](0008-encryption-scope.md) | Encryption scope: /var, /home and homed homes | Proposed |
| [0009](0009-bundles-sysext-sysupdate-features.md) | Bundles as system extensions downloaded through sysupdate features | Proposed |
| [0010](0010-systemd-from-debian.md) | systemd from Debian, without the systemd OBS repository | Proposed |
| [0011](0011-tpm2-pcr-policy.md) | TPM2 policy for /var and /home: PCR 7 and signed PCR 11 | Proposed |
| [0012](0012-update-server-release-keys.md) | Project update server and release keys | Proposed |
| [0013](0013-var-mount-in-fstab.md) | /var and /root mounted from the root /etc/fstab | Proposed |
| [0014](0014-bundle-writable-etc-confext.md) | Writable /etc entries of a bundle, through its confext | Proposed |
| [0015](0015-bundle-system-users-userdb.md) | System users of a bundle as userdb records | Proposed |
| [0016](0016-usb-installer-uki-profiles.md) | USB installer drive with live and install UKI profiles | Proposed |
| [0017](0017-separate-workstation-installer-uki.md) | Separate workstation and installer UKIs | Proposed |
| [0018](0018-graphical-installer-gnome-setup.md) | Graphical installer with gnome-setup, homed account passed as a credential | Proposed |
| [0019](0019-installer-bundle-drive-only.md) | Graphical installer in a bundle present on the drive only | Superseded by [ADR-0026](0026-graphical-assistant-after-factory-reset.md) |
| [0020](0020-first-boot-account-gnome-setup.md) | First boot account created by gnome-setup in the GDM initial-setup session | Proposed |
| [0021](0021-bundle-management-desktop-app.md) | Bundle management from a GNOME application, through systemd units and polkit | Proposed |
| [0022](0022-single-partition-scheme.md) | One partition scheme, `/home` on its own partition | Proposed |
| [0023](0023-recovery-keys-at-installation.md) | TPM2 and recovery keys of /var and /home set at installation | Proposed |
| [0024](0024-bundle-size-check.md) | Refuse a bundle that does not fit in /var, with sizes recorded at build time | Proposed |
| [0025](0025-recovery-keys-after-factory-reset.md) | Recovery keys shown at the first boot after a factory reset | Proposed |
| [0026](0026-graphical-assistant-after-factory-reset.md) | gnome-setup on the workstation, installation rights on the drive only | Proposed |
