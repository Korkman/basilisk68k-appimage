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

# Reproducible builds: every timestamp that ends up in the AppImage (__DATE__ in the code, file
# times in the squashfs) is the source commit's time, unless SOURCE_DATE_EPOCH is given.
if [ -z "${SOURCE_DATE_EPOCH:-}" ]; then
    if SOURCE_DATE_EPOCH=$(git -C "$SRC" log -1 --format=%ct 2>/dev/null); then :; else
        SOURCE_DATE_EPOCH=$(date +%s)
        echo "WARNING: source is not a git checkout, so the build is not reproducible" >&2
    fi
fi
export SOURCE_DATE_EPOCH
echo ">> SOURCE_DATE_EPOCH: $SOURCE_DATE_EPOCH ($(date -u -d "@$SOURCE_DATE_EPOCH" '+%F %T') UTC)"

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

# Build information, printed by the AppImage's --build-info. Everything in it is fixed for a given
# set of inputs, so it does not affect reproducibility. (The recipe's remote URL is left out: it
# differs between clones, e.g. ssh and https.)
src_commit=$(git -C "$SRC" rev-parse HEAD 2>/dev/null || echo "not a git checkout")
recipe_commit=$(git -C "$RECIPE" rev-parse HEAD 2>/dev/null || echo "not a git checkout")
if [ -n "$(git -C "$RECIPE" status --porcelain 2>/dev/null)" ]; then recipe_commit="$recipe_commit, with uncommitted changes"; fi
{
    echo "Basilisk68k AppImage"
    echo
    echo "Basilisk68k:       $VERSION"
    echo "  source:          ${B68K_SRC:+local tree, }$REPO"
    echo "  commit:          $src_commit"
    echo "  commit date:     $(date -u -d "@$SOURCE_DATE_EPOCH" '+%F %T') UTC"
    echo "AppImage recipe:   $recipe_commit"
    echo "Build environment: ${B68K_DISTRO:-unknown}, $(cat /etc/basilisk68k-compiler 2>/dev/null || echo "unknown compiler")"
    echo "CMake options:     ${CMAKE_EXTRA_ARGS:-(none)}"
    echo "Update info:       ${B68K_UPDATE_INFORMATION:-(none)}"
    echo
    echo "Build inputs (see BUILD.md, Reproducing a release):"
    sed 's/^/  /' /etc/basilisk68k-build-env 2>/dev/null || echo "  unknown"
} > "$DATA/build-info.txt"
chmod 644 "$DATA/build-info.txt"

install -Dm644 -t "$APPDIR/usr/share/metainfo" "$RECIPE/appimage/io.github.korkman.basilisk68k_appimage.appdata.xml"
ICON=/work/basilisk68k.png
rsvg-convert -w 256 -h 256 -o "$ICON" "$RECIPE/appimage/basilisk68k.svg"

echo ">> Bundling libraries"
OUTNAME="Basilisk68k-x86_64.AppImage"
export ARCH=x86_64
# libsane is bundled so the AppImage starts everywhere. It loads scanner backends from the
# Debian/Ubuntu path /usr/lib/x86_64-linux-gnu/sane, so scanning works on hosts that use it.
# libsane needs libusb, which linuxdeploy's excludelist leaves out, but minimal systems lack it.
linuxdeploy --appdir "$APPDIR" \
    --executable "$APPDIR/usr/bin/basilisk68k" \
    --custom-apprun "$RECIPE/appimage/AppRun" \
    --desktop-file "$RECIPE/appimage/io.github.korkman.basilisk68k_appimage.desktop" \
    --icon-file "$ICON" \
    --library "$(ldconfig -p | awk '/libusb-1.0.so.0 .*x86-64/ {print $NF; exit}')"

echo ">> Packing AppImage"
# File times are the last thing that differs between two builds of the same source.
find "$APPDIR" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
# e.g. B68K_UPDATE_INFORMATION="gh-releases-zsync|owner|repo|latest|Basilisk68k-x86_64.AppImage.zsync"
UPDATE_ARGS=()
if [ -n "${B68K_UPDATE_INFORMATION:-}" ]; then UPDATE_ARGS=(-u "$B68K_UPDATE_INFORMATION"); fi
rm -f "$OUT/$OUTNAME" "$OUT/$OUTNAME.zsync"
# mksquashfs takes the filesystem time from SOURCE_DATE_EPOCH too. With update information,
# appimagetool also writes a .zsync file into its working directory, /work.
appimagetool --runtime-file "$APPIMAGE_RUNTIME" "${UPDATE_ARGS[@]}" "$APPDIR" "$OUT/$OUTNAME"

chmod 755 "$OUT/$OUTNAME"
touch -d "@$SOURCE_DATE_EPOCH" "$OUT/$OUTNAME"
if [ ${#UPDATE_ARGS[@]} -gt 0 ]; then
    # Made again after the touch: the .zsync file records the AppImage's modification time.
    rm -f "/work/$OUTNAME.zsync"
    ( cd "$OUT" && zsyncmake -u "$OUTNAME" -o "$OUTNAME.zsync" "$OUTNAME" >/dev/null )
fi
( cd "$OUT" && sha256sum "$OUTNAME" > "$OUTNAME.sha256" )
echo ">> Done: out/$OUTNAME"
