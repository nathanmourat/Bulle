#!/bin/bash
# Fabrique le .deb, le .rpm, l'AppImage et l'archive : linux.sh <programme> <version> <dossier de sortie>
set -euo pipefail
cd "$(dirname "$0")"; B=$(realpath "$1"); V=$2; mkdir -p "$3"; O=$(realpath "$3"); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
R=$T/racine; install -Dm755 "$B" "$R/usr/bin/bulle"; install -Dm644 bulle.desktop "$R/usr/share/applications/bulle.desktop"; install -Dm644 bulle.png "$R/usr/share/icons/hicolor/256x256/apps/bulle.png"; install -Dm644 ../logo.svg "$R/usr/share/icons/hicolor/scalable/apps/bulle.svg"

D=$T/deb; cp -r "$R" "$D"; mkdir "$D/DEBIAN"
cat > "$D/DEBIAN/control" <<F
Package: bulle
Version: $V
Architecture: amd64
Maintainer: Bulle <nathanmourat@users.noreply.github.com>
Installed-Size: $(du -sk "$R" | cut -f1)
Depends: libc6 (>= 2.35), libx11-6, libx11-xcb1, libxcursor1, libxi6, libxkbcommon0, libxkbcommon-x11-0, libgl1, fontconfig
Recommends: xdg-desktop-portal, network-manager
Section: utils
Priority: optional
Homepage: https://github.com/nathanmourat/Bulle
Description: Dock, recherche, taches et widgets
 Un dock avec loupe, une recherche, un centre de controle, des taches, des fiches et des widgets.
F
dpkg-deb --root-owner-group -Zxz --build "$D" "$O/bulle_${V}_amd64.deb" > /dev/null

cat > "$T/bulle.spec" <<F
Name: bulle
Version: $V
Release: 1
Summary: Dock, recherche, taches et widgets
License: LicenseRef-Aucune
URL: https://github.com/nathanmourat/Bulle
AutoReqProv: no
Requires: glibc >= 2.35, libX11, libX11-xcb, libXcursor, libXi, libxkbcommon, libxkbcommon-x11, libglvnd-glx, fontconfig
Recommends: xdg-desktop-portal, NetworkManager
%description
Un dock avec loupe, une recherche, un centre de controle, des taches, des fiches et des widgets.
%install
cp -r $R/. %{buildroot}/
%files
/usr/bin/bulle
/usr/share/applications/bulle.desktop
/usr/share/icons/hicolor/256x256/apps/bulle.png
/usr/share/icons/hicolor/scalable/apps/bulle.svg
F
rpmbuild -bb --target x86_64 --define "_topdir $T/rpm" --define "_build_id_links none" --define "debug_package %{nil}" --define "__strip /bin/true" "$T/bulle.spec" > /dev/null 2>&1; cp "$T"/rpm/RPMS/x86_64/*.rpm "$O/bulle-$V.x86_64.rpm"

# Outils AppImage : version fixe, empreinte vérifiée.
get() { curl -fsSL "$1" -o "$2"; echo "$3  $2" | sha256sum -c - > /dev/null; }
get https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage "$T/outil" ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
get https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 "$T/base" 2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
A=$T/Bulle.AppDir; cp -r "$R" "$A"; cp bulle.desktop bulle.png "$A/"; ln -s bulle.png "$A/.DirIcon"; ln -s usr/bin/bulle "$A/AppRun"; chmod +x "$T/outil"
ARCH=x86_64 "$T/outil" --appimage-extract-and-run --runtime-file "$T/base" --no-appstream "$A" "$O/Bulle-$V-x86_64.AppImage" > "$T/journal" 2>&1 || { cat "$T/journal"; exit 1; }

P=$T/bulle-$V; mkdir "$P"; cp "$B" bulle.desktop bulle.png "$P/"
cat > "$P/installer.sh" <<'F'
#!/bin/sh
# Installe Bulle dans le dossier personnel, sans droits d'administration.
set -e; cd "$(dirname "$0")"; mkdir -p ~/.local/bin ~/.local/share/applications ~/.local/share/icons/hicolor/256x256/apps
install -m755 bulle ~/.local/bin/bulle; install -m644 bulle.png ~/.local/share/icons/hicolor/256x256/apps/; sed "s|^Exec=.*|Exec=\"$HOME/.local/bin/bulle\"|" bulle.desktop > ~/.local/share/applications/bulle.desktop; echo "Bulle est dans le menu des applications."
F
chmod +x "$P/installer.sh"; tar -C "$T" --owner=0 --group=0 -czf "$O/bulle-$V-linux-x86_64.tar.gz" "bulle-$V"; ls -la "$O"
