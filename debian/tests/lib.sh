# Fonctions communes aux tests, à inclure : . "$(dirname "$0")/lib.sh"

# Monte un dossier de sorties de l'hôte (partage 9p ajouté par qemu.sh) : current ou next
share() {
    mkdir -p "/run/ccbd/$1"
    mountpoint -q "/run/ccbd/$1" || mount -t 9p -o trans=virtio,version=9p2000.L,ro "$1" "/run/ccbd/$1"
}

image_version() {
    (. /etc/os-release && echo "$IMAGE_VERSION")
}

# Identifiant de l'entrée systemd-boot d'une version ($1). $2 : option de la ligne de commande
# propre au profil UKI, vide pour l'entrée normale
boot_entry() {
    bootctl list --json=short | python3 -c '
import json, sys
version, option = sys.argv[1:]
special = {"systemd.factory_reset=1", "systemd.unit=emergency.target"}
for entry in json.load(sys.stdin):
    options = set(entry.get("options", "").split())
    if version in entry.get("id", "") and (option in options if option else not special & options):
        # systemd-boot nomme le profil principal sans suffixe : avec "@main", la demande est ignorée
        print(entry["id"].removesuffix("@main"))
        break
else:
    sys.exit("aucune entrée pour " + version + " " + option)
' "$1" "${2:-}"
}

# Aucune entrée de la clé d'installation (Live System, Install CCBDos) dans le menu du poste (ADR-0017)
no_installer_entries() {
    if bootctl list --json=short | grep -q -e 'Live System' -e 'Install CCBDos' -e 'fstab=no'; then
        bootctl list --no-pager >&2
        echo "entrée de la clé d'installation dans le menu du poste" >&2
        exit 1
    fi
}
