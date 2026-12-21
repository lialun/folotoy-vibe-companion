**English** · [简体中文](install.zh_CN.md)

# Install Vibe Companion on Mac

**Use Vibe Companion for Mac [1.1.2](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.2) with [device firmware 1.1.0](https://github.com/lialun/folotoy-vibe-companion/releases/tag/v1.1.0).** If your device already runs 1.1.0, update only the Mac app. A full flash may reset pairings and settings. Save important settings first.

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
   and an input method that supports hold-to-talk. Restart after installing BlackHole.
   In **Connection & voice → Local shortcuts**, select [WeType](https://z.weixin.qq.com/)
   or Doubao to read its current hold shortcut and apply it in Vibe. The **Other input methods**
   row is always available. Record the same hold shortcut you use in your input method.
   Vibe remembers the manual combination when you switch away. Detection never changes
   the system input source or writes to third-party settings.
   In **Voice channel**, check the hold shortcut, microphone and global activation.
   Open each supported input method’s settings to resolve conflicts and choose
   **BlackHole 2ch**. Returning to Vibe rescans both. For other input methods or
   unsupported versions, verify the settings manually.
   Enable the app in **System Settings → Privacy &
   Security → Accessibility**. Skip this step for Agent notifications alone.

When prompted, use the authorization button under Local shortcuts, enable Vibe
Companion in Accessibility and return to the app to recheck. Moving from a public release
through v1.1.1 to a fixed signing identity may require one new grant. Only if the switch
is already on and access still fails, remove the stale entry and add the current
app from Applications.

Keep the Mac awake and select a text field. Hold device UP to speak, release to
finish, and tap DOWN for Enter. Closing the window keeps the app in the menu bar;
Quit stops it. Device pairing data is stored outside Keychain.
