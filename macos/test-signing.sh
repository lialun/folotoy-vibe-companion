#!/usr/bin/env bash
# Verify upgrade identity without touching a real app, TCC, or a persistent key.
set -euo pipefail
umask 077
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
unset VIBE_SIGN_IDENTITY
export CI=true VIBE_REQUIRE_RELEASE_SIGNING=1
bash "$root/macos/sign.sh" --create-release "$tmp/test"
VIBE_RELEASE_P12_BASE64="$(base64 -i "$tmp/test/signing.p12")"
VIBE_RELEASE_P12_PASSWORD="$(cat "$tmp/test/password")"
VIBE_RELEASE_CERT_SHA1="$(cat "$tmp/test/certificate.sha1")"
export VIBE_RELEASE_P12_BASE64 VIBE_RELEASE_P12_PASSWORD VIBE_RELEASE_CERT_SHA1
for build in 1 2; do
    app="$tmp/$build.app"
    mkdir -p "$app/Contents/MacOS"
    cp "$root/macos/app/Info.plist" "$app/Contents/"
    echo "int main(void) { return $build; }" | cc -x c - -o "$app/Contents/MacOS/VibeCompanion"
    bash "$root/macos/sign.sh" "$app"
done
requirement="$(codesign -d -r- "$tmp/1.app" 2>&1 | sed -n 's/^designated => //p')"
[[ "$requirement" == *'certificate leaf'* ]]
codesign --verify --strict -R="$requirement" "$tmp/2.app"
if VIBE_RELEASE_CERT_SHA1=0000000000000000000000000000000000000000 \
    bash "$root/macos/sign.sh" "$tmp/2.app" >/dev/null 2>&1; then
    echo "Unexpected fallback after signing identity changed" >&2
    exit 1
fi
if VIBE_RELEASE_P12_BASE64='' bash "$root/macos/sign.sh" "$tmp/2.app" >/dev/null 2>&1; then
    echo "Unexpected fallback with a missing key" >&2
    exit 1
fi
if VIBE_RELEASE_CERT_SHA1='' VIBE_RELEASE_P12_BASE64='' VIBE_RELEASE_P12_PASSWORD='' \
    bash "$root/macos/sign.sh" "$tmp/2.app" >/dev/null 2>&1; then
    echo "Unsigned tag build was allowed" >&2
    exit 1
fi
echo "Mac signing continuity and missing/mismatched credential tests: PASS"
