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

The tests replay synthetic button events, drive a native menu with fake devices and use disposable mode files and a fake workspace. They need no hardware or permissions, open no apps and make no recordings.

The build creates and verifies an ad-hoc signed `build/DJI Superwhisper.app`. It doesn't install, launch or replace an app in Applications. Move the bundle to your preferred location before opening it and granting permission.

## First use

1. Plug in the receiver. Quit other apps that control its button, including DJIWispr. Open **DJI Superwhisper**.
2. From the menu bar icon choose **Open Input Monitoring…** and enable **DJI Superwhisper**. Relaunch if macOS asks. After rebuilding, you may need to grant access again.
3. When the menu shows **Wireless Mic Rx · Connected**, choose **Test Button**. Tap the pairing button and check for **Tap detected · No toggle sent**. Choose **End Button Test** to enable dictation.
4. Choose **Superwhisper Settings…**. Under **Sound**, select **Wireless Mic Rx**. Enable [Paste result text](https://superwhisper.com/docs/get-started/settings-advanced#paste-result-text) and complete Superwhisper's own permissions setup.
5. Put the cursor in an editable text field. Tap once, check Superwhisper's overlay, speak and tap again. Keep the field focused until the text appears. The helper never presses Return.

**Toggle sent** means macOS accepted the handoff. Check Superwhisper's overlay for recording state. If a handoff fails, open Superwhisper and check its state before tapping again. The helper never retries a toggle automatically.

For **live text while you speak**, use Superwhisper Pro with a [Realtime-capable model](https://superwhisper.com/docs/common-issues/realtime) such as Parakeet, turn on Realtime in your mode and expand the recording window. The preview appears in Superwhisper. The final text goes to the focused field when you stop.

To start in button test mode, quit the helper and run `open "/Applications/DJI Superwhisper.app" --args --test-button`. This applies to that launch only.

## Check the microphone

The receiver connection tells you whether the button works. The next line checks Superwhisper’s configured input against the microphones available in macOS. **Input · Wireless Mic Rx** means the selected device matches the receiver name. The helper reads Superwhisper’s saved device ID when a specific mic is selected. It checks the macOS default only when Superwhisper is set to follow it.

- **Different mic selected** or **Selected mic unavailable** — open **Superwhisper Settings… → Sound** and choose **Wireless Mic Rx**.
- **Check input in Superwhisper** — the helper couldn’t verify the selection. Check **Sound** directly. The helper never changes the input or checks live audio.
- **Retry Connection** releases and reopens the USB button interface and refreshes the checks. It never repeats a dictation command.

## Modes and login

- **Superwhisper Mode** lists local dictation modes from `~/superwhisper/modes`. For older installations choose **Load from Documents…** and reopen the submenu. This reads `~/Documents/superwhisper/modes` for this session and may request Documents access. If denied, check **System Settings → Privacy & Security → Files & Folders** and try again. You can use the button without granting this access.
- Click a mode to request it through `superwhisper://mode?key=…`. Check the active mode in Superwhisper. The helper skips meeting modes, malformed files and symlinks. It keeps names and keys in memory, never logs prompts, edits modes or reads recordings.
- For automatic switching choose **Superwhisper Mode → Set Up App Rules… → Open Settings**. In Superwhisper, open **Modes**, edit a mode and add the desired apps under **Activate for apps**. Repeat for other modes. Superwhisper owns these rules. Button taps only toggle dictation.
- **Launch at Login** uses macOS Login Items. Click once to enable, then approve in System Settings if requested. Click the checked item to disable. The checkmark reflects macOS status. Move the app to its permanent location before enabling it.

## Button behavior and privacy

- Use short taps. Holding the button can put the mic into pairing mode. The helper waits for release, rejects holds of 800 ms or longer and ignores presses beginning within 500 ms of a recognized release.
- Only the matching USB Consumer Control interface is claimed. Its volume-up and volume-down events (`E9` and `EA`) count as one button. Keyboard volume keys remain available.
- **Pause Button** releases the interface. **Resume Button** starts listening again. Reconnecting the receiver resets any unfinished press. Pausing, testing or quitting the helper doesn't stop an existing Superwhisper recording.
- The button requires Input Monitoring. The input check reads Core Audio device metadata and Superwhisper’s `useDefaultAudioDevice` and `selectedDeviceID` preferences. It sends [`superwhisper://record`](https://superwhisper.com/docs/modes/switching-modes#deep-links) directly to `com.superduper.superwhisper` without requesting activation. The Settings menu item opens `superwhisper://settings` in the foreground.
- The helper doesn't generate keystrokes, request Accessibility, access audio or the clipboard, read text fields or send network requests. Superwhisper handles audio, transcription, overlay and paste according to its own settings. Cloud models may send audio to a provider.

## Credits

Adapted from [Phua Kuan Yu (@phuaky) · dji-wispr](https://github.com/phuaky/dji-wispr). Inspired by [Yang Xiao (@Misakago) · dji-vibe-mic](https://github.com/Misakago/dji-vibe-mic), [shaanguan/mickey](https://github.com/shaanguan/mickey) and [josh-vincent/dji-mic-mini](https://github.com/josh-vincent/dji-mic-mini).

[MIT License](LICENSE) · Copyright (c) 2026 Phua Kuan Yu
