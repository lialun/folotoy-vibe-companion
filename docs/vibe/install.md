**English** · [简体中文](install.zh_CN.md)

# Install Vibe Companion on Mac

**Use Vibe Companion for Mac [1.1.1](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.1) with [device firmware 1.1.0](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0).** If your device already runs 1.1.0, update only the Mac app. A full flash may reset pairings and settings. Save important settings first.

Requires **macOS 13+**, on Apple Silicon or Intel. Download the DMG or ZIP from
[GitHub Releases](https://github.com/lialun/folotoy-vibe-companion/releases/latest).

1. **Install:** drag the app to **Applications**, then open it there. To update,
   quit the old app before replacing it.
2. **Allow opening:** if macOS blocks it, choose **System Settings → Privacy &
   Security → Open Anyway**. If it says the app is damaged with no Open Anyway
   option, confirm it came from this project's Release and check `SHA256SUMS.txt`.
   In Terminal, type the following followed by a space, drag the installed app
   into Terminal, and press Return; then open it again:

   ```bash
   xattr -dr com.apple.quarantine
   ```

3. **Connect:** install matching firmware, click the device's **Connect** button,
   then accept with its upper key. LAN and BLE merge into one row and can remain
   connected together with automatic fallback. Allow local-network/Bluetooth access.
   Computer handover also requires device confirmation; see [Device connections](connections.md).
4. **Set up voice (optional):** install [BlackHole 2ch](https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg)
   and [WeType](https://z.weixin.qq.com/). Restart the Mac after installing BlackHole.
   In the input method, choose BlackHole 2ch
   as microphone and set hold-to-talk to **left Control + left Option + V**;
   use the same shortcut in Vibe. Enable the app in **System Settings → Privacy &
   Security → Accessibility**. Skip this step for Agent notifications alone.

If Accessibility is enabled after an update but Vibe still reports no permission,
remove the old entry and add the current app from Applications again.

Keep the Mac awake and select a text field. Hold device UP to speak, release to
finish, and tap DOWN for Enter. Closing the window keeps the app in the menu bar;
Quit stops it. The app does not use Keychain.
