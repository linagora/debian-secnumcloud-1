# ADR-0010: systemd from Debian, without the systemd OBS repository

- **Status**: Proposed
- **Date**: 2026-12-08
- **Deciders**: Baptiste Sibellas
- **Related issue**: #4 (switch to forky)

## Context

The prototype adds the systemd OBS repository `system:systemd:stable` (Debian_Testing), built by the
systemd project. Its packages ship `updatectl` and `systemd-sysupdated`; the Debian packages of the same
version (262.2) do not. Debian forky already ships systemd 262, enough for every step so far.

## Considered options

### Option 1: systemd from Debian

- Pros: one package source, with Debian security updates.
- Cons: no `updatectl` nor `systemd-sysupdated`: updates and bundles go through `systemd-sysupdate` as root.

### Option 2: systemd from the OBS repository

- Pros: same packages as the prototype; `updatectl`, and updates driven over D-Bus by `systemd-sysupdated`.
- Cons: comes from a third-party repository.

## Decision

Option 1. `systemd-sysupdate` covers the A/B updates and the bundles.

## Consequences

- Commands and docs use `/usr/lib/systemd/systemd-sysupdate`, not `updatectl`.
- To revisit for the desktop target if updates must be driven without root (`systemd-sysupdated`).
