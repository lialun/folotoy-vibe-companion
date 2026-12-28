<p align="right">
  <a href="CI-build-and-release.zh_CN.md">简体中文</a> · <strong>English</strong>
</p>

# Automated Build and Release

For a new tag, the release job checks for an existing GitHub release or draft before publishing. If the tag already has one, the job keeps its notes, firmware, signed feed, and matching desktop archive intact. This preserves the exact files tested on hardware across workflow reruns. A failed release lookup stops publication.

`.github/workflows/build-firmware.yml` builds firmware and the universal Vibe Companion Mac app for version tags (`vMAJOR.MINOR.PATCH`) and manual dispatch. Ordinary branch pushes do not trigger it. Manual branch runs only upload Actions artifacts; pushing a release tag publishes a release after all validation jobs pass. Review files and obtain publishing authorization before pushing a tag. Keep this page synchronized with the workflow.

The checks job runs `./tools/validate.sh --static`. The build job restores ccache, runs `./tools/validate.sh --firmware` with ESP-IDF 5.5.3 for ESP32-C3, verifies the bootloader, partition table, and application at the offsets generated in `flash_args`, checks the 8 MB Flash arguments and configured partition layout, then uploads `FoloToy-AI-Passport-full.bin`. The repository default places these images at `0x0`, `0x8000`, and `0x10000`; user-defined partition tables may change the application offset.

The Mac job runs `bash macos/build.sh`, including C/Swift protocol tests, universal arm64/x86_64 compilation, signing, and DMG/ZIP packaging. Before upload, it generates local MP3/AAC/TS fixtures and runs `tests/vibe/test_radio_playback.py --executable <built-app-executable>` against the packaged executable, covering real decoding, HTTP/HLS/ICY failures and cancellation. FFmpeg is only a test-fixture generator; it is not bundled or required at runtime. It needs no paid Apple account or Apple secrets. Only after all three jobs pass does the release job prepare bilingual installation/release notes, checksums and publish both packages. Tag builds use the protected `macos-signing` environment with the `VIBE_RELEASE_CERT_SHA1` repository variable and the `VIBE_RELEASE_P12_BASE64` and `VIBE_RELEASE_P12_PASSWORD` secrets in a temporary signing keychain removed after signing. Missing credentials and mismatched fingerprints stop tag builds. Branch checks use ad-hoc signing. Free builds are not Apple notarized. See [Vibe release preparation](../../vibe/release.md) for the exact asset list and user instructions.

All Actions are pinned to full commit SHAs. The build job has `contents: read`; only the tag release job receives `contents: write`.

Tag builds require `VIBE_OTA_RSA_PEM_BASE64` in the protected `firmware-signing` environment. The container mounts the temporary key read-only and the job removes it afterwards. Development builds use a test key. For legacy Vibe with saved settings use the matching signed `Vibe-USB-migration.zip`. See [signing and migration](../../vibe/release.md).

Tag builds also require the independent Ed25519 secret `VIBE_SPARKLE_ED25519` in `macos-signing`. The Mac job verifies the archive signature against the embedded key, signs `appcast.xml`, then passes the feed to the release job for checksums and publication. Development jobs have no update signing key.

The release tag must match `version.txt`. The build checks the SHA-256 fingerprint of the OTA public key before starting the container.

## Browser flashing

Open `https://ai-passport.folotoy.cn/tools/web-flasher/`, connect the USB JTAG/serial device, select the release's merged `FoloToy-AI-Passport-full.bin`, choose a baud rate such as 460800, and write it from `0x0`. The browser performs local writing and verification; it does not upload the firmware file.

For board and flashing details, see [the hardware development guide](../../hardware-design/AI_HARDWARE_DEVELOPMENT_GUIDE.md).

## Release versions

This repository ships one product. Use **`vMAJOR.MINOR.PATCH`** for tags and
release titles, for example `v0.8.4`, without an application suffix. The Mac
package and app version are `0.8.4`. The workflow listens for `v*` tags, validates
the exact numeric format with `tools/release_version.py`, and blocks publication
for malformed or suffixed tags. Manual runs on a branch only upload artifacts.

Existing tags and published releases keep their original names; do not rename or
republish them just to change the naming convention.

## Changelog preparation

Ordinary feature, application, and documentation pull requests leave the paired
changelog files unchanged. Before creating and pushing a release tag, the
release maintainer:

1. Identifies the previous release and reviews the pull requests merged since it,
   together with the authoritative product and application documentation.
2. Collects user-visible features, fixes, compatibility changes, and release-flow
   changes. Internal refactors, CI maintenance, typo fixes, and generated-file
   refreshes are omitted.
3. Updates `docs/CHANGELOG.md` and `docs/CHANGELOG.zh_CN.md` together, places the
   released entries under a `## <tag> - YYYY-MM-DD` heading, and leaves a fresh
   `Unreleased` section before committing the release preparation.

Treat any existing `Unreleased` entries as pending input: verify them against the
merged changes and the target release instead of copying them blindly. This
release-preparation change is the owner of the shared changelog write and must be
part of the commit that is tagged.

## Release notes

A tag-triggered release succeeds only when the merged firmware and its release
notes travel together. After the release is published, write release notes that
explain the build to a user who may not have read the repository. Cover three
things:

- **What's new**: the features, behaviors, or fixes this release adds or
  changes compared with the previous one. Keep it user-facing, not a commit log.
- **How to build**: run `./tools/validate.sh --firmware` to produce and verify
  the merged firmware, then identify `FoloToy-AI-Passport-full.bin` as the file
  to flash from `0x0`. `idf.py build` alone performs incremental compilation;
  it does not create or verify the merged full image and is not an alternative
  delivery command.
- **How to use**: how to flash the build (the browser flasher above) and the key
  interactions or hardware requirements of the release.

Write the release notes in English (and a Simplified Chinese version where the
project is bilingual) and link them from the GitHub/GitLab release. Derive the
user-visible summary from the release-preparation changelog so the two remain
consistent.

## Related documents

- Firmware publishing to the community: [publish-to-community.md](../release/publish-to-community.md)
- Post-release follow-up: [project-completion.md](../release/project-completion.md)

## Desktop pull-request checks

`.github/workflows/macos-checks.yml` independently validates desktop-related pull
requests, matching pushes to `main`, and manual dispatch. It runs the universal
build, native protocol/Agent tests, signature verification and DMG verification.
The same packaged-executable codec/network regression runs here before the job can pass. It has read-only repository permissions and does not create a release.
