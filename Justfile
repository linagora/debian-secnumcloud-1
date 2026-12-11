# Fork CCBDos de gnome-setup (branche gnome-setup-ccbdos de linagora/debian-secnumcloud-1, ADR-0018)
#   just deb    paquet ccbdos-gnome-setup du commit courant dans ccbdos/out/ (conteneur Debian forky)
# Publication et épinglage : just gnome-setup-publish dans le dépôt principal (docs/installation/index.md)

# Paquet .deb du commit courant, dans ccbdos/out/. Le paquet vient du commit (git archive), pas de l'arbre de travail
deb:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ -z "$(git status --porcelain --untracked-files=no)" ]] \
        || { echo "Modifications non commitées : le paquet est construit depuis HEAD, commiter d'abord" >&2; exit 1; }
    commit="$(git rev-parse HEAD)"
    docker build -t ccbdos-gnome-setup-build ccbdos
    mkdir -p ccbdos/out
    git archive HEAD | docker run --rm -i \
        -e COMMIT="$commit" \
        -e COMMIT_DATE="$(git show -s --format=%cd --date=format:%Y%m%d HEAD)" \
        -e SOURCE_DATE_EPOCH="$(git show -s --format=%ct HEAD)" \
        -e MAINTAINER="$(git config user.name) <$(git config user.email)>" \
        -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
        -v "$PWD/ccbdos/build-deb:/build-deb:ro" -v "$PWD/ccbdos/out:/out" \
        ccbdos-gnome-setup-build /build-deb
    ls -l ccbdos/out/
