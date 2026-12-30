# DJI Superwhisper

Tap the pairing button on a DJI Mic Mini transmitter, speak, then tap again. Superwhisper transcribes your speech and pastes it where your cursor is. This macOS menu bar app connects the button to Superwhisper. It needs no virtual audio driver.

**Select Wireless Mic Rx inside Superwhisper.** Superwhisper can stay pinned to a different microphone even when Wireless Mic Rx is the macOS default.

## Build locally

Use macOS 14 or later, Xcode Command Line Tools, [Superwhisper](https://superwhisper.com/) and a DJI Mic Mini paired to its USB-C receiver (`2CA3:4011`). Bluetooth alone won't work.

```sh
git clone https://github.com/w3njun/dji-superwhisper.git
cd dji-superwhisper
./test.sh
./build.sh
```

The tests use synthetic button events, native AppKit controls, fake devices and a fake workspace. They need no hardware or privacy permissions, open no external apps and make no recordings. Run `./Tests/Signing.sh` to exercise the signing and recovery paths with disposable fixtures.

Without a configured signing identity the script uses ad hoc signing. It verifies the resulting `build/DJI Superwhisper.app`. It leaves Applications untouched. Move the bundle to its permanent location before granting permissions. To remember a signing identity locally across updates, see [Local signing](SIGNING.md). A first migration can require fresh approval.

## First use

1. Pair the transmitter with its receiver, plug the receiver into your Mac and quit other apps that control the same button. Open **DJI Superwhisper**. The **Device** tab shows which checks have passed and what to do next.
2. If Device asks for **Input Monitoring**, open the indicated macOS settings and enable DJI Superwhisper. Choose **Quit & Reopen** if prompted. This lets the helper listen for button presses.
3. Check the microphone shown under **Device**. In Superwhisper, open **Sound** and select **Wireless Mic Rx** or use the system default if that is the receiver. Enable [Paste result text](https://superwhisper.com/docs/get-started/settings-advanced#paste-result-text) and complete Superwhisper’s own permission requests.
4. Open **Practice**. Press and release the transmitter’s pairing button. Look for a green check under **USB button** and wait for **Tap again to stop**. Tap once more to practice finishing. Click the on-screen mic or press Return to try the demo even without hardware. Only a physical press checks the USB button. Practice never starts a recording, pastes text or presses Return.
5. Close the settings window, place your cursor in an empty document, tap once to start, speak and tap again to finish. Keep the field focused until the text appears. Both Send options start off.

**While settings are open, hardware taps cannot start or stop dictation.** Use **Done** in Practice or close the window with ⌘W before dictating. Reopen the app or choose **Settings…** in the menu bar to return. Login launches stay in the background.

### If Input Monitoring looks enabled but access is still blocked

Choose **Already enabled?** in Device if the repair steps aren’t visible yet. Use **Show in Finder** to locate the running copy. In **System Settings → Privacy & Security → Input Monitoring**, select the old DJI Superwhisper entry, click **−**, then use **+** to add the current app. Enable it and reopen if prompted. Return to **Device** or choose **Check Again**. Stale permissions can happen after rebuilding an app with an ad hoc signature. The helper never resets macOS permissions.

### What each check proves

- The receiver can appear in the USB inventory while macOS still blocks the button. The helper listens only when it detects exactly one supported USB receiver. Unplug extra receivers and try again.
- The helper checks the saved device ID, or the macOS default when Superwhisper follows it. A missing input, multiple matching names or unknown preferences require a manual check.
- **Toggle sent** means macOS accepted the handoff. Check Superwhisper’s overlay for recording state. If a handoff fails, check its state before tapping again. The helper never retries a toggle automatically.

For **live text while you speak**, use Superwhisper Pro with a [Realtime-capable model](https://superwhisper.com/docs/common-issues/realtime) such as Parakeet, turn on Realtime in your mode and expand the recording window. The preview appears in Superwhisper. The final text goes to the focused field when you stop.

To start in button test mode, quit the helper and run `open "/Applications/DJI Superwhisper.app" --args --test-button`. This applies to that launch only.

## Optional double tap in T3 Code

**Test with the USB receiver first.** In **Practice**, press and release the Mini pairing button twice quickly. Check that Practice reports a double tap from USB. Test several times. Some Mini firmware [intercepts a double tap or changes connection mode](https://github.com/Misakago/dji-vibe-mic#readme), especially on Bluetooth. Leave both options off if the result is unreliable. A single reported tap can still toggle dictation outside Practice.

Both options in **Button** start off and save independently. With either on, a single release waits about 400 ms for a second release. Ordinary dictation still works in other apps. Double taps only send in a focused **T3 Code chat**. Send requires macOS 14.2 or later. Once you turn on either option, choose **Button → Open Accessibility…** and allow **DJI Superwhisper**. Release modifier keys before using the button. The helper never prompts for Accessibility.

- **Finish & Send** — in [Superwhisper 3.4+](https://superwhisper.com/docs/get-started/essential-settings.md), set **Settings → Shortcuts → Send** to **⌃⌥⌘S** (Control–Option–Command–S). Reserve that global shortcut for Superwhisper. Double tap while dictating to have Superwhisper finish, paste and press Return **without review**. The helper checks the saved shortcut and posts the chord only. If the shortcut is missing or different, it sends nothing.
- **Send After Review** — stop dictation with one ordinary button tap. Wait for the paste and review the message. Keep the same T3 chat focused and double tap within 30 seconds of the stop handoff to post Return directly to T3 Code. This requires idle Superwhisper input and a nonempty composer whose character count changed since the stop and stayed stable across both taps. Same-length replacements cannot be detected. Edits can also change the count. Always check the message yourself.

The helper checks the front process, focused window and T3 chat field again before posting. It reads character counts, never text or the clipboard. Core Audio confirms input activity but cannot identify a dictation session. A successful toggle handoff does not confirm a paste. The helper never schedules Return based on a paste delay. Focus can change after the final check and macOS does not confirm delivery. Check T3 before taking another action. A blocked double tap is consumed without retrying or toggling. Switch both options off to restore immediate taps.

## Modes and login

- Use **Button → Choose Mode** or the menu bar’s **Superwhisper Mode** to see local dictation modes from `~/superwhisper/modes`. For older installations choose **Load from Documents…** and reopen the submenu. This reads `~/Documents/superwhisper/modes` for this session and may request Documents access. If denied, check **System Settings → Privacy & Security → Files & Folders** and try again. You can use the button without granting this access.
- Click a mode to request it through `superwhisper://mode?key=…`. Check the active mode in Superwhisper. The helper skips meeting modes, malformed files and symlinks. It keeps names and keys in memory, never logs prompts, edits modes or reads recordings.
- For automatic switching choose **Superwhisper Mode → Set Up App Rules… → Open Settings**. In Superwhisper, open **[Dictate](https://superwhisper.com/docs/modes/modes#auto-activation-rules)**, edit a mode and add the desired apps under **Activate for apps**. Repeat for other modes. Superwhisper owns these rules. The button uses Superwhisper’s active mode.
- After moving the app to its permanent location, turn on **Device → Launch at login**. Approve in macOS Login Items if requested. The switch reflects macOS status.

## Button behavior and privacy

- Use short taps. Holding the button can put the mic into pairing mode. The helper waits for release, rejects holds of 800 ms or longer and normally ignores presses beginning within 500 ms of a recognized release. Practice and either double-tap option allow a second short press after an 80 ms gap, with both releases within 400 ms.
- Only the matching USB Consumer Control interface is claimed. Its volume-up and volume-down events (`E9` and `EA`) count as one button. Some receivers report a complete tap in just a few milliseconds. The helper checks the gap between taps to filter bounce. Keyboard volume keys remain available.
- **Pause Button** releases the interface. **Resume Button** starts listening again. Reconnecting the receiver resets any unfinished press. If the receiver returns before macOS reports the old connection gone, the helper checks again automatically. Pausing, practicing or quitting the helper doesn't stop an existing Superwhisper recording.
- The button requires Input Monitoring. The input check reads Core Audio device metadata and Superwhisper’s `useDefaultAudioDevice` and `selectedDeviceID` preferences. It sends [`superwhisper://record`](https://superwhisper.com/docs/modes/switching-modes#deep-links) directly to `com.superduper.superwhisper` without requesting activation. **Button → Superwhisper Settings…** opens `superwhisper://settings` in the foreground.
- With both options off the helper never checks the front app, checks Accessibility or generates keystrokes. It never captures audio, reads text or clipboard contents, or sends network requests. Superwhisper handles audio, transcription, overlay and paste according to its own settings. Cloud models may send audio to a provider.

## Credits

Adapted from [Phua Kuan Yu (@phuaky) · dji-wispr](https://github.com/phuaky/dji-wispr). Inspired by [Yang Xiao (@Misakago) · dji-vibe-mic](https://github.com/Misakago/dji-vibe-mic), [shaanguan/mickey](https://github.com/shaanguan/mickey) and [josh-vincent/dji-mic-mini](https://github.com/josh-vincent/dji-mic-mini).

[MIT License](LICENSE) · Copyright (c) 2026 Phua Kuan Yu
