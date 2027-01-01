# Build CCBDos : en local via Docker (défaut), ou sur le serveur 'ccbd' de TELECOM (srv).
# 'just' (sans argument) liste les commandes.
#
# Arguments dans cet ordre : <profils> puis <lieu> (docker | srv)
#   just build                       cloudimg, en local (Docker)
#   just build cloudimg,dev          cloudimg + profil dev, en local
#   just build baremetal srv         baremetal, sur le serveur
#   just fetch                       récupère dans mkosi.output le dernier build du serveur
#   just packages [cible]            page de doc des paquets, depuis le dernier build (cible : desktop par défaut)
#   just clean [srv]                 remise à zéro : sorties, cache et outillage mkosi
#   just shell [srv]                 shell de débogage (conteneur de build ou serveur)
#   just vm-create [no-firstboot]    VM depuis le dernier build de mkosi.output
#   just build desktop,usb           desktop + image de la clé d'installation (.usb.raw.zst)
#   just burn /dev/sdX               écrit l'image de la clé du dernier build usb sur une clé USB
#   just vm-usb                      VM démarrée sur une clé USB émulée, disque interne vierge (installation)
#   just vm-usb-eject [nom]          retire la clé de la VM de vm-usb après l'installation (défaut os-ccbdos-usb)
#   just vm-start [nom]              démarre une VM arrêtée et ouvre son écran (défaut os-ccbdos)
#   just vm-gui [nom]                écran d'une VM (défaut os-ccbdos ; os-ccbdos-usb pour vm-usb), idem vm-console
#   just vm-destroy [nom]            supprime une VM, ses variables EFI, son TPM et ses disques
#   just gpgkey [srv]                clé GPG de dev qui signe SHA256SUMS (srv : copie la clé locale)
#   just tls [srv]                   CA de dev et certificat de serve-updates (srv : copie la CA sur le serveur)
#   just dev-setup                   crée les clés de dev manquantes (verity, GPG, CA de dev)
#   just serve-updates               serveur de mise à jour local : https://192.168.122.1:8443/
#   just release-keys                clés de publication (release/) : verity, Secure Boot, GPG
#   just release cloudimg            build de publication d'une cible (clés release/, serveur du projet)
#   just release desktop usb         idem, avec l'image de la clé d'installation (desktop, baremetal)
#   just deploy cloudimg             publie le build release (compte ccbdos-release)
#   just deploy-test                 publie le build dev dans test/<nom>/ (compte ccbdos-test)
#   just gnome-setup-publish <deb>   publie un paquet gnome-setup (just deb du fork) dans images/packages/gnome-setup/
#   CCBD_UPDATE_SERVER=vps just build cloudimg,dev   build de dev mis à jour depuis le VPS (défaut : local)
#   just test                        tests autopkgtest sur le dernier build 'desktop,test'
#   just test-keep                   garde ce build comme version N : le build suivant sert de N+1 à ab-update
#   just test-all                    construit N et N+1 puis lance tous les tests, en local uniquement (pas srv)
# !! 'just build srv' = profil 'srv' (inexistant) : toujours donner le profil avant le lieu.
#
# Profils mkosi (mkosi.profiles/), séparés par ',' : une cible obligatoire, puis des options
#   Cibles (une seule) :
#     cloudimg    VM / cloud : noyau linux-image-cloud-amd64 + qemu-guest-agent (défaut)
#     baremetal   machine physique : noyau linux-image-amd64 (pilotes matériels complets)
#     desktop     poste d'administration : noyau linux-image-amd64 + bureau GNOME (GDM)
#   Options :
#     dev         initrd de débogage : console d'urgence en bash, sans sulogin (jamais en production)
#     test        compte de test pour 'just test' (jamais livré, avec desktop, sans dev)
#     usb         image de la clé d'installation (.usb.raw.zst), avec desktop ou baremetal
#   Exemples : cloudimg | cloudimg,dev | baremetal | baremetal,usb | desktop | desktop,dev,usb | desktop,test
#
# Réglages propres à chacun : variables d'environnement, ou fichier .env local (ignoré par git)
#   CCBD_PROFILE=cloudimg             profils par défaut de 'just build'
#   CCBD_REMOTE=ccbd                  alias SSH du serveur de build
#   CCBD_SSH_KEY=~/.ssh/id_ed25519    clé SSH injectée dans la VM (la .pub doit exister)
#   CCBD_UPDATE_SERVER=local          serveur des builds de dev : local (just serve-updates, défaut) ou vps (just deploy-test)
#   CCBD_UPDATES_BASE=https://51.195.222.221/ccbdos/  serveur de mise à jour du projet (VPS, défaut)
#   CCBD_TESTER=<nom>                 sous-dossier de test de cette machine (défaut : nom de la machine)
#   CCBD_UPDATE_URL=<url>             URL imposée, prioritaire sur CCBD_UPDATE_SERVER (cas particuliers)

set shell := ["bash", "-euo", "pipefail", "-c"]
set dotenv-load

# libvirt (raccourci de commandes classiques)
virsh_c  := "--connect=qemu:///system"
vm_name  := "os-ccbdos"
vm_dir   := home_dir() / ".vm"
vm_ram   := "4096"
vm_cpus  := "4"
vm_disk  := "16G"
# Clé USB émulée de just vm-usb
vm_usb   := "8G"

# Réponses à systemd-firstboot en mode no-firstboot (credentials systemd passés à la VM)
# Permet de passer la partie setup du firstboot
fb_hostname := "ccbdos"
fb_locale   := "C.UTF-8"
fb_keymap   := "fr"
fb_timezone := "Europe/Paris"

# SSH : la clé publique est injectée dans la VM à sa création (credential systemd), pas dans l'image
ssh_key  := env("CCBD_SSH_KEY", home_dir() / ".ssh/id_ed25519")
# VM recréée à chaque fois : on n'enregistre pas sa clé d'hôte
ssh_opt  := "-i " + ssh_key + " -o IdentitiesOnly=yes -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -o LogLevel=ERROR"

# Serveur -- variables
remote := env("CCBD_REMOTE", "ccbd")   # alias SSH défini dans ~/.ssh/config
rdir   := "ccbdos"                      # dossier de travail dans le home du serveur

# Docker
image  := "ccbdos-build"
# /var/tmp (dossier de travail de mkosi) sur un volume anonyme, hors de l'overlay du conteneur : les
# extensions (Overlay=yes) y montent un overlayfs, refusé par le noyau sur un autre overlayfs (EINVAL).
# Volume supprimé avec le conteneur (--rm).
docker := "docker run --rm --privileged -v \"$PWD\":/work -v /var/tmp"

out    := "mkosi.output"
stamp  := `date +%F_%H-%M-%S`

# Profils mkosi par défaut (voir l'en-tête) : une cible (cloudimg | baremetal | desktop), plus ",dev" pour le débogage
profile := env("CCBD_PROFILE", "cloudimg")

# Serveur de mise à jour local (just serve-updates) : la machine hôte vue depuis une VM du réseau libvirt "default"
serve_ip   := "192.168.122.1"
serve_port := "8443"
# CA de dev et certificat de just serve-updates (ignorés par git)
tls        := ".tls"

# Serveur de mise à jour du projet (VPS) : just release / deploy / deploy-test
updates_base  := env("CCBD_UPDATES_BASE", "https://51.195.222.221/ccbdos/")
release_url   := updates_base + "images/"
tester        := env("CCBD_TESTER", `hostname | tr A-Z a-z`)
test_url      := updates_base + "test/" + tester + "/"
local_url     := "https://" + serve_ip + ":" + serve_port + "/"

# Serveur inscrit dans les builds de dev (transferts sysupdate, figé au build) :
#   local : just serve-updates sur l'hôte des VM (défaut) ; vps : just deploy-test, dossier test/<nom>/ du VPS
update_server := env("CCBD_UPDATE_SERVER", "local")
dev_url       := if update_server == "local" { local_url } else if update_server == "vps" { test_url } else { error("CCBD_UPDATE_SERVER : local ou vps") }
update_url    := env("CCBD_UPDATE_URL", dev_url)

# Alias SSH des comptes de publication (~/.ssh/config), limités à rsync dans leur dossier
publish      := "ccbdos-release"
publish_test := "ccbdos-test"
# Paquets de gnome-setup (just gnome-setup-publish) : URL de publication
gs_url       := release_url + "packages/gnome-setup/"
# Clés de publication (ignorées par git), sur le poste de publication seulement
rel          := "release"
targets      := "cloudimg baremetal desktop"

[private]
default:
    @just --list

# Build de l'image : profiles = cloudimg (défaut) | baremetal | desktop [,dev] ; where = docker (défaut) ou srv (serveur ccbd à TELECOM)
[group('build')]
build profiles=profile where="docker":
    just build-{{where}} {{profiles}}

# Shell de débogage : where = docker (défaut, conteneur de build) ou srv (dossier de travail du serveur)
[group('build')]
shell where="docker":
    just shell-{{where}}

# Supprime sorties, cache et outillage mkosi : where = docker (défaut, dépôt local) ou srv
[group('build')]
clean where="docker":
    just clean-{{where}}
# La clé (mkosi.key/mkosi.crt) est ignorée par git et jamais envoyée par 'sync' : chaque lieu de
# build garde la sienne. Si une clé (ou un certificat) existe déjà, rien n'est lancé.

# Génère la clé de signature verity, une fois par lieu de build : where = docker (défaut, dépôt local) ou srv
[group('build')]
genkey where="docker":
    just genkey-{{where}}

[private]
genkey-srv:
    ssh {{remote}} 'test ! -e {{rdir}}/mkosi.key && test ! -e {{rdir}}/mkosi.crt' \
        || { echo "Clé déjà présente sur {{remote}}:{{rdir}} (mkosi.key/mkosi.crt) : rien n'est fait" >&2; exit 1; }
    ssh {{remote}} 'mkdir -p {{rdir}} && cd {{rdir}} && mkosi genkey'

[private]
genkey-docker:
    test ! -e mkosi.key && test ! -e mkosi.crt \
        || { echo "Clé déjà présente (mkosi.key/mkosi.crt) : rien n'est fait" >&2; exit 1; }
    just docker-image
    {{docker}} {{image}} genkey
    docker run --rm -v "$PWD":/work --entrypoint chown {{image}} "$(id -u):$(id -g)" mkosi.key mkosi.crt

# Trousseau mkosi.gnupg/ (ignoré par git). srv : même clé sur le serveur, la VM accepte alors les builds des deux lieux.

# Génère la clé GPG de dev qui signe SHA256SUMS : where = docker (défaut, en local) ou srv (copie la clé locale)
[group('build')]
gpgkey where="docker":
    just gpgkey-{{where}}

# Clé sans phrase de passe : clé de dev uniquement
[private]
gpgkey-docker:
    #!/usr/bin/env bash
    set -euo pipefail
    test ! -e mkosi.gnupg || { echo "Clé GPG déjà présente (mkosi.gnupg/) : rien n'est fait" >&2; exit 1; }
    mkdir -m 700 mkosi.gnupg
    gpg --homedir mkosi.gnupg --batch --passphrase '' \
        --quick-gen-key "CCBDos dev $(whoami)@$(hostname) <dev@ccbdos.invalid>" ed25519 sign never
    gpg --homedir mkosi.gnupg --export > mkosi.gnupg/import-pubring.pgp
    gpgconf --homedir mkosi.gnupg --kill gpg-agent
    gpg --homedir mkosi.gnupg --list-keys

[private]
gpgkey-srv:
    test -f mkosi.gnupg/import-pubring.pgp || { echo "Pas de clé GPG locale : lancer 'just gpgkey'" >&2; exit 1; }
    ssh {{remote}} 'test ! -e {{rdir}}/mkosi.gnupg' \
        || { echo "Clé GPG déjà présente sur {{remote}}:{{rdir}} (mkosi.gnupg/) : rien n'est fait" >&2; exit 1; }
    ssh {{remote}} 'mkdir -p {{rdir}}'
    rsync -a --exclude 'S.*' mkosi.gnupg/ {{remote}}:{{rdir}}/mkosi.gnupg/

# CA de dev (.tls/, ignoré par git). L'image dev fait confiance à la CA, just serve-updates présente le certificat.
# srv : copie le certificat de la CA (public) sur le serveur, pour les builds dev du serveur.

# CA de dev et certificat du serveur local : where = docker (défaut, en local) ou srv (copie la CA sur le serveur)
[group('build')]
tls where="docker":
    just tls-{{where}}

# Clés sans phrase de passe : développement uniquement
[private]
tls-docker:
    #!/usr/bin/env bash
    set -euo pipefail
    test ! -e {{tls}} || { echo "CA de dev déjà présente ({{tls}}/) : rien n'est fait" >&2; exit 1; }
    mkdir -m 700 {{tls}}
    mkdir {{tls}}/ca
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 3650 \
        -subj "/CN=CCBDos dev CA $(whoami)@$(hostname)" \
        -keyout {{tls}}/ca.key -out {{tls}}/ca/ccbdos-dev-ca.crt
    openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
        -subj "/CN={{serve_ip}}" -keyout {{tls}}/server.key |
        openssl x509 -req -days 825 -CA {{tls}}/ca/ccbdos-dev-ca.crt -CAkey {{tls}}/ca.key \
            -extfile <(printf 'subjectAltName=IP:{{serve_ip}}\nextendedKeyUsage=serverAuth\n') \
            -out {{tls}}/server.crt
    echo "CA de dev créée dans {{tls}}/ : construire avec le profil dev pour que l'image lui fasse confiance"

[private]
tls-srv:
    test -f {{tls}}/ca/ccbdos-dev-ca.crt || { echo "Pas de CA de dev locale : lancer 'just tls'" >&2; exit 1; }
    ssh {{remote}} 'mkdir -p {{rdir}}/{{tls}}/ca'
    rsync -a {{tls}}/ca/ {{remote}}:{{rdir}}/{{tls}}/ca/

# Crée les clés de dev manquantes (verity, GPG, CA de dev) ; celles qui existent sont gardées
[group('build')]
dev-setup:
    #!/usr/bin/env bash
    set -euo pipefail
    test -e mkosi.key   || just genkey
    test -e mkosi.gnupg || just gpgkey
    test -e {{tls}}     || just tls
    echo "Clés de dev prêtes : mkosi.key, mkosi.crt, mkosi.gnupg/, {{tls}}/"

# --- Serveur ---------------------------------------------------------------

# Envoie le dossier de travail sur le serveur (sans .git ni fichiers ignorés par git)
[group('build')]
sync:
    rsync -az --delete --exclude .git --filter=':- .gitignore' ./ {{remote}}:{{rdir}}/

# Build sur le serveur (images précédentes supprimées), log horodaté en local
[private]
build-srv profiles: sync
    ssh {{remote}} 'test -f {{rdir}}/mkosi.key && test -f {{rdir}}/mkosi.crt' \
        || { echo "Clé de signature verity absente sur {{remote}}:{{rdir}} (mkosi.key/mkosi.crt) : lancer 'just genkey srv'" >&2; exit 1; }
    ssh {{remote}} 'test -f {{rdir}}/mkosi.gnupg/import-pubring.pgp' \
        || { echo "Clé GPG absente sur {{remote}}:{{rdir}} (mkosi.gnupg/) : lancer 'just gpgkey srv'" >&2; exit 1; }
    [[ ",{{profiles}}," != *,dev,* ]] || ssh {{remote}} 'test -f {{rdir}}/{{tls}}/ca/ccbdos-dev-ca.crt' \
        || { echo "Profil dev : CA de dev absente sur {{remote}}:{{rdir}} : lancer 'just tls srv'" >&2; exit 1; }
    [[ ",{{profiles}}," != *,usb,* || ",{{profiles}}," == *,desktop,* || ",{{profiles}}," == *,baremetal,* ]] \
        || { echo "Profil usb : avec desktop ou baremetal uniquement" >&2; exit 1; }
    mkdir -p logs
    ssh {{remote}} 'cd {{rdir}} && rm -rf {{out}} && mkdir {{out}} && GNUPGHOME="$PWD/mkosi.gnupg" UPDATE_URL="{{update_url}}" UPDATE_KEYS=. mkosi --profile={{profiles}} -B -ff build' 2>&1 | tee "logs/{{stamp}}_build-srv.log"

# Télécharge le dernier build serveur : image, partitions et UKI (compressées par mkosi), SHA256SUMS et sa signature
[group('build')]
fetch:
    #!/usr/bin/env bash
    set -euo pipefail
    v=$(ssh {{remote}} 'cat {{rdir}}/mkosi.version')
    echo "Version : $v"
    mkdir -p {{out}}
    # Marqueurs du build précédent : remplacés par ceux du serveur (lus par just deploy / deploy-test)
    rm -f {{out}}/update-url {{out}}/dev-build
    # Image disque (<image>_<v>_<arch>.*), extensions (<nom>/<nom>_<v>.raw.zst) et marqueurs, sans l'arbre core/
    # Images brutes exclues : just burn et just vm-usb décompressent l'image de la clé (.usb.raw.zst)
    rsync -a --info=progress2 --prune-empty-dirs --exclude='/core/' --exclude="/*_${v}_*.raw" \
        --include="*_${v}[._]*" --include='SHA256SUMS*' --include='/update-url' --include='/dev-build' \
        --include='*/' --exclude='*' \
        "{{remote}}:{{rdir}}/{{out}}/" {{out}}/
    echo "$v" > mkosi.version
    ls -lsh {{out}}/

# device : le disque entier (/dev/sdX), jamais une partition. Tout son contenu est effacé
# Écrit l'image de la clé du dernier build usb sur une clé USB (GPT ajustée à la taille de la clé)
[group('build')]
burn device: docker-image usb-raw
    #!/usr/bin/env bash
    set -euo pipefail
    [[ -b "{{device}}" ]] || { echo "{{device}} n'est pas un périphérique bloc" >&2; exit 1; }
    # Refuse un disque monté : une erreur de chemin ne doit pas effacer le poste
    [[ -z "$(lsblk -no MOUNTPOINTS "{{device}}" | tr -d '[:space:]')" ]] \
        || { echo "{{device}} (ou une de ses partitions) est monté : abandon" >&2; exit 1; }
    img="{{out}}/CCBDos_$(cat mkosi.version 2>/dev/null || true)_x86-64.usb.raw"
    echo "Image : $img"
    echo "Clé   : {{device}} ($(lsblk -dno SIZE,MODEL "{{device}}"))"
    read -rp "Tout le contenu de {{device}} sera effacé. Continuer ? [o/N] " ok
    [[ "$ok" == o ]] || exit 1
    {{docker}} -v /dev:/dev {{image}} box -- systemd-repart --no-pager --pretty=no --offline=yes --empty=force --dry-run=no --definitions=/ --copy-from="$img" "{{device}}"

# Image de la clé décompressée : systemd-repart --copy-from ne lit pas le zstd
# burn et vm-usb lancent la commande de mkosi burn dans mkosi box : mkosi burn lit l'historique du dernier
# build local (.mkosi-private/history), pas celui récupéré par just fetch, et chercherait une autre image
[private]
usb-raw:
    #!/usr/bin/env bash
    set -euo pipefail
    img="{{out}}/CCBDos_$(cat mkosi.version 2>/dev/null || true)_x86-64.usb.raw"
    [[ -f "$img.zst" ]] || { echo "Aucune image de clé ($img.zst) : lancer 'just build desktop,usb' ou 'just fetch'" >&2; exit 1; }
    [[ -f "$img" ]] || zstd -d -q "$img.zst" -o "$img"

# Génère docs/getting-started/image-contents.md (paquets de l'image et des bundles) depuis le dernier build du profil cible (refuse un build dev ou test)
[group('build')]
packages target="desktop":
    #!/usr/bin/env bash
    set -euo pipefail
    # Python de la doc (.venv) s'il existe, sinon celui de la machine
    py=python3
    [[ -x .venv/bin/python ]] && py=.venv/bin/python
    "$py" scripts/package-inventory --profile {{target}}

[private]
shell-srv:
    ssh -t {{remote}} 'cd {{rdir}} && exec bash -l'

# mkosi tourne sans root sur le serveur : c'est mkosi qui supprime ses fichiers (UID secondaires)
[private]
clean-srv:
    ssh {{remote}} 'cd {{rdir}} && mkosi -fff clean && rm -rf {{out}} mkosi.tools.manifest'

# --- Docker ----------------------------------------------------------------

# Image Docker de build (instantané si env/Dockerfile n'a pas changé)
[private]
docker-image:
    docker build -t {{image}} env/

# Build en local dans Docker (images précédentes supprimées), log horodaté
# keys : . (clés de dev) ou release (clés de publication) ; url : serveur inscrit dans l'image
[private]
build-docker profiles keys="." url=update_url: docker-image
    test -f {{keys}}/mkosi.key && test -f {{keys}}/mkosi.crt \
        || { echo "Clé de signature verity absente ({{keys}}/mkosi.key) : lancer 'just genkey'" >&2; exit 1; }
    test -f {{keys}}/mkosi.gnupg/import-pubring.pgp \
        || { echo "Clé GPG absente ({{keys}}/mkosi.gnupg/) : lancer 'just gpgkey'" >&2; exit 1; }
    [[ ",{{profiles}}," != *,dev,* ]] || test -f {{tls}}/ca/ccbdos-dev-ca.crt \
        || { echo "Profil dev : CA de dev absente ({{tls}}/ca/) : lancer 'just tls'" >&2; exit 1; }
    [[ ",{{profiles}}," != *,usb,* || ",{{profiles}}," == *,desktop,* || ",{{profiles}}," == *,baremetal,* ]] \
        || { echo "Profil usb : avec desktop ou baremetal uniquement" >&2; exit 1; }
    mkdir -p logs
    docker run --rm -v "$PWD":/work --entrypoint rm {{image}} -rf {{out}}
    mkdir {{out}}
    {{docker}} -e GNUPGHOME=/work/{{keys}}/mkosi.gnupg -e UPDATE_URL="{{url}}" -e UPDATE_KEYS="{{keys}}" {{image}} \
        --profile={{profiles}} \
        --secure-boot-key={{keys}}/mkosi.key --secure-boot-certificate={{keys}}/mkosi.crt \
        --verity-key={{keys}}/mkosi.key --verity-certificate={{keys}}/mkosi.crt \
        -B -ff build 2>&1 | tee "logs/{{stamp}}_build-docker.log"
    docker run --rm -v "$PWD":/work --entrypoint chown {{image}} -R "$(id -u):$(id -g)" {{out}} mkosi.version .mkosi-private {{keys}}/mkosi.gnupg

[private]
shell-docker: docker-image
    {{docker}} -it --entrypoint bash {{image}}

# Fichiers créés en root par le conteneur : suppression depuis le conteneur
[private]
clean-docker: docker-image
    docker run --rm -v "$PWD":/work --entrypoint rm {{image}} -rf {{out}} mkosi.cache mkosi.tools mkosi.tools.manifest .mkosi-private

# --- Publication -----------------------------------------------------------
# Clés de publication (release/, ignoré par git) : créées une fois, sur le poste de publication.
# Jamais copiées sur le serveur de build ni sur le VPS (docs/adr/0012-update-server-release-keys.md).

# Crée les clés de publication : verity et Secure Boot, GPG des SHA256SUMS
[group('release')]
release-keys:
    #!/usr/bin/env bash
    set -euo pipefail
    test ! -e {{rel}} || { echo "Clés de publication déjà présentes ({{rel}}/) : rien n'est fait" >&2; exit 1; }
    mkdir -m 700 {{rel}} {{rel}}/mkosi.gnupg
    # Verity et Secure Boot : même format que mkosi genkey
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=CCBDos release" \
        -keyout {{rel}}/mkosi.key -out {{rel}}/mkosi.crt
    # GPG : signe SHA256SUMS, clé publique livrée dans l'image (finalize-update-source)
    gpg --homedir {{rel}}/mkosi.gnupg --batch --passphrase '' \
        --quick-gen-key "CCBDos release <release@ccbdos.invalid>" ed25519 sign never
    gpg --homedir {{rel}}/mkosi.gnupg --export > {{rel}}/mkosi.gnupg/import-pubring.pgp
    gpgconf --homedir {{rel}}/mkosi.gnupg --kill gpg-agent
    echo "Clés de publication créées dans {{rel}}/ : à sauvegarder hors ligne"

# Build de publication d'une cible : clés release/, serveur du projet ; jamais de profil dev ni test
[group('release')]
release target usb="":
    #!/usr/bin/env bash
    set -euo pipefail
    [[ " {{targets}} " == *" {{target}} "* ]] \
        || { echo "Cible '{{target}}' : une seule cible parmi {{targets}}, sans option" >&2; exit 1; }
    [[ -z "{{usb}}" || "{{usb}}" == usb ]] || { echo "Deuxième argument : usb ou rien" >&2; exit 1; }
    test -f {{rel}}/mkosi.gnupg/import-pubring.pgp || { echo "Pas de clés de publication : lancer 'just release-keys'" >&2; exit 1; }
    profiles={{target}}
    [[ -z "{{usb}}" ]] || profiles+=,usb
    just build-docker "$profiles" {{rel}} "{{release_url}}{{target}}/"

# Publie le dernier build release d'une cible (compte ccbdos-release)
[group('release')]
deploy target:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ " {{targets}} " == *" {{target}} "* ]] || { echo "Cible '{{target}}' inconnue : {{targets}}" >&2; exit 1; }
    test ! -e {{out}}/dev-build \
        || { echo "{{out}} contient un build dev : jamais publié dans images/, lancer 'just release {{target}}'" >&2; exit 1; }
    url="{{release_url}}{{target}}/"
    [[ "$(cat {{out}}/update-url 2>/dev/null)" == "$url" ]] \
        || { echo "{{out}} n'est pas un build release de {{target}} (URL attendue : $url) : lancer 'just release {{target}}'" >&2; exit 1; }
    just push {{rel}} {{publish}}:{{target}}/

# Publie le build courant (dev compris) dans test/<nom>/ (compte ccbdos-test), pour tester une mise à jour depuis le VPS
[group('release')]
deploy-test:
    #!/usr/bin/env bash
    set -euo pipefail
    [[ "$(cat {{out}}/update-url 2>/dev/null)" == "{{test_url}}" ]] \
        || { echo "Le build ne pointe pas vers le VPS ({{test_url}}) : CCBD_UPDATE_SERVER=vps just build <cible>,dev" >&2; exit 1; }
    just push . {{publish_test}}:

# Vérifie les SHA256SUMS (image disque et bundles) avec la clé publique de keys, puis rsync vers dest
[private]
push keys dest:
    #!/usr/bin/env bash
    set -euo pipefail
    for d in {{out}} {{out}}/*/; do
        [[ -f "$d/SHA256SUMS" ]] || continue
        gpgv --keyring "$PWD/{{keys}}/mkosi.gnupg/import-pubring.pgp" "$d/SHA256SUMS.gpg" "$d/SHA256SUMS" 2>/dev/null \
            || { echo "$d/SHA256SUMS n'est pas signé par la clé de {{keys}}/mkosi.gnupg" >&2; exit 1; }
    done
    echo "Publication de $(cat mkosi.version) vers {{dest}} ($(cat {{out}}/update-url))"
    # --delay-updates : les fichiers changent tous à la fin, un client ne voit pas une version à moitié publiée
    rsync --recursive --links --compress --verbose --prune-empty-dirs --delay-updates --delete-after \
        --exclude='/core/' --exclude='/.mkosi-private/' \
        --include='SHA256SUMS' --include='SHA256SUMS.gpg' \
        --include='/*.efi' --include='/*.root-*.raw.zst' \
        --include='/*/' --include='/*/*.raw.zst' \
        --exclude='*' \
        {{out}}/ {{dest}}

# Paquet construit par just deb dans la branche gnome-setup-ccbdos-v2. Jamais remplacé : les branches qui l'épinglent
# doivent toujours le trouver. Affiche les lignes de mkosi.prepare
# Publie un paquet de gnome-setup dans images/packages/gnome-setup/ (compte ccbdos-release)
[group('release')]
gnome-setup-publish deb:
    #!/usr/bin/env bash
    set -euo pipefail
    name="$(basename {{deb}})"
    [[ "$name" == ccbdos-gnome-setup_*_amd64.deb ]] || { echo "Paquet ccbdos-gnome-setup_<version>_amd64.deb attendu" >&2; exit 1; }
    ! curl -sfI "{{gs_url}}$name" >/dev/null \
        || { echo "{{gs_url}}$name existe déjà : un paquet publié n'est jamais remplacé" >&2; exit 1; }
    # rsync crée les dossiers manquants de l'arborescence envoyée, pas ceux de la destination
    stage="$(mktemp -d)"
    trap 'rm -rf "$stage"' EXIT
    mkdir -p "$stage/packages/gnome-setup"
    cp {{deb}} "$stage/packages/gnome-setup/"
    rsync --recursive --verbose "$stage/packages" {{publish}}:
    sum="$(curl -sf "{{gs_url}}$name" | sha256sum | cut -d' ' -f1)"
    [[ "$sum" == "$(sha256sum {{deb}} | cut -d' ' -f1)" ]] || { echo "Le fichier servi diffère du paquet local" >&2; exit 1; }
    echo "Lignes de mkosi.installer/gnome-setup/mkosi.prepare :"
    echo "deb=$name"
    echo "sha256=$sum"

# --- libvirt ---------------------------------------------------------------

# Serveur de mise à jour local en HTTPS : sert mkosi.output sur https://192.168.122.1:8443/ (Ctrl-C pour arrêter)
[group('vm')]
serve-updates:
    #!/usr/bin/env bash
    set -euo pipefail
    test -f {{tls}}/server.crt || { echo "Certificat absent ({{tls}}/) : lancer 'just tls'" >&2; exit 1; }
    test -f {{out}}/SHA256SUMS.gpg || { echo "Rien à servir dans {{out}} : lancer 'just build <cible>,dev'" >&2; exit 1; }
    url="$(cat {{out}}/update-url 2>/dev/null || true)"
    [[ "$url" == "{{local_url}}" ]] \
        || echo "Attention : ce build pointe vers ${url:-?}, pas vers ce serveur local (CCBD_UPDATE_SERVER=local just build ...)" >&2
    ip -br addr | grep -qw '{{serve_ip}}' \
        || { echo "Adresse {{serve_ip}} absente : réseau libvirt 'default' arrêté ? (virsh {{virsh_c}} net-start default)" >&2; exit 1; }
    echo "Serveur de mise à jour : https://{{serve_ip}}:{{serve_port}}/ (version $(cat mkosi.version)), Ctrl-C pour arrêter"
    exec python3 - {{out}} {{tls}} {{serve_ip}} {{serve_port}} <<'EOF'
    import functools, http.server, ssl, sys

    root, tls, ip, port = sys.argv[1:]
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=root)
    server = http.server.ThreadingHTTPServer((ip, int(port)), handler)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(f"{tls}/server.crt", f"{tls}/server.key")
    server.socket = ctx.wrap_socket(server.socket, server_side=True)
    server.serve_forever()
    EOF

# (Re)crée et démarre la VM depuis le dernier build : mode = firstboot (questions, défaut) ou no-firstboot (prérempli)
[group('vm')]
vm-create mode="firstboot":
    #!/usr/bin/env bash
    set -euo pipefail
    [[ "{{mode}}" == firstboot || "{{mode}}" == no-firstboot ]] || { echo "Mode inconnu '{{mode}}' : firstboot ou no-firstboot" >&2; exit 1; }
    img="{{out}}/CCBDos_$(cat mkosi.version 2>/dev/null || true)_x86-64.raw.zst"
    [[ -f "$img" ]] || { echo "Aucune image dans {{out}} : lancer 'just build' ou 'just fetch'" >&2; exit 1; }
    # TPM2 émulé (swtpm) et firmware UEFI secure boot (OVMF) requis : on demande à libvirt ce qu'il
    # sait faire, indépendamment de la distribution (prérequis : docs/getting-started/vm.md)
    caps=$(LC_ALL=C virsh {{virsh_c}} domcapabilities --machine q35 --arch x86_64)
    grep -q "<value>emulator</value>" <<<"$caps" || { echo "TPM émulé indisponible : installer swtpm" >&2; exit 1; }
    sed -n "/<enum name='secure'>/,/<\/enum>/p" <<<"$caps" | grep -q "<value>yes</value>" \
        || { echo "Firmware UEFI secure boot indisponible : installer OVMF" >&2; exit 1; }
    echo "Image : $img"
    just vm-destroy
    # Copie de travail dans ~/.vm : l'image de build reste intacte
    mkdir -p {{vm_dir}}
    # Image compressée en zstd par mkosi (CompressOutput=) : décompressée dans ~/.vm, creuse
    zstd -d -q -f "$img" -o {{vm_dir}}/{{vm_name}}.raw
    truncate -s {{vm_disk}} {{vm_dir}}/{{vm_name}}.raw
    # Credentials systemd transmis via SMBIOS : clé SSH toujours, réponses de firstboot en mode no-firstboot
    creds=("ssh.authorized_keys.root=$(cat {{ssh_key}}.pub)")
    if [[ "{{mode}}" == no-firstboot ]]; then
        creds+=("system.hostname={{fb_hostname}}" "firstboot.locale={{fb_locale}}"
                "firstboot.keymap={{fb_keymap}}" "firstboot.timezone={{fb_timezone}}")
        # Assistants qui attendent une réponse à l'écran et bloquent le démarrage :
        #   systemd-homed-firstboot (desktop) : création d'un compte, bloque console et SSH
        #   systemd-cryptenroll-firstboot (initrd, /var chiffré) : clé de récupération de /var
        # Drop-in passé en credential (base64, plusieurs lignes) : l'assistant ne fait rien
        dropin=$(printf '[Service]\nExecStart=\nExecStart=true\n' | base64 -w0)
        creds+=("binary:systemd.unit-dropin.systemd-homed-firstboot.service=$dropin"
                "binary:systemd.unit-dropin.systemd-cryptenroll-firstboot.service=$dropin")
    fi
    sysinfo="type=smbios"
    # Préfixe "binary:" : valeur en base64, transmise par io.systemd.credential.binary:
    for i in "${!creds[@]}"; do
        c=${creds[$i]}
        if [[ $c == binary:* ]]; then sysinfo+=",oemStrings.entry$i=io.systemd.credential.binary:${c#binary:}"
        else sysinfo+=",oemStrings.entry$i=io.systemd.credential:$c"; fi
    done
    virt-install {{virsh_c}} \
        --import \
        --name {{vm_name}} \
        --vcpus {{vm_cpus}} \
        --ram {{vm_ram}} \
        --machine q35 \
        --boot uefi,firmware.feature0.name=secure-boot,firmware.feature0.enabled=yes,firmware.feature1.name=enrolled-keys,firmware.feature1.enabled=no \
        --tpm backend.type=emulator,backend.version=2.0,model=tpm-crb \
        --disk "path={{vm_dir}}/{{vm_name}}.raw,format=raw,bus=virtio" \
        --os-variant debian13 \
        --network network=default \
        --graphics spice \
        --video virtio \
        --channel spicevmc \
        --channel unix,target.type=virtio,target.name=org.qemu.guest_agent.0 \
        --console pty,target_type=serial \
        --sysinfo "$sysinfo" \
        --noautoconsole
    if [[ "{{mode}}" == firstboot ]]; then
        echo "VM {{vm_name}} démarrée : l'assistant de premier démarrage s'affiche dans la fenêtre"
        just vm-gui
    else
        echo "VM {{vm_name}} démarrée : 'just vm-console' ou 'just vm-ssh' pour s'y connecter"
    fi

# Démarre la VM si elle est arrêtée, puis ouvre son écran (vm-gui)
[group('vm')]
vm-start name=vm_name:
    #!/usr/bin/env bash
    set -euo pipefail
    virsh {{virsh_c}} dominfo {{name}} &>/dev/null || { echo "Pas de VM {{name}} : lancer 'just vm-create'" >&2; exit 1; }
    [[ $(LC_ALL=C virsh {{virsh_c}} domstate {{name}}) == running ]] || virsh {{virsh_c}} start {{name}}
    just vm-gui {{name}}

# Ouvre l'écran de la VM dans une fenêtre virt-viewer (détachée du terminal)
[group('vm')]
vm-gui name=vm_name:
    #!/usr/bin/env bash
    set -euo pipefail
    virsh {{virsh_c}} dominfo {{name}} &>/dev/null || { echo "Pas de VM {{name}} : lancer 'just vm-create'" >&2; exit 1; }
    if command -v virt-viewer &>/dev/null; then viewer=(virt-viewer)
    else viewer=(nix shell nixpkgs#virt-viewer --command virt-viewer); fi
    setsid -f "${viewer[@]}" {{virsh_c}} --wait {{name}} &>/dev/null

# Ouvre la console série de la VM, en la démarrant si elle est arrêtée (Ctrl-] pour sortir)
[group('vm')]
vm-console name=vm_name:
    #!/usr/bin/env bash
    set -euo pipefail
    virsh {{virsh_c}} dominfo {{name}} &>/dev/null || { echo "Pas de VM {{name}} : lancer 'just vm-create'" >&2; exit 1; }
    # LC_ALL=C : sinon domstate est traduit ("en cours d'exécution") et la comparaison échoue
    [[ $(LC_ALL=C virsh {{virsh_c}} domstate {{name}}) == running ]] || virsh {{virsh_c}} start {{name}}
    exec virsh {{virsh_c}} console {{name}}

# Se connecte en SSH (root) à la VM, via son adresse sur le réseau libvirt "default"
[group('vm')]
vm-ssh:
    #!/usr/bin/env bash
    set -euo pipefail
    ip=$(virsh --quiet {{virsh_c}} domifaddr {{vm_name}} --source lease | grep -Eo '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -1 || true)
    [[ -n "$ip" ]] || { echo "Pas d'adresse IP pour {{vm_name}} : VM démarrée ? (just vm-create)" >&2; exit 1; }
    exec ssh {{ssh_opt}} root@"$ip"

# VM os-ccbdos-usb, distincte de celle de vm-create ; disque interne vierge (/dev/vda) pour systemd-sysinstall
# VM démarrée sur une clé USB émulée (image de la clé du dernier build usb écrite sur un fichier)
[group('vm')]
vm-usb: docker-image usb-raw
    #!/usr/bin/env bash
    set -euo pipefail
    name={{vm_name}}-usb
    just vm-destroy "$name"
    mkdir -p {{vm_dir}}
    # Clé et disque interne : fichiers creux. systemd-repart écrit dans un fichier comme dans un disque
    truncate -s {{vm_usb}} {{vm_dir}}/$name.raw
    truncate -s {{vm_disk}} {{vm_dir}}/$name-disk.raw
    img="{{out}}/CCBDos_$(cat mkosi.version 2>/dev/null || true)_x86-64.usb.raw"
    {{docker}} -v {{vm_dir}}:/vm {{image}} box -- systemd-repart --no-pager --pretty=no --offline=yes --empty=force --dry-run=no --definitions=/ --copy-from="$img" /vm/$name.raw
    virt-install {{virsh_c}} \
        --import \
        --name "$name" \
        --vcpus {{vm_cpus}} \
        --ram {{vm_ram}} \
        --machine q35 \
        --boot uefi,firmware.feature0.name=secure-boot,firmware.feature0.enabled=yes,firmware.feature1.name=enrolled-keys,firmware.feature1.enabled=no \
        --tpm backend.type=emulator,backend.version=2.0,model=tpm-crb \
        --disk "path={{vm_dir}}/$name.raw,format=raw,bus=usb,removable=on,boot.order=1" \
        --disk "path={{vm_dir}}/$name-disk.raw,format=raw,bus=virtio,boot.order=2" \
        --os-variant debian13 \
        --network network=default \
        --graphics spice \
        --video virtio \
        --channel spicevmc \
        --console pty,target_type=serial \
        --noautoconsole
    echo "VM $name démarrée : menu systemd-boot, entrée Live System ou Install CCBDos"
    echo "Console série : virsh {{virsh_c}} console $name"
    just vm-gui "$name"

# VM en marche : retrait à chaud et dans la définition. Le fichier de la clé reste dans ~/.vm (vm-destroy le supprime).
# Retire la clé USB de la VM de vm-usb, après l'installation : le redémarrage se fait sur le disque interne
[group('vm')]
vm-usb-eject name=(vm_name + "-usb"):
    #!/usr/bin/env bash
    set -euo pipefail
    virsh {{virsh_c}} dominfo {{name}} &>/dev/null || { echo "Pas de VM {{name}} : lancer 'just vm-usb'" >&2; exit 1; }
    key={{vm_dir}}/{{name}}.raw
    if ! virsh {{virsh_c}} domblklist {{name}} | grep -qF "$key"; then
        echo "Clé déjà retirée de {{name}}"
    elif [[ $(LC_ALL=C virsh {{virsh_c}} domstate {{name}}) == running ]]; then
        virt-xml {{virsh_c}} {{name}} --remove-device --disk path="$key" --update \
            || { echo "Retrait à chaud refusé : éteindre la VM ('virsh {{virsh_c}} destroy {{name}}') puis relancer" >&2; exit 1; }
    else
        virt-xml {{virsh_c}} {{name}} --remove-device --disk path="$key"
    fi
    virsh {{virsh_c}} domblklist {{name}}

# name : os-ccbdos par défaut, os-ccbdos-usb pour la VM de vm-usb (clé et disque interne)
# Arrête et supprime la VM (définition, variables EFI, état du TPM émulé et disques dans ~/.vm)
[group('vm')]
vm-destroy name=vm_name:
    #!/usr/bin/env bash
    set -euo pipefail
    if virsh {{virsh_c}} dominfo {{name}} &>/dev/null; then
        virsh {{virsh_c}} destroy {{name}} &>/dev/null || true
        # --nvram : clés secure boot enrôlées effacées, le firmware repart en mode setup
        # --tpm   : état swtpm effacé, le TPM repart vierge
        virsh {{virsh_c}} undefine {{name}} --nvram --tpm
    fi
    rm -f {{vm_dir}}/{{name}}.raw {{vm_dir}}/{{name}}-disk.raw

# --- Tests -----------------------------------------------------------------

# Garde le dernier build test comme version N (test-previous/), avant de construire N+1
[group('test')]
test-keep:
    rm -rf test-previous
    mkdir test-previous
    cp -a {{out}}/CCBDos-test_* {{out}}/SHA256SUMS* test-previous/
    # Chaque bundle : dossier de mkosi.output/ avec un SHA256SUMS (core n'en a pas)
    for d in {{out}}/*/; do if [[ -f "$d/SHA256SUMS" ]]; then cp -a "${d%/}" test-previous/; fi; done
    cp mkosi.version test-previous/mkosi.version

# En local uniquement, pas sur srv : les builds passent par Docker et les tests démarrent une VM avec /dev/kvm.
# test-previous/ est supprimé à la fin, pour que 'just test' reprenne ensuite le dernier build

# Tous les tests, ab-update compris (deux builds 'desktop,test') : en local uniquement
[group('test')]
test-all:
    #!/usr/bin/env bash
    set -euo pipefail
    trap 'rm -rf test-previous' EXIT
    just build desktop,test docker
    just test-keep
    just build desktop,test docker
    just test

# Lance les tests autopkgtest sur le dernier build 'desktop,test'
[group('test')]
test:
    #!/usr/bin/env bash
    set -euo pipefail
    version=$(cat mkosi.version 2>/dev/null || true)
    current={{out}}
    next=
    # Version gardée par test-keep et différente du dernier build : elle est testée, le dernier build sert de N+1
    if [[ -f test-previous/mkosi.version && $(cat test-previous/mkosi.version) != "$version" ]]; then
        version=$(cat test-previous/mkosi.version)
        current=test-previous
        next={{out}}
    fi
    img="$current/CCBDos-test_${version}_x86-64.raw.zst"
    [[ -f "$img" ]] || { echo "Aucune image test dans $current : lancer 'just build desktop,test'" >&2; exit 1; }
    # autopkgtest échange avec la VM par un dossier partagé en 9p, absent du noyau cloud : refusé avant de démarrer
    if grep -aq -- '-cloud-amd64' "${img%.raw.zst}.efi"; then
        echo "Image cloudimg : autopkgtest a besoin du 9p, absent du noyau cloud. Lancer 'just build desktop,test'" >&2
        exit 1
    fi
    for cmd in autopkgtest qemu-system-x86_64 qemu-img swtpm zstd; do
        command -v "$cmd" >/dev/null || { echo "$cmd absent (prérequis : docs/development/tests.md)" >&2; exit 1; }
    done
    [[ -f /usr/share/OVMF/OVMF_CODE_4M.secboot.fd ]] || { echo "Firmware UEFI secure boot absent : installer ovmf" >&2; exit 1; }
    [[ -w /dev/kvm ]] || { echo "/dev/kvm inaccessible : ajouter l'utilisateur au groupe kvm" >&2; exit 1; }
    mkdir -p {{vm_dir}}
    zstd -d -q -f "$img" -o {{vm_dir}}/ccbdos-test.raw
    qemu-img convert -O qcow2 {{vm_dir}}/ccbdos-test.raw {{vm_dir}}/ccbdos-test.qcow2
    rm -f {{vm_dir}}/ccbdos-test.raw
    # Espace libre pour /var, créé au premier démarrage (comme dans vm-create)
    qemu-img resize {{vm_dir}}/ccbdos-test.qcow2 {{vm_disk}}
    tests/autopkgtest/autopkgtest.sh {{vm_dir}}/ccbdos-test.qcow2 "$current" $next
