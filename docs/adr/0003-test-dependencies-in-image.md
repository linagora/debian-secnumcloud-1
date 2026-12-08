# ADR-0003: Test dependencies built into a test image

- **Status**: Accepted
- **Date**: 2026-12-03
- **Deciders**: CCBD group
- **Related issue**: #28

## Context

autopkgtest installs the dependencies of a test with apt in the VM. The root of the image is a read-only dm-verity volume, and autopkgtest needs an account it can log in with. The delivered image must have neither (TST-01).

## Considered options

### Option 1: dependencies and account in a `test` mkosi profile

- Pros: the tested root stays verified and read-only.
- Cons: the tested image differs from the delivered one by a few packages, an account and a kernel parameter; a new dependency needs a rebuild.

### Option 2: writable overlay on the root in the VM

- Pros: apt works as on a standard Debian.
- Cons: the read-only root, one of the properties to test, is no longer in place.

## Decision

Option 1. The test image has its own name (`CCBDos-test_*`) and is never delivered.

## Consequences

- `Depends` is empty in `debian/tests/control`; packages go to `mkosi.profiles/test/mkosi.conf`.
- Tests of existing Debian packages, which declare their own `Depends`, need another solution.
