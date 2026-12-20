#!/bin/bash
# Builds the basilisk68k AppImage inside a podman container.
# Usage: ./build.sh [-d DISTRO] [-r REF] [-R REPO] [-s SRC_DIR] [-- extra cmake args]
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
DISTRO=ubuntu-22.04
REF=HEAD
REPO=https://github.com/nerdistmonk/basilisk68k
SRC=
REBUILD=

usage() {
    cat <<USAGE
Usage: $0 [options] [-- extra cmake args]
  -d DISTRO   build environment, a directory under containers/ (default: $DISTRO)
              available: $(ls "$HERE/containers" | tr '\n' ' ')
  -r REF      git branch, tag or commit to build (default: $REF)
  -R REPO     git repository URL (default: $REPO)
  -s DIR      build a local source tree instead of fetching from git
  -n          rebuild the container image without the layer cache
              (cache/ keeps git mirrors and ccache; delete it to start over)
  -h          this help
The AppImage is written to out/.
USAGE
}

while getopts "d:r:R:s:nh" opt; do
    case $opt in
        d) DISTRO=$OPTARG ;;
        r) REF=$OPTARG ;;
        R) REPO=$OPTARG ;;
        s) SRC=$(cd "$OPTARG" && pwd) ;;
        n) REBUILD=--no-cache ;;
        h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done
shift $((OPTIND - 1))

CTX="$HERE/containers/$DISTRO"
[ -f "$CTX/Containerfile" ] || { echo "No such build environment: $DISTRO" >&2; exit 1; }
IMAGE="localhost/basilisk68k-appimage-builder:$DISTRO"

CACHE="$HERE/cache"
mkdir -p "$HERE/out" "$CACHE"

echo ">> Building container image $IMAGE"
# The volumes are only seen by RUN steps and do not affect layer caching.
podman build $REBUILD -t "$IMAGE" -f "$CTX/Containerfile" \
    -v "$HERE/scripts:/recipe-scripts:ro,z" -v "$CACHE:/cache:z" "$CTX"

MOUNTS=(-v "$HERE:/work/recipe:ro,z" -v "$HERE/out:/work/out:z" -v "$CACHE:/work/cache:z")
ENVS=(-e HOME=/tmp -e "B68K_UPDATE_INFORMATION=${B68K_UPDATE_INFORMATION:-}" -e "B68K_REPO=$REPO" -e "B68K_REF=$REF" -e "CMAKE_EXTRA_ARGS=$*")
if [ -n "$SRC" ]; then
    MOUNTS+=(-v "$SRC:/work/local-src:ro,z")
    ENVS+=(-e B68K_SRC=/work/local-src)
fi

echo ">> Running build in container"
# --userns=keep-id makes files in out/ belong to the calling user.
podman run --rm --userns=keep-id "${MOUNTS[@]}" "${ENVS[@]}" \
    "$IMAGE" /work/recipe/scripts/build-appimage.sh
