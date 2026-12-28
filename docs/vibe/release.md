**English** · [简体中文](release.zh_CN.md)

# Build and distribute

This project distributes through **GitHub Releases** without requiring paid
Apple membership or App Store submission. Free builds are not Apple notarized.
First launch may require approval. See the [installation guide](install.md).
Check the acceptance record for each release before distributing it.

## Signed desktop updates

The build pins Sparkle 2.11.1 by SHA-256. The first build may need network access. The command-line Agent helper is built separately so it works outside the application bundle. The version tag must increase, with components from 0 to 999. The internal build number is major × 1,000,000 + minor × 1,000 + patch.

Keep the existing app signing identity. The protected tag environment `macos-signing` additionally needs `VIBE_SPARKLE_ED25519`, the Base64-encoded 32-byte Sparkle signing seed. Back it up outside the checkout. Its public key must match `SUPublicEDKey` in `macos/app/Info.plist`. Losing the key requires a manual migration. Never use this key for a test app. The firmware signing key is independent.

For tag and desktop-only releases, run `bash macos/build.sh` with release signing enabled and both signing credentials. Attach the **unaltered** generated `appcast.xml` and matching versioned ZIP to every latest stable GitHub Release along with the DMG and checksums. The feed contains inline notes and points to the exact tag. The client checks the signed feed at `releases/latest/download/appcast.xml`, then verifies the ZIP before extraction. A newer release without the feed breaks discovery. Development builds without the seed do not generate a feed.

Test both the feed and ZIP fallback, tampered files, and in-place upgrade with two isolated builds. Check settings, accessibility, device reconnection, voice, and the standalone Agent helper after updating. An authenticated device-side manual firmware check holds desktop restart for seven minutes to cover the download and first boot. This is a time guard because existing firmware has no completion event.

## Local firmware

Install/activate ESP-IDF **5.5.3** for ESP32-C3. Keep the toolchain outside commits.
Run `./tools/validate.sh`; this includes upstream and application host tests,
an isolated build, merged-image verification and a matching debug archive.
**First migration from single-factory Vibe**. Use `build/Vibe-USB-migration.zip` from this build only on legacy Vibe devices with NVS at `0x9000` of size `0x6000`. Extract it and check `SHA256SUMS.txt`. After flash approval, run this in the extracted directory with ESP-IDF 5.5.3, replacing PORT with the confirmed port.

```sh
python -m esptool --chip esp32c3 --port PORT write_flash @flash_args
```

The package writes the bootloader, partition table, application and empty OTA selector, skipping NVS and PHY. Do not erase the chip. The first USB migration has no previous slot to roll back to. A full image at 0x0 can reset settings and bonds. Reserve it for new devices or intentional full refreshes. Verify the matching `build/firmware/<sha256>/` using `tools/archive_firmware.py verify`.

**Signing**. The gate creates and reuses Git-ignored `.work/ota-dev.pem` for development only. For releases set `VIBE_OTA_SIGNING_KEY` to the absolute path of a protected RSA-3072 private key outside the repository. Generate it once with ESP-IDF `espsecure.py generate_signing_key --version 2` and back it up securely. For GitHub tags set `VIBE_OTA_RSA_PEM_BASE64` in the protected `firmware-signing` environment to that PEM encoded in Base64. The first production migration and subsequent OTA releases must use the same key. Changing keys requires another segmented migration. Hardware Secure Boot stays off and no eFuses are programmed.

**Community updates**. Increase the three-part numeric version in `version.txt` (0 to 999 per part). After validation and approval, upload `build/FoloToy-AI-Passport-full.bin` to play 2174. Confirm the published hash, size and application header version after moderation. Mac-only and GitHub-only releases do not trigger device updates. Before release use two same-key builds to verify saved settings, BLE reconnection, interrupted downloads, wrong-key rejection, failed first-boot rollback and alternating slots.

## Local Mac app

Requires a Mac with Swift and the macOS SDK, normally from Xcode Command Line
Tools or full Xcode. The developer needs a compiler; end users do not.

```bash
bash macos/build.sh
```

The script builds both `arm64` and `x86_64`, combines them into one application,
signs it, runs native protocol tests and packages a DMG and ZIP in `build/macos/`.
`VIBE_ARCHS=arm64` is available for a development-only build.
The app includes Sparkle. No Python, Homebrew or JavaScript
runtime is required by end users. Voice input requires a separate installation
of BlackHole 2ch and a compatible input method such as WeType. Agent-only use
does not need them or keyboard-control permission. Installation and
Accessibility/local-network permission cannot be silently granted by this app.

The DMG contains the app, an Applications shortcut and both installation guides.
The ZIP is an alternative containing the same app. Both include app resources
with license/third-party notices. `SHA256SUMS.txt` uses portable filenames. Standalone release installation attachments include the full connection guide, so they remain readable without repository-relative links.
No Apple certificate or account secrets are used by default.

### Updates and Accessibility

Ad-hoc identity changes with the build. To keep a consistent local identity,
run `bash macos/sign.sh --setup-local` once, then use `bash macos/build.sh` as usual.
Keep the non-exportable self-signed key in the login keychain and its fingerprint
in `~/Library/Application Support/Vibe Companion Signing/local.sha1`. This does
not change system trust or grant Accessibility. Sign only trusted code on this Mac.

For public builds, the maintainer can create a separate identity once with
`bash macos/sign.sh --create-release "$HOME/VibeReleaseSigning"` in a new directory
outside the repository. Restrict the `macos-signing` environment to `v*` tags.
Tag builds do not require manual approval. Keep `macos-checks` empty.
Store the Base64 encoding of `signing.p12` and the contents
of `password` as environment secrets `VIBE_RELEASE_P12_BASE64` and
`VIBE_RELEASE_P12_PASSWORD`. Store the fingerprint from `certificate.sha1` in the
repository variable `VIBE_RELEASE_CERT_SHA1`. Back up the archive and password separately,
protect workflow and tag write access, and never include these files in source or
release assets. Reuse that identity. Missing credentials or a mismatched fingerprint
stop tag builds. Unsigned development builds fall back to ad-hoc signing.
`bash macos/test-signing.sh` checks continuity across different executables and
failure handling with a temporary identity. Migration or switching channels may
require new consent. For acceptance, grant access to a stable signed build, replace
it in place with another build signed by the same identity, and check event posting
and device speech input.

Optional future Developer ID signing and notarization remain supported by the
build script, but are not part of the selected free release route. That option
requires your own [Developer ID](https://developer.apple.com/developer-id/),
Keychain identity and `notarytool` profile:

```bash
VIBE_VERSION=0.1.0 \
VIBE_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
VIBE_NOTARIZE=1 VIBE_NOTARY_PROFILE=vibe-notary \
bash macos/build.sh
```

The script enables Hardened Runtime, submits the ZIP to the notary service,
staples and validates the ticket, assesses the app with Gatekeeper, and rebuilds
the ZIP. Use full Xcode if your Command Line Tools lack `notarytool`/`stapler`.
No App Store review is involved. Keep certificates, private keys and Apple
credentials out of the repository and release artifacts.

## GitHub Actions

The workflow runs repository/host checks and builds firmware and the universal Mac app. Manual
dispatch produces downloadable Actions artifacts without publishing a release.
An explicitly pushed tag such as `v0.8.4` (`vMAJOR.MINOR.PATCH`) **publishes a release**
containing both packages after all three validation jobs pass. Only the release job can write repository
contents. Tag builds use the release identity when configured. Branch tests use ad-hoc signing.
`tools/package_release.py` generates bilingual installation attachments, combined
[release notes](release-notes.md) and checksums for all uploaded payloads.

Assets are the merged firmware, USB migration ZIP, universal DMG, universal ZIP, `appcast.xml`, `INSTALL.txt`,
`INSTALL.zh_CN.txt`, `THIRD_PARTY_NOTICES.txt` and `SHA256SUMS.txt`.
To stage the same package locally, copy the firmware, migration ZIP, DMG, ZIP, `appcast.xml` and notices into
an empty directory and run `python3 tools/package_release.py <directory>`.

Before publishing: perform device acceptance, test on clean Apple Silicon and
Intel Macs, prepare both changelog languages, select a version and tag such as
`v0.8.4`, and review/update the bilingual release notes. Tags and release titles
use the version alone, without an application suffix. Existing releases retain
their original names.
Do not replace the free packages with a paid signing dependency.
Include font/source licenses and SHA-256 sums.
Do not describe the local command-line tests as a successful GitHub Actions run.

Creating a repository, pushing source and publishing a release are external
actions. Prepare and review the concrete files and obtain publishing
authorization before pushing a release tag: the tag starts automatic publication.

## Desktop-only maintenance releases

When no device runtime change is needed, publish a desktop-only GitHub Release and state the compatible existing firmware version prominently. Do not attach a newly built firmware image or update the community firmware listing. Update the product version, both changelogs and release notes; build and validate universal desktop packages for that exact version.

The tag-triggered workflow above always publishes firmware too. Creating a tag through a manual GitHub Release can also trigger it. For a desktop-only release, push the reviewed source commit to `main`, temporarily disable `build-firmware.yml` with `gh workflow disable build-firmware.yml`, then use `gh release create <version-tag> --target <full-commit-sha> --notes-file <notes-file>` with the verified desktop assets. Confirm the published assets and restore the workflow with `gh workflow enable build-firmware.yml`, even if publication fails. Do not push a release tag while the combined workflow is enabled. Attach DMG, ZIP, `appcast.xml`, notices, standalone setup instructions and portable SHA-256 checksums. Record actual verification limits and confirm the published asset list contains no firmware.

## Local release review

Keep each candidate in a fresh output directory so old versions are not mixed:

```bash
VIBE_MAC_OUTPUT="$PWD/build/review/macos" bash macos/build.sh
```

Choose the final semantic version with `VIBE_VERSION` when preparing the actual
release; the examples above do not select a public version. Before tagging,
review the current bilingual release overview and add the candidate's actual
validation results. Installation attachments and notes must be readable outside
the source tree. The release-package host test checks complete/missing/ambiguous
payloads, reproducible portable checksums, and retained notices.

PR/push checks include the separate `macos-checks.yml` for native Swift tests and
universal packaging. Both Mac workflows also run the packaged executable against
local codec/network fixtures with `tests/vibe/test_radio_playback.py --executable`;
FFmpeg only generates those test inputs and is not a runtime requirement.
The upstream baseline sync is manual-only; publishing this
application must not schedule automatic merges over application work.

Regenerate the README images with `bash tools/render_readme.sh` on a Mac with
managed components resolved. The tool renders production UI with sample data,
without replacing the installed app or communicating with the device.

Community listing copy is maintained in [community-copy.md](community-copy.md). Use the five images in the order shown in the [publication materials](publication.md), starting with the cover. Publishing updates the existing FoloToy play 2174 and requires a current scoped authorization.
