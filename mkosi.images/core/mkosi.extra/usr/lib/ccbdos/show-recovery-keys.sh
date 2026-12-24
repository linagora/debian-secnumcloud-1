# Écran des clés de recouvrement, inclus par ccbdos-sysinstall (ADR-0023) et ccbdos-recovery-keys-firstboot
# (ADR-0025). Seulement des commandes internes de bash : la clé USB peut être retirée pendant l'affichage.

# show_recovery_keys <titre> <consigne> <clés, une ligne "<volume> <clé>" par volume>
# Rend la main une fois "yes" tapé ; échoue si la console se ferme avant.
show_recovery_keys() {
    local level volume key answer=
    # Écran vidé, messages du noyau et de PID 1 coupés : les clés restent seules à l'écran jusqu'à la confirmation
    read -r level _ </proc/sys/kernel/printk
    echo 1 >/proc/sys/kernel/printk
    kill -s RTMIN+21 1
    # shellcheck disable=SC2064 # niveau lu maintenant
    trap "echo $level >/proc/sys/kernel/printk; kill -s RTMIN+20 1" EXIT

    printf '\033[H\033[2J\033[3J'
    echo "$1 - SAVE THE TWO RECOVERY KEYS"
    echo
    echo "The TPM2 opens /var and /home at each boot, without input. If it refuses (firmware update, Secure Boot"
    echo "change), each recovery key opens its volume. They are shown only once: keep them away from the workstation."
    echo
    while read -r volume key; do
        printf '  /%-5s \033[1m%s\033[0m\n\n' "$volume" "$key"
    done <<<"$3"
    echo "$2"
    until [[ "$answer" == yes ]]; do
        read -rp "Type 'yes' once both keys are saved: " answer || return 1
    done
    printf '\033[H\033[2J\033[3J'
}
