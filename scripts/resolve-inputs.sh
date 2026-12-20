#!/bin/bash
# Prints the current concrete value of every build input that the Containerfile leaves floating,
# as KEY=VALUE lines for ./build.sh -i. A build given these values can be repeated identically.
#
#   BASE_IMAGE          ubuntu:22.04 pinned to the digest it has now
#   UBUNTU_SNAPSHOT     the Ubuntu archive as of now (snapshot.ubuntu.com)
#   SDL_VERSION         the latest SDL 3 release
#   LINUXDEPLOY_*, APPIMAGETOOL_*, RUNTIME_*
#                       the latest dated (not "continuous") release of each tool, with its SHA-256
#
# Needs curl, jq and sha256sum. Set GITHUB_TOKEN to avoid GitHub API rate limits.
# Usage: scripts/resolve-inputs.sh > build-inputs.env
set -euo pipefail

github() {
    curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} \
        -H "Accept: application/vnd.github+json" "https://api.github.com/repos/$1"
}

# URL of ASSET in the newest release of REPO that is not "continuous" or a prerelease.
latest_dated_asset() {
    github "$1/releases?per_page=30" | jq -r --arg asset "$2" '
        [.[] | select(.tag_name != "continuous" and (.prerelease | not) and (.draft | not))
             | select(any(.assets[]; .name == $asset))][0]
        | .assets[] | select(.name == $asset) | .browser_download_url'
}

sha256_of() {
    curl -fsSL "$1" | sha256sum | cut -d' ' -f1
}

image="library/ubuntu" tag="22.04"
token=$(curl -fsSL "https://auth.docker.io/token?service=registry.docker.io&scope=repository:$image:pull" | jq -r .token)
digest=$(curl -fsSI -H "Authorization: Bearer $token" \
    -H "Accept: application/vnd.oci.image.index.v1+json" \
    -H "Accept: application/vnd.docker.distribution.manifest.list.v2+json" \
    "https://registry-1.docker.io/v2/$image/manifests/$tag" \
    | tr -d '\r' | awk 'tolower($1) == "docker-content-digest:" {print $2}')
[ -n "$digest" ] || { echo "Cannot resolve the digest of $image:$tag" >&2; exit 1; }
echo "BASE_IMAGE=docker.io/$image:$tag@$digest"

echo "UBUNTU_SNAPSHOT=$(date -u +%Y%m%dT%H%M%SZ)"

sdl=$(github libsdl-org/SDL/releases/latest | jq -r .tag_name)
case "$sdl" in release-3.*) ;; *) echo "Unexpected latest SDL release: $sdl" >&2; exit 1 ;; esac
echo "SDL_VERSION=${sdl#release-}"

for spec in LINUXDEPLOY:linuxdeploy/linuxdeploy:linuxdeploy-x86_64.AppImage \
            APPIMAGETOOL:AppImage/appimagetool:appimagetool-x86_64.AppImage \
            RUNTIME:AppImage/type2-runtime:runtime-x86_64; do
    IFS=: read -r key repo asset <<< "$spec"
    url=$(latest_dated_asset "$repo" "$asset")
    [ -n "$url" ] && [ "$url" != null ] || { echo "No dated release of $repo has $asset" >&2; exit 1; }
    echo "${key}_URL=$url"
    echo "${key}_SHA256=$(sha256_of "$url")"
done
