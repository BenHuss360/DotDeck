# DotDeck Music

A native macOS visualiser for the Epomaker DynaTab 75X UK. Monitor two Mixxx decks on Mac, play a local audio file, or turn Mac audio into 21 levels for the keyboard’s built-in Music Follow effect.

**The Mac preview works without a keyboard.** Wired keyboard output requires Music Follow and also affects the key backlights. To keep your normal key lighting, use the Mixxx preview on your Mac and leave **Send to keyboard** off.

## Build

With a recent Xcode toolchain on macOS 14.2 or later, run these commands in the project folder.

```sh
bash build.sh
open "../DotDeck Music.app"
```

The build runs offline checks and creates an ad hoc signed app for your Mac. Set `DOTDECK_APP` to choose another output location. Quit any older copy before launching the new one. The app has no updater and includes no manufacturer firmware.

## Connect Mixxx

1. Copy [DotDeck.midi.xml](mixxx/DotDeck.midi.xml) and [DotDeck.js](mixxx/DotDeck.js) together into your Mixxx user controllers folder. For a sandboxed Mac installation, this is commonly `~/Library/Containers/org.mixxx.mixxx/Data/Library/Application Support/Mixxx/controllers/`. Other installations may use `~/Library/Application Support/Mixxx/controllers/`.
2. Open DotDeck first, then Mixxx. If Mixxx was already running, restart it when convenient so it discovers the new port and files.
3. In **Mixxx → Preferences → Controllers**, select the **DotDeck** virtual port, load the **DotDeck** mapping, enable it and apply. Keep your regular DJ controller on its existing mapping. Never apply this mapping to a hardware controller.
4. Play a track on deck 1 or 2. The two meters and beat lights update on the Mac independently. Check the track’s beat grid if its level moves without a pulse.
5. Optional keyboard output is available when USB and Mixxx are ready. Click **Send to keyboard**. Stop other DotDeck playback first. Click **Stop** to end USB output. The Mac preview keeps monitoring Mixxx.

The output-only mapping reads Mixxx’s [deck controls](https://manual.mixxx.org/2.5/en/chapters/appendix/mixxx_controls) every 40 ms using [MIDI scripting](https://github.com/mixxxdj/mixxx/wiki/Midi-Scripting). It sends MIDI channel 16 control changes to the DotDeck virtual destination. It never controls playback or changes the mix.

| Deck | Level | Beat |
|---|---|---|
| 1 | CC 20 | CC 21 |
| 2 | CC 22 | CC 23 |

Levels range from 0 to 127. Beat indicators hold for 120 ms on a rising beat signal while playing. Each deck clears after 400 ms without fresh levels. The Mixxx preview needs no microphone or system audio permission. No audio, track names or library records travel over MIDI.

## Keyboard features and limits

The USB path checks for one wired UK board 1723 with keyboard V102 and display V103. The app queries the lighting and display modes on connection. Use **Check USB** to retry. Firmware and board variants outside this profile are untested.

- **Keys + display** means both report mode 20. The stock 60 × 9 display repeats groups of bars. The two logical meters can appear in several places.
- **Keys only** means the key lighting reports 20 and the display reports 3. If the panel goes idle, start a stream and choose **Enable display…** only if you want to save the normal Music Follow lighting setting. The explicit **Save once** action can rewrite the keyboard’s settings in flash. DotDeck never automatically retries it.
- **Music Follow required** means the selected lighting is outside the supported pair. This version expects Music Follow to have already been selected through the keyboard software. It will not change ordinary lighting automatically.
- **Clear pixels** runs two full-height sweeps with a one-second pause and takes about five seconds. The sweep uses level reports only and checks the mode before both passes. Stop and track completion send silence without a bright sweep.

**Start Mac audio** analyses system output, including other apps and alerts, using [Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). Allow system audio recording if macOS prompts. **Open track…** plays a local mono or stereo song. **Test bars** runs a silent pattern. Audio analysis stays in memory. The source code includes no firmware flasher, picture uploader or key logger.

## Verification

The stock USB visualiser was observed on both the keyboard and display. The Mixxx integration has separate mapping tests, a macOS Core MIDI loopback test and simulated level-to-report tests. A live Mixxx performance on a physical 75X remains to be verified.

The wired stock firmware can accept a separate display selection but in simulation it forwarded stale values with the ordinary key effect selected. Four changing inputs produced one unchanged pattern with lighting mode 4 and four distinct patterns with mode 20. Simulated wireless receive paths passed fresh levels with mode 4. Those tests began after radio reception and do not establish physical wireless support. DotDeck has no wireless device transport.

To repeat the optional mapping and virtual MIDI tests with Node.js and the Swift toolchain, run the following after building.

```sh
node tests/mapping.js
swiftc Panel.swift Mixxx.swift tests/Loopback.swift -o .build/loopback
.build/loopback
```

The loopback targets only a temporary endpoint it creates. Neither test needs a keyboard. The firmware emulation work used separate private inputs and is outside this repository.

## License

Copyright © 2026 @benhuss360. Original DotDeck code is licensed under [GPL-3.0-only](LICENSE). Preserve the [attribution notice](NOTICE) in distributed copies. This is an independent project.
