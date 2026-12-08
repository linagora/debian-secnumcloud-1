# ADR-0009: Bundles as system extensions downloaded through sysupdate features

- **Status**: Proposed
- **Date**: 2026-12-08
- **Deciders**: Baptiste Sibellas
- **Related issue**: #55

## Context

The root is read-only and verified by dm-verity. A workstation still needs tools for its use (developer,
blue team, office...): a **bundle**. A bundle is a system extension (sysext), an image of `/usr` that
`systemd-sysext` merges over the root `/usr`. The prototype (`roddhjav/server`) already has this mechanism.

To decide: where a bundle is stored, how it reaches the machine, how it follows the root version.

## Considered options

### Option 1: sysupdate features (prototype)

Bundles are built with the image, at its version, and published on the update server. A bundle is an
optional sysupdate feature, downloaded into `/var/lib/extensions.d/` once enabled.

- Pros: standard systemd mechanism; a machine downloads only its bundles; same server and same signed
  `SHA256SUMS` check as the root updates; every update brings the root and the enabled bundles together.
- Cons: two storage places (root partition, `/var`); a bundle is updated only with the root; after a
  fallback to the previous root, the link still points to the newer bundle.

### Option 2: one sysupdate component per bundle

- Pros: a bundle is updated without a new root.
- Cons: compatibility between a bundle version and a root version must be managed (`SYSEXT_LEVEL`,
  shared libraries).

### Option 3: bundles shipped in the root, enabled by a link

- Pros: one storage place; a bundle always matches the booted root, fallback included; no network needed
  to enable a bundle.
- Cons: every machine carries every bundle, twice with the A/B slots; a new bundle needs a new OS version.

### Option 4: one image per use

- Pros: no extension mechanism.
- Cons: one image to build, sign and publish per combination; a machine cannot change its use without
  changing its image.

## Decision

Option 1, the systemd mechanism for optional parts of an image-based OS, on the existing update server.
Only signed images are merged, at boot only.

A bundle is enabled with `systemd-sysupdate enable-feature`, then `update`: no `updatectl`, see
[ADR-0010](0010-systemd-from-debian.md).

## Consequences

- A bundle holds only packages that work from `/usr`.
- A plain directory in `/var/lib/extensions/` is merged unchecked, and one refused image blocks every
  merge at boot (root access needed).
- `systemd-sysext` does not check the bundle version: after a fallback to the previous root, the newer
  bundle stays merged.
- The desktop target uses `systemd-homed` (#38). This decision was not analysed for homed and may need to
  be adapted for the desktop.
