#!/usr/bin/env bash
# The artifact is a build dependency. Never execute cached tools without verifying the archive.
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
version=2.11.1
digest=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
cache="$root/.work/sparkle/$version"
mkdir -p "$cache" "$1"
archive="$cache/Sparkle.tar.xz"
if [[ ! -f "$archive" ]]; then
    tmp="$(mktemp "$cache/download.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    path="https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz"
    for prefix in "" "https://gh-proxy.org/"; do
        if curl -qfsSL --connect-timeout 10 --max-time 120 --proto '=https' --proto-redir '=https' "$prefix$path" -o "$tmp" &&
           [[ "$(shasum -a 256 "$tmp" | cut -d' ' -f1)" == "$digest" ]]; then
            mv "$tmp" "$archive"
            break
        fi
    done
fi
[[ "$(shasum -a 256 "$archive" | cut -d' ' -f1)" == "$digest" ]] || { echo "Invalid Sparkle archive" >&2; exit 1; }
tar -xJf "$archive" -C "$1"
