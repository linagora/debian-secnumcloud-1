#!/usr/bin/env bash
# Lance les tests de debian/tests sur une image test :
# autopkgtest.sh <image.qcow2> <sorties de sa version> [sorties de la version suivante]
set -euo pipefail

cd "$(dirname "$0")/../.."
image=$(realpath "$1")
CCBD_CURRENT=$(realpath "$2")
CCBD_NEXT=${3:+$(realpath "$3")}
export CCBD_CURRENT CCBD_NEXT
logs="$PWD/logs/autopkgtest/$(date +%F_%H-%M-%S)"
mkdir -p logs/autopkgtest

# Overlay du disque, variables UEFI et état du TPM vont ici : vierges à chaque lancement.
# Sur disque (/var/tmp) : /tmp est en RAM (tmpfs), la mise à jour A/B y écrit des Go et la VM est tuée (OOM)
TMPDIR=$(mktemp -d -p /var/tmp ccbdos.XXXXXX)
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
