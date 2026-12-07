#!/usr/bin/env bash
# QEMU pour autopkgtest, qui ne sait ni activer secure boot ni fournir un TPM :
# firmware OVMF secure boot (SMM requis) en mode setup, et TPM2 émulé
set -euo pipefail

tpm=$(mktemp -d)
# --terminate : swtpm s'arrête avec QEMU
swtpm socket --tpm2 --tpmstate "dir=$tpm" --ctrl "type=unixio,path=$tpm/sock" --terminate --daemon

exec qemu-system-x86_64 "${@/OVMF_CODE_4M.fd/OVMF_CODE_4M.secboot.fd}" \
    -machine q35,smm=on \
    -global driver=cfi.pflash01,property=secure,value=on \
    -chardev "socket,id=chrtpm,path=$tpm/sock" \
    -tpmdev emulator,id=tpm0,chardev=chrtpm \
    -device tpm-crb,tpmdev=tpm0
