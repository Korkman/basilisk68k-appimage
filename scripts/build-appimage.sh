#!/bin/bash
# Runs inside the build container. Fetches basilisk68k, builds it and packs an AppImage.
#   /work/out      output directory (mounted from the host)
#   /work/recipe   this repository (mounted read-only)
#   /work/cache    persistent cache (mounted from the host's cache/): git mirrors, ccache
# Environment: B68K_REPO, B68K_REF, B68K_SRC (optional local source tree), CMAKE_EXTRA_ARGS,
#              B68K_UPDATE_INFORMATION (optional AppImage update information)
set -euo pipefail
umask 022

REPO=${B68K_REPO:-https://github.com/nerdistmonk/basilisk68k}
REF=${B68K_REF:-HEAD}
RECIPE=/work/recipe
OUT=/work/out
CACHE=/work/cache
SRC=/work/src
BUILD=/work/build
APPDIR=/work/AppDir

if [ -n "${B68K_SRC:-}" ]; then
    echo ">> Using local source tree $B68K_SRC"
    cp -a "$B68K_SRC" "$SRC"
else
    "$RECIPE/scripts/git-cache.sh" "$CACHE/git" "$REPO" "$REF" "$SRC"
fi
VERSION=$(git -C "$SRC" describe --tags --always 2>/dev/null || echo unknown)
case "$VERSION" in unknown) ;; *[!0-9a-f]*) ;; *) VERSION="g$VERSION" ;; esac
echo ">> Version: $VERSION"

export CCACHE_DIR="$CACHE/ccache" CCACHE_BASEDIR=/work CCACHE_MAXSIZE=${CCACHE_MAXSIZE:-2G}
ccache --zero-stats >/dev/null

echo ">> Configuring"
# shellcheck disable=SC2086
cmake -S "$SRC/src/Unix" -B "$BUILD" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_C_COMPILER_LAUNCHER=ccache -DCMAKE_CXX_COMPILER_LAUNCHER=ccache \
    ${CMAKE_EXTRA_ARGS:-}

echo ">> Building"
cmake --build "$BUILD"
ccache --show-stats | grep -iE 'hits|misses' || true

echo ">> Installing into AppDir"
rm -rf "$APPDIR"
DESTDIR="$APPDIR" cmake --install "$BUILD"
# gamepad_load_database() looks beside the executable before the compiled-in DATADIR.
install -m644 "$SRC/src/SDL/gamecontrollerdb.txt" "$APPDIR/usr/bin/"
install -Dm644 -t "$APPDIR/usr/share/doc/basilisk68k" "$SRC/readme.md" "$SRC/COPYING" "$SRC/docs/"*.md

# keycodes and tunconfig become appimage-*, which AppRun copies into the user's settings
# directory on every start, because the emulator cannot find them inside the AppImage.
DATA="$APPDIR/usr/share/basilisk68k"
appimage_header() {
    cat <<HEADER
# This is $1 from the Basilisk68k AppImage, copied here every time it starts.
# It is OVERWRITTEN ON EVERY START, unless it is identical or not writable.
# To change it, copy it to another name and point the emulator's settings to the copy.
#
HEADER
}
{ appimage_header appimage-keycodes; cat "$DATA/keycodes"; } > "$DATA/appimage-keycodes"
{ head -n 1 "$DATA/tunconfig"; appimage_header appimage-tunconfig; tail -n +2 "$DATA/tunconfig"; } > "$DATA/appimage-tunconfig"
chmod 644 "$DATA/appimage-keycodes"; chmod 755 "$DATA/appimage-tunconfig"
rm "$DATA/keycodes" "$DATA/tunconfig"

install -Dm644 -t "$APPDIR/usr/share/metainfo" "$RECIPE/appimage/io.github.korkman.basilisk68k_appimage.appdata.xml"
ICON=/work/basilisk68k.png
rsvg-convert -w 256 -h 256 -o "$ICON" "$RECIPE/appimage/basilisk68k.svg"

echo ">> Bundling libraries"
OUTNAME="Basilisk68k-x86_64.AppImage"
export ARCH=x86_64
# libsane is bundled so the AppImage starts everywhere. It loads scanner backends from the
# Debian/Ubuntu path /usr/lib/x86_64-linux-gnu/sane, so scanning works on hosts that use it.
# libsane needs libusb, which linuxdeploy's excludelist leaves out, but minimal systems lack it.
export LDAI_OUTPUT="$OUT/$OUTNAME"
# e.g. B68K_UPDATE_INFORMATION="gh-releases-zsync|owner|repo|latest|Basilisk68k-x86_64.AppImage.zsync"
# With update information, appimagetool also writes a .zsync file into its working directory.
unset UPDATE_INFORMATION
rm -f "$OUT/$OUTNAME.zsync" "/work/$OUTNAME.zsync"
if [ -n "${B68K_UPDATE_INFORMATION:-}" ]; then export LDAI_UPDATE_INFORMATION="$B68K_UPDATE_INFORMATION"; fi
linuxdeploy --appdir "$APPDIR" \
    --executable "$APPDIR/usr/bin/basilisk68k" \
    --custom-apprun "$RECIPE/appimage/AppRun" \
    --desktop-file "$RECIPE/appimage/io.github.korkman.basilisk68k_appimage.desktop" \
    --icon-file "$ICON" \
    --library "$(ldconfig -p | awk '/libusb-1.0.so.0 .*x86-64/ {print $NF; exit}')" \
    --output appimage

chmod 755 "$OUT/$OUTNAME"
if [ -f "/work/$OUTNAME.zsync" ]; then mv "/work/$OUTNAME.zsync" "$OUT/"; fi
( cd "$OUT" && sha256sum "$OUTNAME" > "$OUTNAME.sha256" )
echo ">> Done: out/$OUTNAME"
