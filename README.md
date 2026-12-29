# dji-wispr

Press the button on your **DJI Mic Mini** transmitter to toggle **Wispr Flow** hands-free dictation on macOS.

One Objective-C file (~360 lines). No virtual audio driver, no reboot, no Xcode or SwiftPM required.

## Why this exists

If you plug the DJI Mic Mini **USB-C receiver** (`Wireless Mic Rx`, `0x2CA3:0x4011`) into your Mac, macOS already sees it as a native 48 kHz USB microphone that Wispr Flow uses directly. You only need to catch the receiver's shutter-click HID event (`0xE9` / `0xEA`) so it toggles Wispr Flow instead of changing your Mac volume.

## Requirements

- macOS 14 or later (Apple Silicon or Intel)
- DJI Mic Mini paired to its USB-C receiver (`2CA3:4011`)
- Xcode Command Line Tools (`xcode-select --install` for `clang`)
- Wispr Flow with a hands-free toggle shortcut (default here: `⌥ Space`)

## Install

```sh
git clone https://github.com/phuaky/dji-wispr.git
cd dji-wispr
./build.sh --install
```

This compiles `DJIWispr.m`, creates `/Applications/DJIWispr.app`, ad-hoc signs it, and launches it in your menu bar.

## Setup

1. Click the menu bar icon and select **Grant Input Monitoring...**, then enable **DJIWispr**. (Relaunch if macOS prompts.)
2. Click the menu bar icon and select **Grant Accessibility...**, then enable **DJIWispr**.
3. Under **Hands-Free Shortcut**, match your Wispr Flow hands-free toggle shortcut (`⌥ Space`, `⌃⌥ Space`, `⌃⌥ D`, or `⌘⇧ Space`).
4. Click **Test Wispr Toggle** to verify, then press the linking button on your DJI Mic Mini transmitter.

Press once to start dictating. Press again to stop and transcribe.

## Notes

- **Why hands-free toggle instead of press-and-hold?** On the DJI Mic Mini transmitter, holding the linking button (~2 s) triggers pairing mode and holding the power button (~2 s) powers off the mic. Single-press toggle works for both short replies and long dictations with zero tap-wait delay.
- **Volume keys stay untouched:** `DJIWispr` seizes only the `0x2CA3:0x4011` USB Consumer Control interface. Your Mac keyboard volume keys work normally.
- **Privacy:** No network access, no audio capture, no clipboard or text-field reading.

## Credits

Inspired by [Misakago/dji-vibe-mic](https://github.com/Misakago/dji-vibe-mic) (which tackles full dongle-free Bluetooth LC3 decoding + a CoreAudio HAL driver), [shaanguan/mickey](https://github.com/shaanguan/mickey), and [josh-vincent/dji-mic-mini](https://github.com/josh-vincent/dji-mic-mini).

## License

MIT. See [LICENSE](LICENSE).
