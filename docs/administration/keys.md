# Key management

| Keys | Where | Created by | Used for |
|---|---|---|---|
| Dev keys: `mkosi.key`, `mkosi.crt`, `mkosi.gnupg/`, `.tls/` | each developer machine, never copied | `just dev-setup` | dev builds, `just serve-updates`, `just deploy-test` |
| Release keys: `release/` | publishing workstation, offline backup | `just release-keys` | `just release`, `just deploy` |
| SSH keys `~/.ssh/ccbdos-release`, `~/.ssh/ccbdos-test` | publishing workstation / each developer machine | `ssh-keygen` | upload to the update server only |

Release keys: verity and Secure Boot (`release/mkosi.key`, `mkosi.crt`), GPG key signing `SHA256SUMS`
(`release/mkosi.gnupg/`, public key shipped in the image). The update server holds no signing key.
See [ADR-0012](../adr/0012-update-server-release-keys.md).
