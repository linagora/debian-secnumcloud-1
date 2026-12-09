# ADR-0012: Project update server and release keys

- **Status**: Proposed
- **Date**: 2026-12-08
- **Deciders**: Baptiste Sibellas
- **Related issue**: #68

## Context

Installed machines must update from a server reachable from anywhere, not from `just serve-updates` on a laptop.
A machine trusts only the Secure Boot certificate and GPG key of the image it was installed from, and each developer
machine has its own dev keys: every published version must be signed by the same keys, whoever builds it.

## Considered options

### Server

- TELECOM Nancy VM: the school firewall only lets SSH through.
- GitHub Releases: one tag per target and bundle, requires write access on the repository.
- Personal VPS (chosen): static files under `/ccbdos/`, uploaded by rsync through two key-only accounts
  confined to their directory (`rrsync`).

### Keys

- Developer keys: installed machines depend on one laptop.
- CI secrets: keys on GitHub, privileged CI builds.
- Release keys on a publishing workstation (chosen): separate from dev keys, none on the server.

## Decision

`just release <target>` builds with the release keys (`release/`, publishing workstation only, backed up offline);
`just deploy <target>` publishes to `https://51.195.222.221/ccbdos/images/<target>/` as `ccbdos-release`.
Dev builds go to `test/<machine>/` as `ccbdos-test`, one SSH key per machine.