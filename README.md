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
- **Saves recordings on the device**: a 12-second WAV clip when snoring starts (at most one every 5 minutes, 40 per night), stored in the app's private documents folder.
- **Home** shows last night: minutes of snoring, the loudest moment, and snoring per hour.
- **History** shows the last 7 nights and each night's loudest clips, which you can play or delete
  (deleting a clip keeps its snore time in the stats). Tap a night for its full report:
  snoring time, % of the night, snores per hour, a timeline, and every clip. Delete a whole
  night from there.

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

## Tips (Settings → Support amber)

Optional one-off tips through Google Play Billing / App Store in-app purchase
(`lib/services/tip_jar.dart`, `in_app_purchase` package). Tips unlock nothing.
Before they show up, create three **consumable** products with these IDs in both
Google Play Console and App Store Connect (prices come from the store):

| Product ID   | Shown as     |
|--------------|--------------|
| `tip_small`  | Small tip    |
| `tip_medium` | Kind tip     |
| `tip_large`  | Generous tip |

Google Play only returns products for a build uploaded to a testing track and
installed by a licence tester; on iOS, enable the In-App Purchase capability and
test with a sandbox account or a StoreKit configuration file. Missing products are
hidden; if none exist, the page says tips aren't available.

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
