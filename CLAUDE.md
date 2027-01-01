# Debian SecNumCloud

Hardened, immutable Debian image built with mkosi, for SecNumCloud administration workstations.
Project run by LINAGORA with two TELECOM Nancy student teams sharing this repository
(project 1: installation and passwordless authentication; project 2: compliance and hardening).
Reference prototype: <https://github.com/roddhjav/server> (server flavour, read only).

Documentation site: <https://linagora.github.io/debian-secnumcloud-1/>, built from `docs/`.

## Repository layout

| Path | Content |
|---|---|
| `mkosi.conf`, `clean.conf` | disk image: distribution, partitions, kernel command line, image cleanup |
| `mkosi.images/core/` | base tree shared by every image (packages, `mkosi.extra/`, finalize scripts) |
| `extension.conf`, `mkosi.images/<bundle>/` | bundles (sysext / confext) built on core; `devel`: debugging tools |
| `mkosi.images/core/mkosi.profiles/`, `mkosi.profiles/` | mkosi profiles (`cloudimg`, `baremetal`, `desktop`, `dev`, `test`, `usb`) |
| `mkosi.networkd/` | `systemd-networkd` tree (`80-ethernet.network`, preset) added by `cloudimg` and `baremetal`; `desktop` uses NetworkManager |
| `mkosi.repart/` | partitions of the built image (ESP, root, verity) |
| `mkosi.images/core/mkosi.extra/usr/lib/repart.d/` | partitions created at first boot (empty second root slot, `/var`, `/home`) |
| `mkosi.images/core/mkosi.extra/usr/lib/repart.sysinstall.d/` | partitions for the installer (copies of `repart.d/`, keep identical except the encryption and `FactoryReset=` of `/var` and `/home`, ADR-0023); one scheme, `/home` on its own partition (ADR-0022) |
| `mkosi.images/core/mkosi.extra/usr/lib/sysupdate.d/` | A/B update transfers (root, verity, signature, UKI); bundle transfers are written by `finalize-sysupdate`; `@UPDATE_URL@` replaced at build |
| `mkosi.initrd.conf/` | initrd configuration |
| `mkosi.installer/` | USB installer drive (`usb` option, `desktop`, `baremetal`): UKI profiles `live` and `install` of the drive UKI only, `loader.conf`, `extra/` (`ccbdos-sysinstall`, `ccbdos-recovery-keys`: ADR-0023) (ADR-0016, ADR-0017); with `desktop`: profile `install-gui` (`uki-profiles-desktop/`) and the polkit rule that allows gnome-setup to install a system (`setup-sysext/`, extension of the drive only, ADR-0026); `gnome-setup/mkosi.prepare`: gnome-setup package of every `desktop` image (pinned download, built by `just deb` in the `gnome-setup-ccbdos-v2` branch, ADR-0018) |
| `mkosi.images/core/mkosi.extra/etc/fstab` | `/var` and `/root` mounts (ADR-0013); the kernel command line mounts nothing |
| `mkosi.finalize`, `mkosi.sandbox/usr/bin/` | build-time scripts run on the final tree (`/etc` redirections, update server URL and public key, bundle sizes) |
| `mkosi.postoutput` | after the build: `SHA256SUMS` and `SHA256SUMS.gpg` laid out for sysupdate; `dev-build` and `update-url` read by `just deploy`; `usb` option: installer drive image `.usb.raw.zst` (`build-installer-image`, ADR-0017) |
| `ccbdos-bundles/` | C sources (meson, GTK 4, libadwaita) of the Bundles application of the `desktop` target, compiled by `mkosi.profiles/desktop/build-bundles-app.chroot` |
| `Justfile` | every build, VM and cleanup command; its header documents them |
| `scripts/package-inventory` | `just packages`: generates `docs/getting-started/image-contents.md` from the `*.dpkg-status` files of the last build |
| `env/Dockerfile` | local build container |
| `docs/` | Zensical site: guides, security design, ADRs (`docs/adr/`), R&D journal (`docs/rd-journal/`) |
| `.github/` | CI (docs build), issue and PR templates, `labels.yml` |

## Build and tests

The developer runs builds, VMs and tests. **Do not run them yourself**: no `just build`, `just vm-*`,
`mkosi`, `docker`, `sudo`, nor `ssh` to the build server. Give the exact commands to copy, then read
the output the developer pastes back. Reading files and running read-only commands (`git status`,
`git log`, `git diff`, `grep`) is fine.

Commands (details in the `Justfile` header):

```sh
just build [profiles] [docker|srv]   # profiles first, then location: just build cloudimg,dev srv
just fetch                           # copy the last server build into mkosi.output/
just packages [target]               # regenerate docs/getting-started/image-contents.md from the last build
just vm-create [no-firstboot]        # VM from the last build in mkosi.output/
just build desktop,usb [srv]         # also build the installer drive image (.usb.raw.zst)
just burn /dev/sdX                   # write the drive image of the last usb build to a USB drive
just vm-usb                          # VM os-ccbdos-usb: emulated USB drive and blank disk, to test the installer
just vm-usb-eject [name]             # remove the drive from the vm-usb VM after the install (default os-ccbdos-usb)
just vm-start [name]                 # start a stopped VM and open its screen (default os-ccbdos)
just vm-gui [name], vm-console [name] # screen or serial console of a VM (default os-ccbdos)
just vm-destroy [name]               # delete a VM, its UEFI variables, TPM state and disks
just clean [srv]                     # remove outputs, cache and mkosi tools tree
just gpgkey [srv]                    # dev GPG key signing SHA256SUMS (srv: copy the local key)
just tls [srv]                       # dev CA and certificate of serve-updates (srv: copy the CA)
just dev-setup                       # create the missing dev keys (verity, GPG, dev CA)
just serve-updates                   # local HTTPS update server: https://192.168.122.1:8443/
just release-keys                    # release keys in release/ (publishing workstation only)
just release <target> [usb]          # release build: release keys, project update server; usb: installer drive
just deploy <target>                 # publish the release build (account ccbdos-release)
just deploy-test                     # publish the current dev build to test/<machine>/ (account ccbdos-test)
just gnome-setup-publish <deb>       # publish a gnome-setup package (just deb of the fork) to images/packages/gnome-setup/, print the pin
just test                            # autopkgtest on the last desktop,test build (docs/development/tests.md)
just test-keep                       # keep that build as version N for the ab-update test
just test-all                        # build N and N+1, run every test (local only, not srv)
```

The update server written into a dev image is chosen at build time by `CCBD_UPDATE_SERVER`:
`local` (default, `https://192.168.122.1:8443/`, `just serve-updates` on the host seen from a libvirt VM) or
`vps` (`https://51.195.222.221/ccbdos/test/<machine>/`, published by `just deploy-test`). `CCBD_UPDATE_URL`
overrides both; without `just`: `UPDATE_URL=<url> mkosi build`. It is fixed at build time.
Release builds (`just release`) point to `${CCBD_UPDATES_BASE}images/<target>/` and are signed by the
release keys; they never run on the build server. A build made on the server goes to the VPS through
`just fetch` then `just deploy-test` from the developer machine. Which command for which setup (local or
server build, local or VPS update server): `docs/getting-started/update-servers.md`. Only `dev` images trust the dev CA,
so A/B update tests with `just serve-updates` use `<target>,dev` builds; the VPS (Let's Encrypt) accepts any build. Debian ships no `updatectl`: use
`/usr/lib/systemd/systemd-sysupdate` in the VM. The host firewall must accept TCP 8443 on `virbr0`.

`just build srv` builds a profile named `srv`, which does not exist: always give the profile before the location.
Docs: `zensical build --clean --strict` must pass, as in CI.

Logs: `just build` writes `logs/<YYYY-MM-DD_HH-MM-SS>_build-<docker|srv>.log`, one file per attempt.
Never overwrite or delete a log; quote the relevant lines in the issue or PR. `logs/` is not versioned.

## Secrets

Never commit, print or copy `mkosi.key`, `mkosi.crt`, `mkosi.local.conf`, `.env` or anything under
`mkosi.credentials/`, `mkosi.gnupg/`, `.tls/` or `release/`. Each developer creates their own development keys with
`just dev-setup`: verity signing key (`just genkey`), GPG key signing `SHA256SUMS` (`just gpgkey`, its public
key is copied into the image at build) and the dev CA of `just serve-updates` (`just tls`, trusted by `dev`
images only). Keys are never copied between machines: each machine is a separate developer.
Release keys (`release/`, `just release-keys`) exist only on the publishing workstation (docs/administration/keys.md).

## Working rules

- Read before asserting: check the file, the log or the Debian / systemd / mkosi documentation before
  stating a package version, an option or a behaviour. Missing information: ask, or leave it out.
- Absolute dates (`2026-12-04`), never "Friday" or "next week".
- Ask before deleting a file, overwriting a configuration or rewriting git history.

## Git workflow

One issue per change, then one branch, one PR. The assistant may write the text: commit messages,
issues, PR descriptions, review answers. The developer commits, pushes and posts on GitHub.

- **Issue title**: `[TYPE] <title in French>`, TYPE = `FEAT`, `FIX`, `DOC`, `REFACTOR`, `CHORE`, `TEST`, `CI`.
  Labels and milestone are mandatory. Skill `github-issue`.
- **Branch**: `<type>/<issue number>-<topic>`, lowercase, e.g. `feat/16-readonly-etc`, `chore/23-justfile-srv-doc`.
- **Commits**: Conventional Commits in English, `type(scope): summary`, imperative, lowercase, no final
  period (`feat: signed dm-verity root`, `chore(justfile): add srv variants for clean and shell`).
  Fixes during review: `git commit --fixup=<sha>`.
- **PR**: same title as the issue, body from the template, `Closes #<n>` at the end. Skill `github-pr`.
  A PR that adds or changes an ADR lists it under `## ADR à valider`, so reviewers validate the decision;
  its status goes from `Proposed` to `Accepted` in a last commit before merge.
- Dependencies between issues: `Depends on #<n>` on its own line.

Labels and milestones: `.github/labels.yml` and `docs/development/contributing.md`.

## Languages

| What | Language |
|---|---|
| issues, PRs, code comments (`Justfile`, mkosi files, scripts) | French |
| commit messages, branch names, documentation site, ADRs, R&D journal, this file | English |

## Writing style

Applies to everything written for this repository: issues, PRs, commits, comments, docs.

- No emoji. No em dash or en dash used as punctuation, and no ` -- ` used as one: use a period, a comma,
  a colon or parentheses.
- State facts: what the change does, how it was tested, what does not work yet. No promotional tone
  ("robust", "seamless", "powerful"), no inflated scope ("major step", "crucial").
- Describe the current state. No "initially", "as planned", no history of how the change evolved.
- No staged openings ("It is worth noting that", "Let's dive in"), no one-line conclusion that repeats
  the paragraph, no "not X but Y" contrast that adds nothing, no forced lists of three.
- Bold only for a real warning. Lists for changes and tests, prose for context.
- Short sentences, one idea each. Short issues and PRs: nobody reads a long one. Details go in the docs.
- Explain each notion a teammate may not know, in one sentence at first use or with a link to the docs.
- Precise words: file names, commands, unit names, package names in backticks. Usual English technical
  terms (build, cache, drop-in, firstboot) stay in English, also in French text.
- French text (issues, PRs, review answers): apply the `style-fr` skill before handing it over.

## Vocabulary

- **profile**: an mkosi profile only (`cloudimg`, `baremetal`, `desktop`: target, exactly one; `dev`, `test`, `usb`: options; `test` is for `just test` only, with `desktop`, never delivered; `usb`: installer drive, with `desktop` or `baremetal`).
- **bundle**: a system extension (sysext) and, when it has files in `/etc`, its configuration extension (confext) `<bundle>-config`, grouping tools for one use.
- **core**: the base tree in `mkosi.images/core/`, shared by every image.

## Skills

| Skill | Use |
|---|---|
| `github-issue` | write an issue: title, body, labels, milestone |
| `github-pr` | write a PR from the branch diff: title, body, labels |
| `docs-page` | add or edit a page of the docs site, an ADR or an R&D journal entry |
| `style-fr` | shorten and proofread French issues and PRs (MIT, derived from humanizer-fr) |
