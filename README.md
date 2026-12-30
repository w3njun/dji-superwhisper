<p align="center">
  <img src="docs/images/icon.png" width="88" alt="">
</p>

<h1 align="center">DJI Superwhisper</h1>

<p align="center">
  <strong>Tap to dictate. Tap again to paste.</strong><br>
  A macOS menu bar app that connects your DJI Mic Mini’s pairing button to <a href="https://superwhisper.com/">Superwhisper</a>.
</p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#button-controls">Button controls</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

![Device shows a connected USB receiver and Wireless Mic Rx in dark mode. Practice shows a confirmed button tap in light mode.](docs/images/overview.png)

<p align="center"><sub>Device and Practice · 0.3.1 · Simulated device states</sub></p>

## Quick start

You'll need **macOS 14 or later**, Xcode Command Line Tools, [Superwhisper](https://superwhisper.com/) and a DJI Mic Mini paired with its **USB-C receiver**. Bluetooth alone won't work. No virtual audio driver is needed.

### 1. Build and open the app

```sh
git clone https://github.com/w3njun/dji-superwhisper.git
cd dji-superwhisper
./build.sh
open build
```

Drag **DJI Superwhisper.app** into **Applications** and open it from there. The build script leaves your installed copy untouched.

> [!TIP]
> Planning to rebuild often? [Set a local signing identity](SIGNING.md) before your first build. Reusing the same certificate can help macOS recognize updates and retain permissions.

### 2. Connect the button and microphone

1. Plug in one receiver. Quit any other app that controls its pairing button.
2. In **Device**, choose **Open Input Monitoring…** if prompted. Enable **DJI Superwhisper** and choose **Quit & Reopen** if macOS asks.
3. In **Superwhisper → Sound**, select **Wireless Mic Rx**. Enable [Paste result text](https://superwhisper.com/docs/get-started/settings-advanced#paste-result-text) and grant Superwhisper its own permissions.

Check the **Microphone** row in Device. Superwhisper can stay pinned to another mic even when macOS uses the receiver.

### 3. Try your first tap

Open **Practice** and tap the physical pairing button. Look for a green check beside **USB button** and the message **Tap again to stop**. Tap once more to finish. Practice never records, pastes or sends. Clicking the on-screen mic or pressing <kbd>Return</kbd> runs a separate demo.

**Choose Done or close settings with ⌘W before dictating.** Place your cursor in an empty text field, tap once, speak, then tap again. Keep the field focused until your words appear.

## Button controls

| Gesture | Result |
| --- | --- |
| Tap once | Start dictation in the active Superwhisper mode. |
| Tap again | Stop dictation and let Superwhisper paste into the focused field. |
| Double tap while dictating | **Finish & Send** pastes and sends without review. T3 Code only, off by default. |
| Double tap after reviewing | **Send After Review** presses Return in the same T3 Code chat. Off by default. |

Use short taps. Holding the button can put the transmitter into pairing mode.

<details>
<summary><strong>Set up optional double taps in T3 Code</strong></summary>

<p align="center">
  <img src="docs/images/button.png" width="510" alt="Button settings with Choose Mode, Finish &amp; Send and Send After Review. Both Send switches are off.">
</p>

**Test in Practice first.** Double tap the physical button several times and check that each pair registers as a double tap. Some Mini firmware [uses a double tap to switch connections](https://github.com/Misakago/dji-vibe-mic#readme). If the receiver misses taps, leave both switches off. A single reported tap can still toggle dictation.

On macOS 14.2 or later, turn on either switch in **Button**, then choose **Open Accessibility…** and allow DJI Superwhisper. Keep the T3 Code chat focused and release modifier keys. With either switch on, single taps wait about 400 ms for a second tap.

- **Finish & Send** requires [Superwhisper 3.4+](https://superwhisper.com/docs/get-started/essential-settings.md). Set **Superwhisper → Settings → Shortcuts → Send** to **⌃⌥⌘S** (Control–Option–Command–S). Reserve that global shortcut for Superwhisper. The helper checks the saved shortcut before posting it. Superwhisper finishes, pastes and sends **without review**.
- **Send After Review** requires a single tap to stop dictation first. Wait for the paste, review the message, then double tap within **30 seconds** of stopping. The helper posts Return directly to T3 Code only if Superwhisper is idle and the same chat contains text whose character count changed after stopping and stayed stable across both taps.

The helper checks the front app, window and chat field again before sending. It reads character counts only. Edits can change the count, and same-length replacements can go undetected. Core Audio reports input activity but cannot identify a dictation session. Focus can change after the last check. Always verify delivery in T3 Code. A blocked pair is consumed without a retry or a recording toggle.

</details>

<details>
<summary><strong>Use the menu bar, choose a mode or launch at login</strong></summary>

<p align="center">
  <img src="docs/images/menu.png" width="252" alt="Menu bar with receiver status, input, Practice, Pause Button, Superwhisper Mode, Settings and Quit">
</p>

- **Pause Button** releases the USB interface. **Resume Button** listens again. Pausing, practicing or quitting the helper doesn't stop an existing Superwhisper recording.
- Choose **Superwhisper Mode** in the menu or **Button → Choose Mode** in settings. Confirm the active mode in Superwhisper. For older installations, choose **Load from Documents…** and reopen the submenu. macOS may ask for Documents access. The helper loads those modes for this session.
- For automatic switching, choose **Superwhisper Mode → Set Up App Rules… → Open Settings**. In [Dictate](https://superwhisper.com/docs/modes/modes#auto-activation-rules), edit a mode and add apps under **Activate for apps**.
- Turn on **Device → Launch at login** after moving the app to Applications. Approve in macOS Login Items if asked. Login launches stay in the menu bar.

</details>

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Practice works but dictation doesn't start | Close the settings window. Hardware taps are reserved for practice while it's open. |
| No tap after reconnecting | Wait for **Device → Mic button** to show **Connected**. Try a physical tap in Practice. If needed, pause and resume the button from the menu. |
| The receiver is connected but the wrong mic records | Select **Wireless Mic Rx** in Superwhisper. If it follows the system default, check the macOS input too. Disconnect extra receivers. |
| The app says **Toggle sent** but nothing appears | macOS accepted the request. Check Superwhisper's recording overlay and the focused field before tapping again. |

<details>
<summary><strong>Input Monitoring is already on, but the button still has no access</strong></summary>

<p align="center">
  <img src="docs/images/input-monitoring.png" width="510" alt="Device recovery instructions with Show in Finder, Check Again and Open Input Monitoring">
</p>

An update signed ad hoc can leave macOS pointing to the old copy.

1. In **Device**, choose **Already enabled?** and then **Show in Finder** to locate the running app.
2. Open **System Settings → Privacy & Security → Input Monitoring**. Select the old DJI Superwhisper entry and click **−**.
3. Click **+**, add the copy shown in Finder, enable it and reopen if prompted.
4. Return to **Device** and choose **Check Again** if needed.

The helper never resets permissions. [Local signing](SIGNING.md) can help prevent repeated approvals. Switching signing identities may require a fresh approval.

</details>

<details>
<summary><strong>See live text while speaking</strong></summary>

Use Superwhisper Pro with a [Realtime-capable model](https://superwhisper.com/docs/common-issues/realtime) such as Parakeet. Turn on Realtime in your mode and expand Superwhisper's recording window. The preview appears there. The final text goes to your focused field when you stop.

</details>

## Privacy and development

DJI Superwhisper listens for button presses. It never records audio, reads dictated text or clipboard contents, or makes network requests. With both Send options off, it doesn't inspect the front app, check Accessibility or generate keystrokes.

**Superwhisper handles audio, transcription and pasting.** Its privacy settings and model choice apply. Cloud models may send audio to a provider.

<details>
<summary><strong>USB events, input checks and Superwhisper integration</strong></summary>

- The helper claims only the USB Consumer Control interface on receiver `2CA3:4011`. Its volume-up and volume-down events (`E9` and `EA`) act as one button. Keyboard volume keys remain available.
- A tap counts on release, even when the receiver reports a pulse lasting only a few milliseconds. Holds of 800 ms or more are ignored. Normally a second press within 500 ms is suppressed. In Practice or with Send enabled, two short taps can pair after an 80 ms gap if both releases occur within 400 ms. Reconnecting clears unfinished presses.
- The microphone check compares Core Audio metadata with Superwhisper's `useDefaultAudioDevice` and `selectedDeviceID` preferences. Missing or ambiguous inputs need manual verification.
- The helper directs [`superwhisper://record`](https://superwhisper.com/docs/modes/switching-modes#deep-links) to `com.superduper.superwhisper` without asking it to take focus. It never automatically retries a toggle. **Superwhisper Settings…** opens `superwhisper://settings` in the foreground.
- Mode selection uses `superwhisper://mode?key=…`. Modes come from `~/superwhisper/modes` or, on request, `~/Documents/superwhisper/modes`. The helper skips meeting modes, malformed files and symlinks. It keeps names and keys in memory, never logs prompts, edits modes or reads recordings.

</details>

<details>
<summary><strong>Run the offline checks</strong></summary>

```sh
./test.sh
./Tests/Signing.sh
```

Tests use synthetic button events, native AppKit controls, fake devices and disposable signing fixtures. They require no receiver or privacy permissions, launch no external apps and make no recordings.

To start in button test mode for one launch, quit the helper and run `open "/Applications/DJI Superwhisper.app" --args --test-button`.

</details>

## Credits

Forked from [**dji-wispr**](https://github.com/phuaky/dji-wispr) by [Phua Kuan Yu (@phuaky)](https://github.com/phuaky), inspired by [**dji-vibe-mic**](https://github.com/Misakago/dji-vibe-mic) by [Yang Xiao (@Misakago)](https://github.com/Misakago).

Additional inspiration from [shaanguan/mickey](https://github.com/shaanguan/mickey) and [josh-vincent/dji-mic-mini](https://github.com/josh-vincent/dji-mic-mini).

[MIT License](LICENSE) · Copyright © 2026 Phua Kuan Yu
