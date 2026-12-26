# R&D journal

The R&D journal records the experiments carried out on the project, **including those that did not work**: knowing why an approach failed avoids exploring it again.

## Adding an entry

1. Copy the [template](template.md) to `docs/rd-journal/YYYY-MM-DD-topic.md`.
2. Fill in the sections; the outcome is one of: **Works**, **Partially works**, **Does not work**.
3. Add the page to the `R&D journal` section of `nav` in `zensical.toml`, and to the list below.

## Entries

| Date | Topic | Outcome |
|---|---|---|
| 2026-12-09 | [ISO with mkosi and systemd-sysinstall](2026-12-09-sysinstall.md) | Partially works |
| 2026-12-10 | [Installer on CD and on a USB drive](2026-12-10-usb-installer.md) | Partially works |
| 2026-12-10 | [Separate workstation and installer UKIs](2026-12-10-station-uki.md) | Works |
| 2026-12-11 | [Graphical installer with gnome-setup](2026-12-11-graphical-installer.md) | Partially works |
| 2026-12-11 | [Secure Boot db change and TPM2 unlock of /var](2026-12-11-secure-boot-db-pcr7.md) | Works |
| 2026-12-17 | [Language and keyboard in the graphical installer](2026-12-17-installer-locale.md) | Partially works |
