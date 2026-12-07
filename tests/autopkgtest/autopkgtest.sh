#!/usr/bin/env bash
# Lance les tests de debian/tests sur une image test : autopkgtest.sh <image.qcow2>
set -euo pipefail

cd "$(dirname "$0")/../.."
image=$(realpath "$1")
logs="$PWD/logs/autopkgtest/$(date +%F_%H-%M-%S)"
mkdir -p logs/autopkgtest

# Overlay du disque, variables UEFI et état du TPM vont ici : vierges à chaque lancement
TMPDIR=$(mktemp -d --tmpdir ccbdos.XXXXXX)
export TMPDIR
trap 'rm -rf "$TMPDIR"' EXIT

# Seul debian/ est copié dans la VM (le dépôt contient mkosi.output)
mkdir "$TMPDIR/tree"
cp -r debian "$TMPDIR/tree/"
# debian/files : arbre déjà construit, rien à compiler dans la VM (sinon autopkgtest installe dpkg-dev)
touch "$TMPDIR/tree/debian/files"

# --timeout-reboot : le premier démarrage enrôle les clés secure boot puis redémarre
autopkgtest --no-built-binaries --output-dir="$logs" "$TMPDIR/tree" \
    -- qemu --boot=efi --qemu-architecture=x86_64 \
    --qemu-command="$PWD/tests/autopkgtest/qemu.sh" \
    --user=test --password=test --cpus=4 --ram-size=4096 \
    --timeout-reboot=300 --show-boot "$image"
