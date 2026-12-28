#!/usr/bin/env bash
set -euo pipefail
# Keep signing material out of compiler, test and packaging subprocesses.
sign_archive="${VIBE_RELEASE_P12_BASE64:-}"
sign_password="${VIBE_RELEASE_P12_PASSWORD:-}"
update_seed="${VIBE_SPARKLE_ED25519:-}"
unset VIBE_RELEASE_P12_BASE64 VIBE_RELEASE_P12_PASSWORD VIBE_SPARKLE_ED25519
if [[ "${VIBE_REQUIRE_RELEASE_SIGNING:-0}" == 1 && -z "$update_seed" ]]; then
    echo "Missing VIBE_SPARKLE_ED25519 for release" >&2
    exit 1
fi
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
out="${VIBE_MAC_OUTPUT:-${root}/build/macos}"
version="${VIBE_VERSION:-$(cat "${root}/version.txt")}"
if [[ -z "${VIBE_VERSION:-}" && "${GITHUB_REF_TYPE:-}" == tag ]]; then
    version="$(python3 "${root}/tools/release_version.py" "${GITHUB_REF_NAME}")"
fi
if [[ ! "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][A-Za-z0-9.-]+)?$ ]]; then
    echo "Invalid release version" >&2; exit 2
fi
archs="${VIBE_ARCHS:-arm64 x86_64}"
mkdir -p "${out}/objects"
sparkle="$(mktemp -d "${out}/objects/sparkle.XXXXXX")"
trap 'rm -rf -- "$sparkle"' EXIT
bash "$root/macos/sparkle.sh" "$sparkle"
build_number="$(python3 "$root/macos/update-feed.py" "$version")"
rm -f -- "$out/appcast.xml"
package_installation() {
    python3 - "${root}/docs/vibe/$1" "$2" <<'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text()
for name in ('install.md', 'install.zh_CN.md', 'connections.md', 'connections.zh_CN.md'):
    text = text.replace(f'({name})', f'(Documentation/{name})')
Path(sys.argv[2]).write_text(text)
PY
}
package_documentation() {
    mkdir -p "$1/Documentation"
    for name in install.md install.zh_CN.md connections.md connections.zh_CN.md; do
        cp "${root}/docs/vibe/${name}" "$1/Documentation/${name}"
    done
}
app="${out}/Vibe 伴侣.app"
mkdir -p "${app}/Contents/MacOS" "${app}/Contents/Resources"
mkdir -p "$app/Contents/Frameworks"
rm -rf -- "$app/Contents/Frameworks/Sparkle.framework"
ditto "$sparkle/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
binaries=()
helpers=()
mkdir -p "$app/Contents/Helpers"
for arch in ${archs}; do
    binary="${out}/objects/VibeCompanion-${arch}"
    xcrun swiftc -swift-version 5 -whole-module-optimization -O -sdk "${sdk}" -target "${arch}-apple-macos13.0" \
        -F "$sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
        "${root}"/macos/app/*.swift -o "${binary}"
    binaries+=("${binary}")
    helper="$out/objects/agent-bridge-$arch"
    xcrun swiftc -swift-version 5 -whole-module-optimization -Osize -D VIBE_AGENT_HELPER \
        -sdk "$sdk" -target "$arch-apple-macos13.0" "$root"/macos/app/*.swift -o "$helper"
    helpers+=("$helper")
done
xcrun lipo -create "${helpers[@]}" -output "$app/Contents/Helpers/agent-bridge"
xcrun lipo -create "${binaries[@]}" -output "${app}/Contents/MacOS/VibeCompanion"
cp "${root}/macos/app/Info.plist" "${app}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build_number" "$app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${version}" "${app}/Contents/Info.plist"
xcrun swift "${root}/macos/render-icon.swift" "${out}/objects"
iconutil -c icns "${out}/objects/AppIcon.iconset" -o "${app}/Contents/Resources/AppIcon.icns"
rm -rf "${app}/Contents/Resources/AgentAdapters"
cp -R "${root}/macos/agents" "${app}/Contents/Resources/AgentAdapters"
cp "${root}/docs/vibe/agents-custom.md" "${root}/docs/vibe/agents-custom.zh_CN.md" "${app}/Contents/Resources/AgentAdapters/shared/"
cp "${root}/LICENSE" "${app}/Contents/Resources/LICENSE.txt"
package_documentation "${app}/Contents/Resources"
package_installation install.md "${app}/Contents/Resources/Installation.md"
package_installation install.zh_CN.md "${app}/Contents/Resources/Installation.zh_CN.md"
python3 "${root}/tools/package_notices.py" "${app}/Contents/Resources/THIRD_PARTY_NOTICES.txt"
cp "${app}/Contents/Resources/THIRD_PARTY_NOTICES.txt" "${out}/THIRD_PARTY_NOTICES.txt"
VIBE_RELEASE_P12_BASE64="$sign_archive" VIBE_RELEASE_P12_PASSWORD="$sign_password" \
    bash "${root}/macos/sign.sh" "${app}"
unset sign_archive sign_password
cc -std=c11 -Wall -Wextra -Werror -I"${root}/main/vibe" \
    "${root}/tests/vibe/test_wire.c" "${root}/main/vibe/adpcm.c" \
    "${root}/main/vibe/protocol.c" -lm -o "${out}/objects/wire-vector"
"${out}/objects/wire-vector" "${out}/objects/voice-vector.bin" "${out}/objects/voice-v2-vector.bin"
cc -std=c11 -Wall -Wextra -Werror -I"${root}/main/vibe" \
    "${root}/tests/vibe/test_radio_stream.c" "${root}/main/vibe/adpcm.c" \
    -o "${out}/objects/radio-vector"
"${out}/objects/radio-vector" "${out}/objects/radio-vector.bin"
"${app}/Contents/MacOS/VibeCompanion" --self-test --agent-tests --client-test "${root}/tests/agents/test_custom.mjs" --native-wire-output "${out}/objects/native-agent-fixtures"
cc -std=c11 -Wno-deprecated-declarations -I"${root}/tests/vibe/vendor/cjson" \
    -c "${root}/tests/vibe/vendor/cjson/cJSON.c" -o "${out}/objects/native-agent-cjson.o"
cc -std=c11 -Wall -Wextra -Werror -I"${root}/main/vibe" -I"${root}/tests/vibe/vendor/cjson" \
    "${root}/tests/vibe/test_native_agent_wire.c" "${root}/main/vibe/quota.c" \
    "${root}/main/vibe/agent_alert.c" "${root}/main/vibe/trusted_computers.c" \
    "${out}/objects/native-agent-cjson.o" -lm -o "${out}/objects/native-agent-wire"
"${out}/objects/native-agent-wire" "${out}/objects/native-agent-fixtures"
"${app}/Contents/MacOS/VibeCompanion" --self-test --vectors "${out}/objects/voice-vector.bin" --voice-v2-vector "${out}/objects/voice-v2-vector.bin" --radio-vector "${out}/objects/radio-vector.bin"
ditto -c -k --sequesterRsrc --keepParent "${app}" "${out}/VibeCompanion-${version}-macOS.zip"
if [[ "${VIBE_NOTARIZE:-0}" == 1 ]]; then
    : "${VIBE_SIGN_IDENTITY:?Developer ID signing identity is required}"
    : "${VIBE_NOTARY_PROFILE:?Create a local notarytool keychain profile first}"
    xcrun notarytool submit "${out}/VibeCompanion-${version}-macOS.zip" --keychain-profile "${VIBE_NOTARY_PROFILE}" --wait
    xcrun stapler staple "${app}"
    xcrun stapler validate "${app}"
    spctl --assess --type execute --verbose "${app}"
    ditto -c -k --sequesterRsrc --keepParent "${app}" "${out}/VibeCompanion-${version}-macOS.zip"
fi
if [[ -n "$update_seed" ]]; then
    if [[ -z "${VIBE_RELEASE_CERT_SHA1:-}" && -z "${VIBE_SIGN_IDENTITY:-}" ]]; then
        echo "An update feed requires the release signing identity" >&2
        exit 1
    fi
    VIBE_SPARKLE_ED25519="$update_seed" python3 "$root/macos/update-feed.py" "$version" "$out" "$sparkle"
fi
unset update_seed
staging="$(mktemp -d "${out}/dmg.XXXXXX")"
trap 'rm -rf -- "$sparkle" "$staging"' EXIT
ditto "${app}" "${staging}/Vibe 伴侣.app"
ln -s /Applications "${staging}/Applications"
package_documentation "${staging}"
package_installation install.md "${staging}/Installation.txt"
package_installation install.zh_CN.md "${staging}/安装说明.txt"
hdiutil create -quiet -volname "Vibe Companion" -srcfolder "${staging}" \
    -format UDZO -ov "${out}/VibeCompanion-${version}-macOS.dmg"
hdiutil verify "${out}/VibeCompanion-${version}-macOS.dmg"
(
    cd "${out}"
    assets=("VibeCompanion-${version}-macOS.dmg" "VibeCompanion-${version}-macOS.zip")
    if [[ -f appcast.xml ]]; then assets+=(appcast.xml); fi
    shasum -a 256 "${assets[@]}" > SHA256SUMS.txt
)
echo "Mac app: ${app}"
