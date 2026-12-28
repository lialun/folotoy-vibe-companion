#!/usr/bin/env bash
# Sign only the finished Mac bundle. No trust settings or privacy grants are changed.
set -euo pipefail
umask 077
pin_dir="${HOME}/Library/Application Support/Vibe Companion Signing"
pin_file="$pin_dir/local.sha1"
tmp="$(mktemp -d)"
keychain=""
restore_search=false
cleanup() {
    if [[ "$restore_search" == true ]]; then
        security list-keychains -d user -s "${original_keychains[@]}" || echo "Failed to restore keychain search list" >&2
    fi
    if [[ -n "$keychain" ]]; then
        security delete-keychain "$keychain" >/dev/null 2>&1 || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT

fail() { echo "$*" >&2; exit 1; }
validate_pin() { [[ "$1" =~ ^[0-9A-Fa-f]{40}$ ]] || fail "Invalid signing certificate fingerprint"; }

# A self-signed code-signing leaf gives codesign a stable, certificate-bound
# designated requirement. It does not establish Gatekeeper trust.
make_identity() {
    cat > "$tmp/config" <<CONFIG
[req]
distinguished_name=subject
prompt=no
x509_extensions=extensions
[subject]
CN=$1
[extensions]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CONFIG
    /usr/bin/openssl req -new -x509 -newkey rsa:3072 -sha256 -nodes -days 3650 \
        -config "$tmp/config" -keyout "$tmp/key" -out "$tmp/cert" 2>"$tmp/log" || fail "Cannot create signing identity"
    fingerprint="$(/usr/bin/openssl x509 -in "$tmp/cert" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)"
    validate_pin "$fingerprint"
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key" -in "$tmp/cert" \
        -out "$tmp/identity.p12" -passout stdin <<<"$password"
    rm "$tmp/key"
}

if [[ "${1:-}" == --setup-local ]]; then
    [[ -z "${CI:-}" ]] || fail "Local signing setup is not for CI"
    mkdir -p "$pin_dir"
    [[ ! -e "$pin_file" ]] || fail "Already configured. Keep the existing identity."
    login="$HOME/Library/Keychains/login.keychain-db"
    [[ -f "$login" ]] || fail "Login keychain unavailable"
    name="Vibe Companion Local Signing"
    if security find-certificate -c "$name" "$login" >/dev/null 2>&1; then
        fail "Existing local certificate found. Restore its fingerprint instead of replacing it."
    fi
    password="$(/usr/bin/openssl rand -hex 32)"
    make_identity "$name"
    security import "$tmp/identity.p12" -k "$login" -P "$password" -x -T /usr/bin/codesign
    printf '%s\n' "$fingerprint" > "$pin_file"
    echo "Local signing configured. Keep the login keychain identity and $pin_file."
    exit 0
fi

if [[ "${1:-}" == --create-release ]]; then
    dir="${2:-}"
    [[ -n "$dir" ]] || fail "Provide a new private directory outside the checkout"
    root="$(cd "$(dirname "$0")/.." && pwd -P)"
    parent="$(cd "$(dirname "$dir")" && pwd -P)"
    [[ "$parent/" != "$root/"* ]] || fail "Store signing files outside this checkout"
    mkdir -m 700 "$dir"
    password="$(/usr/bin/openssl rand -hex 32)"
    make_identity "Vibe Companion Release Signing"
    mv "$tmp/identity.p12" "$dir/signing.p12"
    printf '%s' "$password" > "$dir/password"
    printf '%s\n' "$fingerprint" > "$dir/certificate.sha1"
    echo "Keep the signing archive and password in secure, separate storage."
    exit 0
fi

app="${1:-}"
[[ -d "$app" ]] || fail "Pass an app bundle to sign"
sign_bundle() {
    local helper="$app/Contents/Helpers/agent-bridge"
    if [[ -f "$helper" ]]; then
        codesign "$@" --identifier io.github.vibecompanion.mac.bridge "$helper"
    fi
    codesign "$@" "$app"
}
identity="${VIBE_SIGN_IDENTITY:-}"
fingerprint="${VIBE_RELEASE_CERT_SHA1:-}"
if [[ "${VIBE_REQUIRE_RELEASE_SIGNING:-0}" == 1 ]]; then
    [[ -n "$fingerprint" ]] || fail "Release requires a pinned signing identity. Configure macos-signing first."
fi
if [[ -n "$identity" ]]; then
    [[ -z "$fingerprint" ]] || fail "Ambiguous signing identities"
    sign_bundle --force --options runtime --timestamp --sign "$identity"
elif [[ -n "$fingerprint" || -n "${VIBE_RELEASE_P12_BASE64:-}" || -n "${VIBE_RELEASE_P12_PASSWORD:-}" ]]; then
    validate_pin "$fingerprint"
    [[ -n "${VIBE_RELEASE_P12_BASE64:-}" ]] || fail "Missing release archive"
    [[ -n "${VIBE_RELEASE_P12_PASSWORD:-}" ]] || fail "Missing release password"
    printf '%s' "$VIBE_RELEASE_P12_BASE64" | /usr/bin/base64 -D > "$tmp/identity.p12"
    unset VIBE_RELEASE_P12_BASE64
    keychain="$tmp/release.keychain-db"
    unlock="$(/usr/bin/openssl rand -hex 32)"
    # Some hosted macOS runners only resolve identities on the user search
    # list even when codesign is given the keychain explicitly.
    if [[ "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]; then
        security list-keychains -d user > "$tmp/search"
        original_keychains=()
        while IFS= read -r path; do
            [[ -z "$path" ]] || original_keychains+=("$path")
        done < <(sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//' "$tmp/search")
        [[ -n "${original_keychains[0]:-}" ]] || fail "Missing runner keychain list"
        restore_search=true
    fi
    security create-keychain -p "$unlock" "$keychain"
    if [[ "$restore_search" == true ]]; then
        security list-keychains -d user -s "$keychain" "${original_keychains[@]}"
    fi
    security unlock-keychain -p "$unlock" "$keychain"
    security import "$tmp/identity.p12" -k "$keychain" -P "$VIBE_RELEASE_P12_PASSWORD" -x -T /usr/bin/codesign
    unset VIBE_RELEASE_P12_PASSWORD
    security set-key-partition-list -S apple-tool:,apple: -s -k "$unlock" "$keychain" >/dev/null
    identities="$(security find-identity -p codesigning "$keychain")"
    grep -Fiq "$fingerprint" <<<"$identities" || fail "Pinned identity not found in signing keychain"
    if [[ "$restore_search" == true ]]; then
        sign_bundle --force --timestamp=none --sign "$fingerprint"
    else
        sign_bundle --force --keychain "$keychain" --timestamp=none --sign "$fingerprint"
    fi
elif [[ -z "${CI:-}" && -f "$pin_file" ]]; then
    fingerprint="$(cat "$pin_file")"
    validate_pin "$fingerprint"
    sign_bundle --force --keychain "$HOME/Library/Keychains/login.keychain-db" --timestamp=none --sign "$fingerprint"
else
    echo "Warning: ad-hoc signing. Rebuilt apps may require fresh Accessibility permission." >&2
    sign_bundle --force --sign -
fi
codesign --verify --deep --strict "$app"
if [[ -n "$fingerprint" ]]; then
    # Check every architecture against the pinned identity, not just its own signature.
    codesign --verify --all-architectures --strict -R="identifier \"io.github.vibecompanion.mac\" and certificate leaf = H\"$fingerprint\"" "$app"
fi
