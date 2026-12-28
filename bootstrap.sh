#!/usr/bin/env bash
# lnch remote bootstrap for bash/zsh boxes:
#   curl -fsSL https://raw.githubusercontent.com/alexandrosm/lnch/main/bootstrap.sh | bash
# Optional: ./bootstrap.sh vX.Y.Z installs that tagged release (default: latest release,
# falling back to the main branch when the API is unreachable). Tagged downloads
# are SHA256-verified against the release's SHA256SUMS.
set -euo pipefail

REPO="https://github.com/alexandrosm/lnch"
API="https://api.github.com/repos/alexandrosm/lnch"
DEST="${HOME:?HOME must be set}/.lnch"
LEGACY_DEST="$HOME/.project-starter"
VERSION="${1:-}"

listed_checksum() {
    local digest filename
    while read -r digest filename || [[ -n "$digest" ]]; do
        filename=${filename%$'\r'}
        if [[ ${filename#\*} == "$1" && $digest =~ ^[[:xdigit:]]{64}$ ]]; then
            printf '%s' "$digest" | tr 'A-F' 'a-f'
            return
        fi
    done < "$WORK_DIR/SHA256SUMS"
}

fetch_release() {
    local url="$REPO/releases/download/$VERSION" asset="lnch-$VERSION.tar.gz" expected actual
    curl -fsSL "$url/SHA256SUMS" -o "$WORK_DIR/SHA256SUMS"
    expected=$(listed_checksum "$asset")
    if [[ -z "$expected" ]]; then
        # Releases before v1.7.0 have only a zip.
        asset="lnch-$VERSION.zip"
        expected=$(listed_checksum "$asset")
    fi
    [[ -n "$expected" ]] || { echo "SHA256SUMS lists no archive for $VERSION" >&2; exit 1; }
    curl -fsSL "$url/$asset" -o "$WORK_DIR/$asset"
    read -r actual _ < <(sha256sum -b "$WORK_DIR/$asset")
    [[ $actual == "$expected" ]] || { echo "checksum mismatch for $asset" >&2; exit 1; }
    echo 'checksum verified'
    if [[ $asset == *.zip ]]; then
        unzip -q "$WORK_DIR/$asset" -d "$payload"
    else
        tar -xz -C "$payload" < "$WORK_DIR/$asset"
    fi
}

if [[ -e "$DEST/.git" ]]; then
    if [[ -n "$VERSION" && "$VERSION" != main ]]; then
        echo "$DEST is a Git checkout, so a release cannot be installed over it." >&2
        echo "To switch it to $VERSION, run: git -C \"$DEST\" checkout $VERSION" >&2
        exit 1
    fi
    echo 'updating existing clone...'
    git -C "$DEST" pull --ff-only
else
    if [[ -z "$VERSION" ]]; then
        echo 'resolving latest release...'
        if VERSION=$(curl -fsSL "$API/releases/latest" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p') && [[ -n "$VERSION" ]]; then
            echo "latest release: $VERSION"
        else
            echo 'could not resolve the latest release; falling back to the main branch'
            VERSION=main
        fi
    fi

    WORK_DIR=$(mktemp -d)
    trap 'rm -rf -- "$WORK_DIR"' EXIT
    payload="$WORK_DIR/payload"
    mkdir "$payload"
    if [[ $VERSION == main ]]; then
        if [[ ! -e "$DEST" ]] && command -v git >/dev/null 2>&1; then
            git clone --depth 1 "$REPO.git" "$payload"
        else
            curl -fsSL "$REPO/archive/refs/heads/main.tar.gz" | tar -xz -C "$payload" --strip-components=1
        fi
    else
        fetch_release
    fi

    for required in Lnch.ps1 entry.ps1 install.sh shell/lnch.sh; do
        [[ -f "$payload/$required" ]] || { echo "payload missing $required; installation unchanged" >&2; exit 1; }
    done
    # Projects and the optional agents.json can live alongside shipped files.
    mkdir -p "$DEST"
    cp -R "$payload/." "$DEST/"
fi

bash "$DEST/install.sh"
if [[ -d "$LEGACY_DEST" ]]; then
    echo "left $LEGACY_DEST in place; check it for projects before removing it"
fi

echo ''
echo 'done. open a NEW terminal, then:  lnch my-project'
