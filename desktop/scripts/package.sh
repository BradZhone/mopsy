#!/usr/bin/env bash
# Packages a release build of mopsy-desktop (after `swift build -c release --product mopsy-desktop --static-swift-stdlib`
# in desktop/) as a tarball and a .deb, each with a .sha256:
#
#   desktop/scripts/package.sh VERSION ARCH BINARY OUT-DIR
#     → OUT-DIR/mopsy-desktop-VERSION-linux-ARCH.tar.gz   (ARCH: x86_64 or aarch64)
#       OUT-DIR/mopsy-desktop_DEBVERSION_DEBARCH.deb      (Depends worked out by dpkg-shlibdeps: libgtk-4-1, libc6, ...)
#
# Needs dpkg-dev (dpkg-deb, dpkg-shlibdeps) and the GTK 4 runtime the binary links.
set -euo pipefail

VERSION="$1"; ARCH="$2"; BIN="$3"; OUT="$4"
NAME="mopsy-desktop-$VERSION-linux-$ARCH"
mkdir -p "$OUT"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

strip -o "$WORK/mopsy-desktop" "$BIN"
chmod 0755 "$WORK/mopsy-desktop"
# The binary reports the version it was built as; a mismatch means Version.swift wasn't bumped.
got=$("$WORK/mopsy-desktop" --version)
[ "$got" = "mopsy-desktop ${VERSION%%-*}" ] || [ "$got" = "mopsy-desktop $VERSION" ] || { echo "binary says '$got', expected $VERSION" >&2; exit 1; }

tar -czf "$OUT/$NAME.tar.gz" -C "$WORK" mopsy-desktop
(cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256")

case "$ARCH" in
  x86_64) DEBARCH=amd64 ;;
  aarch64) DEBARCH=arm64 ;;
  *) echo "unknown arch $ARCH" >&2; exit 1 ;;
esac
# 1.5.0-rc.1 sorts before 1.5.0 in Debian only as 1.5.0~rc.1.
DEBVERSION="${VERSION//-/\~}"
ROOT="$WORK/deb"
mkdir -p "$ROOT/DEBIAN" "$ROOT/usr/bin" "$ROOT/usr/share/doc/mopsy-desktop"
cp "$WORK/mopsy-desktop" "$ROOT/usr/bin/"
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
{
  echo "Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/"
  echo "Upstream-Name: Mopsy"
  echo "Source: https://github.com/BradZhone/mopsy"
  echo
  echo "Files: *"
  echo "License: MIT"
  sed 's/^/ /; s/^ $/ ./' "$HERE/LICENSE"
} > "$ROOT/usr/share/doc/mopsy-desktop/copyright"

# dpkg-shlibdeps reads the libraries the binary links and names the packages (and versions) that provide them.
mkdir -p "$WORK/shlibs/debian"
printf 'Source: mopsy-desktop\n\nPackage: mopsy-desktop\nArchitecture: any\n' > "$WORK/shlibs/debian/control"
DEPENDS=$(cd "$WORK/shlibs" && dpkg-shlibdeps -O "$ROOT/usr/bin/mopsy-desktop" 2>/dev/null | sed -n 's/^shlibs:Depends=//p')
case "$DEPENDS" in *libgtk-4-1*) ;; *) echo "dpkg-shlibdeps found no GTK 4 dependency: '$DEPENDS'" >&2; exit 1 ;; esac

cat > "$ROOT/DEBIAN/control" <<EOF
Package: mopsy-desktop
Version: $DEBVERSION
Architecture: $DEBARCH
Maintainer: Mopsy <https://github.com/BradZhone/mopsy/issues>
Depends: $DEPENDS
Section: utils
Priority: optional
Homepage: https://github.com/BradZhone/mopsy
Installed-Size: $(du -sk "$ROOT/usr" | cut -f1)
Description: Mopsy's panel as a native window on the Linux desktop
 mopsy-desktop is the panel window Mopsy's tray icon (mopsy tray) opens when
 you click it: memory, swap and paging, agents' requests to approve or deny,
 leftover processes, running tasks, apps, AI sessions, local models,
 containers, developer caches and servers, each with its actions.
 .
 It needs the mopsy command-line tool, packaged separately as a static binary.
 On GNOME the tray icon needs the AppIndicator extension (Ubuntu ships it).
EOF
DEB="mopsy-desktop_${DEBVERSION}_${DEBARCH}.deb"
dpkg-deb --root-owner-group --build "$ROOT" "$OUT/$DEB" > /dev/null
(cd "$OUT" && sha256sum "$DEB" > "$DEB.sha256")

echo "Depends: $DEPENDS"
ls -l "$OUT"
