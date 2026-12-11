# Conteneur de build du paquet ccbdos-gnome-setup (just deb) : Debian forky, comme l'image CCBDos
FROM debian:forky
RUN apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
    ca-certificates git cargo rustc meson ninja-build pkg-config blueprint-compiler gettext \
    libgtk-4-dev libadwaita-1-dev libgnome-desktop-4-dev libappstream-dev libglib2.0-dev-bin \
    desktop-file-utils appstream systemd-dev dpkg-dev && rm -rf /var/lib/apt/lists/*
