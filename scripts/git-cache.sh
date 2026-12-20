#!/bin/bash
# Checks out REF of REPO into DEST through a bare mirror kept in CACHE_DIR.
# The mirror holds every branch and tag and is updated on each call; without network the cached
# copy is used. Usage: git-cache.sh CACHE_DIR REPO REF DEST [TAG_GLOB]
# With an empty REF, the newest tag matching TAG_GLOB (by version order) is checked out.
set -euo pipefail
CACHE=$1 REPO=$2 REF=$3 DEST=$4 TAG_GLOB=${5:-}

name=$(printf '%s' "$REPO" | sed -E 's#^[a-z+]+://##; s#\.git$##; s#[^A-Za-z0-9._-]+#_#g')
MIRROR="$CACHE/$name.git"

if [ ! -d "$MIRROR" ]; then
    echo ">> Creating git cache $MIRROR"
    mkdir -p "$CACHE"
    git init -q --bare "$MIRROR"
    git -C "$MIRROR" remote add origin "$REPO"
    git -C "$MIRROR" config remote.origin.fetch '+refs/heads/*:refs/heads/*'
    git -C "$MIRROR" config --add remote.origin.fetch '+refs/tags/*:refs/tags/*'
fi

echo ">> Updating git cache $MIRROR"
if git -C "$MIRROR" fetch -q --prune origin; then
    # Follow the remote's default branch, so REF=HEAD means what it means upstream.
    head=$(git -C "$MIRROR" ls-remote --symref origin HEAD | awk '/^ref:/ {print $2; exit}')
    if [ -n "$head" ]; then git -C "$MIRROR" symbolic-ref HEAD "$head"; fi
else
    echo "WARNING: cannot fetch $REPO, using the cached copy" >&2
fi

if [ -z "$REF" ]; then
    REF=$(git -C "$MIRROR" tag -l "$TAG_GLOB" --sort=-version:refname | head -n 1)
    [ -n "$REF" ] || { echo "No tag in $REPO matches '$TAG_GLOB'" >&2; exit 1; }
    echo ">> Newest tag matching '$TAG_GLOB': $REF"
fi

if ! commit=$(git -C "$MIRROR" rev-parse -q --verify "$REF^{commit}"); then
    # Not a branch, tag or known commit: ask the remote for it (e.g. a commit on no branch).
    git -C "$MIRROR" fetch -q origin "$REF"
    commit=$(git -C "$MIRROR" rev-parse FETCH_HEAD)
fi

rm -rf "$DEST"
git clone -q --shared --no-checkout "$MIRROR" "$DEST"
git -C "$DEST" checkout -q --detach "$commit"
echo ">> Checked out $REPO $REF ($commit)"
