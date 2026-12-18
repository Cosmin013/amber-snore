# Amber — Snore Tracker

A Flutter app that listens through the night and detects snoring.
Everything stays on the phone: there is no server and no account.

## What it does

- **Listens all night** through the microphone (16 kHz mono) with the screen kept awake.
- **Detects snoring on the device** (`lib/audio/snore_detector.dart`):
  1. Tracks the room's background noise: a low percentile of the last minute of quiet audio, so snoring doesn't raise it.
  2. Finds sounds that are louder than that background by a margin (4–16 dB, set by the sensitivity slider; 10 dB by default).
  3. Keeps sounds that last 0.25–5 s and have most of their energy below 800 Hz (snoring is low-pitched; speech, alarms and clinking are not). A sound resuming within 0.5 s of the last one's end (and 1.5 s of its start) is treated as its tail, not a new sound.
  4. Checks each one with [YAMNet](https://www.kaggle.com/models/google/yamnet), Google's on-device sound classifier (`assets/models/yamnet.tflite`, run with `flutter_litert`), which decides whether it is snoring. A sound counts only if YAMNet's "Snoring" score reaches a minimum that rises with the margin (0.1 at 7 dB, 0.2 at 10 dB, 0.3 at 14 dB). If the model can't load, every sound that passed the rules is counted. Snores YAMNet confirms less than 1 s apart count as one.
- **Saves one recording per snoring episode** on the device: a WAV clip that starts with the episode's first snore and ends once no snore has followed for `SleepSession.episodeGapSec` (30 s), stored in the app's private documents folder. Episodes in the stats use the same rule, so there is one clip per episode.
- **Home** shows last night: minutes of snoring, the share of the night and the number of episodes, and snoring minutes per hour.
- **History** shows the last 7 nights and each night's clips in recording order. Play or pause a clip,
  delete it (its snore time stays in the stats), or tap **Not a snore**: the clip is kept but
  greyed out, and its snores no longer count in the night's stats. Tap it again to undo.
  **Delete all clips** under a night removes all of that night's recordings at once (after asking); the night and its stats stay. Tap a night for its full report: snoring time,
  % of the night, episodes, a timeline, and every clip. Delete a whole night from there.

## Setup

Requires the Flutter SDK (3.27 or newer).

```bash
./tool/setup_platforms.sh   # creates android/ and ios/, adds mic permissions
flutter run                 # on a real phone; emulators have poor microphones
flutter test                # detector, YAMNet and night-summary tests
```

## Using it

Start the night, put the phone near the bed and plugged in, and leave the app open.
Sensitivity is under the settings button on Home. The screen dims after 10 seconds
(tap to wake it); in the morning, press and hold **Stop and save night**.

Settings also has **Send feedback**, which opens an email to `feedbackEmail`,
and a **Source code** link, which opens `sourceCodeUrl` in the browser (both set
in `lib/util/links.dart`).

## How it works

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains the code: the path from the microphone to a
saved clip, how nights and stats are stored, and the widget tree of every screen, with links
into the source.

## Design

The look follows `design/Snore App Screens.html` ("amber": warm amber on near-black,
no blue light at night). Colours and text styles are in `lib/theme.dart`.

- Fonts (SIL Open Font License, in `assets/fonts/` with their licences): Inter for text,
  Space Grotesk for headings and numbers, Orbitron for the bedside clock.
  They are static, Latin-only cuts of the Google Fonts releases.
- Splash screen: amber logo on #0B0B0B with the wordmark at the bottom, configured in
  `flutter_native_splash.yaml` (images in `assets/splash/`). Rebuild with
  `dart run flutter_native_splash:create`. It stays up only while the YAMNet model
  loads at startup (at most 4 s), then the app opens on Home.
- App icon: `python3 design/icon/make_icons.py` rebuilds the SVG sources and every Android
  (adaptive + themed) and iOS icon size. Needs `rsvg-convert`.

## Limits

- **Android**: while a night is recording, a foreground service
  (`NightRecordingService.kt`) shows a "Listening for snoring" notification so
  recording continues with the screen locked or another app open. Start the
  night from inside the app; Android doesn't let the microphone start from the
  background. On Android 13+, allow notifications or the notification is hidden
  (recording still works). Some phone makers (Xiaomi, Huawei, Samsung) may
  still stop the app overnight unless battery optimisation is turned off for it.
- **iOS**: recording continues when the screen locks (background audio mode).
- YAMNet removes most non-snore sounds (a fan, talking), but a bed
  partner's snoring will still be counted. If you get false positives, lower
  the sensitivity.
