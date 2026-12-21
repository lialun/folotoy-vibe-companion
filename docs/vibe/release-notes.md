**English** · [简体中文](release-notes.zh_CN.md)

# Vibe Companion v1.1.2

**Mac app update only. Keep [device firmware v1.1.0](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0). No reflash is needed if your device already runs that version.**

## Match your input method’s voice shortcut

- Choose WeType or Doubao under **Connection & voice → Local shortcuts**. Vibe reads the current hold-to-talk combination, including left and right modifiers, and updates its own shortcut. Your input method settings and macOS input source stay unchanged.
- **Other input methods** lets you record and reuse a manual shortcut even when both supported input methods are installed.
- **Voice channel** shows hold mode, microphone and global activation for each detected input method. Review known conflicts, open the corresponding settings and return to rescan. Detection depends on the input method version.

## Update and permissions

1. Download the DMG or ZIP and check `SHA256SUMS.txt`. Requires macOS 13 or later on Apple Silicon or Intel.
2. Quit the old app, replace Vibe Companion in Applications and reopen it. This build uses a stable self-signed certificate and is not notarized by Apple.
3. Migrating from an ad-hoc build may require one new Accessibility grant. Use the authorization button under **Local shortcuts**. If the switch is already on but permission is missing, remove the old entry and add the current app from Applications. See the [installation guide](https://github.com/lialun/folotoy-vibe-companion/blob/v1.1.2/docs/vibe/install.md).

On one Apple Silicon Mac, Accessibility persisted through an in-place upgrade and relaunch between two test builds signed with the same certificate. Clean installations, physical Intel Macs, all input method versions and all global shortcut conflicts have not been verified.
