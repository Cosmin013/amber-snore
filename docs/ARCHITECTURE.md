# How Amber works

This document explains how the app is put together: the layers, how audio gets from the
microphone to a saved clip, how a night is stored and turned into stats, and the widget tree
of every screen. Links point at the code (file and line), so you can jump straight to it.

Line numbers are correct as of the commit that added this file; if a link lands a few lines
off, the named class or function is right next to it.

## Contents

- [Layers](#layers)
- [Recording a night](#recording-a-night)
  - [Start and stop](#start-and-stop)
  - [From microphone to saved clip](#from-microphone-to-saved-clip)
  - [Episodes and clips](#episodes-and-clips)
  - [Keeping the microphone alive](#keeping-the-microphone-alive)
- [Data model and storage](#data-model-and-storage)
- [Stats](#stats)
- [Clip actions](#clip-actions)
- [Widget tree](#widget-tree)
  - [App and tabs](#app-and-tabs)
  - [Home](#home)
  - [Settings sheet](#settings-sheet)
  - [Recording screen](#recording-screen)
  - [History](#history)
  - [Night recap](#night-recap)
  - [Clip row](#clip-row)
- [Debug mode](#debug-mode)
- [Platform setup](#platform-setup)
- [Tests](#tests)

## Layers

```
lib/
  main.dart            app start, theme, first screen
  screens/             full screens (Home, History, Recording, Night recap)
  widgets/             reusable pieces (clip row, charts, background, icons)
  services/            recording, storage, playback, platform glue
  audio/               signal processing: detector, YAMNet, buffers, WAV files
  models/              SleepSession, SnoreEvent, SnoreClip, NightStats
  util/                formatting and link constants
```

Dependencies point downwards: screens use widgets and services, services use `audio/` and
`models/`, and `models/` depends on nothing else in the app.

| Concept | Owner |
| --- | --- |
| One night being recorded | [`NightRecorder`](../lib/services/night_recorder.dart#L31) |
| Is this sound a snore? (gates) | [`SnoreDetector`](../lib/audio/snore_detector.dart#L111) |
| Is this sound a snore? (model) | [`YamnetClassifier`](../lib/audio/yamnet_classifier.dart#L12) |
| Cutting one clip per episode | [`EpisodeClipRecorder`](../lib/services/episode_clip_recorder.dart#L20) |
| A night, its snores and clips | [`SleepSession`](../lib/models/sleep_session.dart#L171) |
| A night's numbers | [`NightStats`](../lib/models/sleep_session.dart#L146) |
| Files on the device | [`SessionStore`](../lib/services/session_store.dart#L11) |
| Playing clips | [`ClipPlayer`](../lib/services/clip_player.dart#L15) |

## Recording a night

### Start and stop

1. Home's start button calls [`_startNight`](../lib/screens/home_screen.dart#L61), which pushes
   [`RecordingScreen`](../lib/screens/recording_screen.dart#L12) with the chosen sensitivity.
2. The recording screen creates a [`NightRecorder`](../lib/services/night_recorder.dart#L31)
   and calls [`start`](../lib/services/night_recorder.dart#L104). That:
   - asks for microphone permission (returns `false` if refused),
   - creates the [`SleepSession`](../lib/models/sleep_session.dart#L171), the
     [`RingBuffer`](../lib/audio/ring_buffer.dart#L6), the
     [`SnoreDetector`](../lib/audio/snore_detector.dart#L111) and the
     [`EpisodeClipRecorder`](../lib/services/episode_clip_recorder.dart#L20),
   - sets up the audio session ([`RecordingAudioSession.begin`](../lib/services/recording_audio_session.dart#L29)),
   - starts the Android foreground service ([`NightService.start`](../lib/services/night_service.dart#L19)),
   - opens the microphone ([`_openMic`](../lib/services/night_recorder.dart#L232)),
   - marks the night as being recorded (`SessionStore.recordingId`, so History doesn't show it yet)
     and saves it, then autosaves every minute.
3. Holding "Stop and save night" calls [`stop`](../lib/services/night_recorder.dart#L201): it
   closes the microphone, waits for pending YAMNet checks, closes the open clip
   ([`EpisodeClipRecorder.finish`](../lib/services/episode_clip_recorder.dart#L94)), clears
   `recordingId` and saves the night one last time. The screen pops with the session, and Home
   opens its [Night recap](#night-recap).

The recording screen can't be left with Back (`PopScope(canPop: false)`), so History and the
clip lists can't be used while tonight is recording.

### From microphone to saved clip

```
mic (record plugin, PCM16, 16 kHz, mono)
 └─ NightRecorder._onData
     ├─ MicWatchdog.onSamples          stalls / system silencing → restart
     ├─ RingBuffer.add                 last ~50 s of audio in memory
     ├─ NightDebugLog.addSamples       debug nights only
     ├─ SnoreDetector.addSamples       loudness gate → pitch gate → duration check
     │    └─ onSnore → NightRecorder._onSnore
     │         └─ YamnetClassifier.snoringScore (on a copy of the sound)
     │              └─ NightRecorder._decide → _addSnore
     │                   ├─ SleepSession.addSnore
     │                   └─ EpisodeClipRecorder.addSnore   opens / extends the clip
     └─ EpisodeClipRecorder.onAudio    writes clip audio, closes the clip after the gap
```

Step by step:

1. **Microphone.** [`_recordConfig`](../lib/services/night_recorder.dart#L41) asks the
   `record` plugin for a PCM16 stream at 16 kHz, mono, with voice processing (auto gain, echo
   cancelling, noise suppression) turned off, because it can filter out snoring. 16 kHz mono is
   what YAMNet expects, so the app never resamples or downmixes.
2. **Bytes to samples.** [`_onData`](../lib/services/night_recorder.dart#L353) turns bytes into
   samples ([`_decode`](../lib/services/night_recorder.dart#L364), carrying an odd byte over to
   the next chunk) and hands them to the watchdog, the ring buffer, the debug log, the detector
   and the clip recorder.
3. **Loudness gate.** [`_processFrame`](../lib/audio/snore_detector.dart#L193) measures each
   32 ms frame. The baseline is a low percentile of the last minute of *quiet* audio, so snoring
   doesn't raise it. A frame is "active" when it is
   [`marginDb`](../lib/audio/snore_detector.dart#L31) above the baseline. The margin comes from
   the sensitivity slider ([`Sensitivity`](../lib/models/sleep_session.dart#L6)).
4. **Pitch gate.** While a sound lasts,
   [`_accumulateSpectrum`](../lib/audio/snore_detector.dart#L249) adds up its energy below 800 Hz
   versus 50 Hz–4 kHz.
5. **Duration check.** When the sound ends,
   [`_finishEvent`](../lib/audio/snore_detector.dart#L262) rejects it if it is shorter than
   0.25 s, longer than 5 s, or not mostly low-pitched.
   [`_addCandidate`](../lib/audio/snore_detector.dart#L288) also rejects the tail of the last
   sound after a short dip. Everything else goes to `onSnore`.
6. **YAMNet.** [`_onSnore`](../lib/services/night_recorder.dart#L408) copies the sound from the
   ring buffer, widened to at least one 0.975 s YAMNet window
   ([`yamnetRange`](../lib/audio/snore_check.dart#L14)), and runs
   [`snoringScore`](../lib/audio/yamnet_classifier.dart#L73) in the background.
   [`_decide`](../lib/services/night_recorder.dart#L431) keeps it if the "Snoring" score reaches
   [`minSnoringScore`](../lib/models/sleep_session.dart#L27) (stricter at lower sensitivity).
   Without the model, every sound that passes the gates counts.
7. **Counting.** [`_addSnore`](../lib/services/night_recorder.dart#L438) adds the snore to the
   night ([`SleepSession.addSnore`](../lib/models/sleep_session.dart#L221) merges snores less
   than 1 s apart) and tells the clip recorder.
8. **Clip.** [`EpisodeClipRecorder`](../lib/services/episode_clip_recorder.dart#L20) streams the
   episode's audio from the ring buffer into a WAV file
   ([`WavFileWriter`](../lib/audio/wav_file_writer.dart#L11)) in the app's `clips/` folder; see
   below.

### Episodes and clips

An **episode** is a run of snores where each one starts at most
[`episodeGapSec`](../lib/models/sleep_session.dart#L210) (30 s) after the previous one ended. The
rule lives in one place, [`SleepSession.sameEpisode`](../lib/models/sleep_session.dart#L215),
and is used both for the stats and for cutting clips, so a night has **one clip per episode**.

[`EpisodeClipRecorder`](../lib/services/episode_clip_recorder.dart#L20):

- [`addSnore`](../lib/services/episode_clip_recorder.dart#L57): a snore in the same episode
  stretches the open clip to the snore's end plus 1 s of padding. A snore after the gap closes
  the open clip and opens a new one, starting 1 s before the snore.
- [`onAudio`](../lib/services/episode_clip_recorder.dart#L75): after each chunk of audio, writes
  what the open clip still needs. It closes the clip once no snore can still join: the gap has
  passed, plus the longest a snore can take to be reported
  ([`maxReportDelaySec`](../lib/audio/snore_detector.dart#L162)), and no YAMNet check is pending.
- [`flush`](../lib/services/episode_clip_recorder.dart#L90) runs with the minute autosave, so the
  open clip stays playable if the app is killed.
- Each change is pushed to the night with
  [`SleepSession.putClip`](../lib/models/sleep_session.dart#L243). A clip that fails to save is
  removed from the night again.

Clip files are named `<night id>_<start ms>.wav`.

### Keeping the microphone alive

- **Android:** [`NightService`](../lib/services/night_service.dart#L11) starts
  `NightRecordingService.kt`, a microphone foreground service with a "Listening for snoring"
  notification and a partial wake lock.
- **iOS:** [`RecordingAudioSession`](../lib/services/recording_audio_session.dart#L13) uses
  play-and-record, mixing with other apps. The `audio` background mode is set in `Info.plist`.
  After an interruption (call, Siri, alarm) the session is
  [reactivated](../lib/services/recording_audio_session.dart#L40) before the microphone reopens.
- **Both:** [`MicWatchdog`](../lib/services/mic_watchdog.dart#L13) notices when audio stops
  arriving or the system silences the microphone.
  [`_listenForAudioEvents`](../lib/services/night_recorder.dart#L293) listens for interruptions
  and device changes. Either one calls [`_restart`](../lib/services/night_recorder.dart#L260),
  which closes and reopens the microphone while the night carries on. Every restart is written
  to the night's [`RecordingLog`](../lib/services/recording_log.dart#L12).

## Data model and storage

[`lib/models/sleep_session.dart`](../lib/models/sleep_session.dart):

- [`SleepSession`](../lib/models/sleep_session.dart#L171): id, start, end, sensitivity margin,
  and its snores and clips. Both lists are kept sorted by time and are read-only from outside;
  they change only through `addSnore`, `putClip` and `removeClip`.
- [`SnoreEvent`](../lib/models/sleep_session.dart#L51): when a snore started and how long it
  lasted. Nothing else about the sound is saved.
- [`SnoreClip`](../lib/models/sleep_session.dart#L80): file name, start, length, and the
  [`notSnore`](../lib/models/sleep_session.dart#L103) mark.

[`SessionStore`](../lib/services/session_store.dart#L11) is the only code that touches files.
Everything stays on the device:

| What | Where |
| --- | --- |
| Night (JSON) | app documents `sessions/<id>.json`, written atomically through a `.tmp` file |
| Clips (WAV) | app documents `clips/` |
| Recording log | `logs/<id>.log` (Android: external app folder, readable with `adb pull`) |
| Debug recording | `debug/<id>/` (same base folder as the logs) |

Every save or delete bumps [`SessionStore.changes`](../lib/services/session_store.dart#L18).
Home, History and the Night recap listen to it and reload.
[`loadAll`](../lib/services/session_store.dart#L55) returns nights newest first and leaves out
the one being recorded.

## Stats

[`NightStats.of`](../lib/models/sleep_session.dart#L146) is computed once per screen build and
passed down:

- **Episodes:** [`episodes()`](../lib/models/sleep_session.dart#L265) groups snores with
  `sameEpisode`, leaving out snores heard during clips marked "Not a snore".
- **Snoring time:** the sum of the episodes' lengths.
- **% of the night:** snoring time divided by the night's length.

Charts use the same episodes:
[`snoreMinutesByHour`](../lib/models/sleep_session.dart#L286) for Home's hourly bars, and
[`SnoreTimeline`](../lib/widgets/snore_timeline.dart#L13) for the Night recap's "% snored"
graph (up to [48 points](../lib/widgets/snore_timeline.dart#L31), one per stretch of the night).

## Clip actions

All of these are in [`ClipTile`](../lib/widgets/clip_tile.dart#L54) and
[`DeleteNightClipsButton`](../lib/widgets/clip_tile.dart#L12):

| Action | What happens | Code |
| --- | --- | --- |
| Tap the row or the play button | Play / pause the clip | [`_play`](../lib/widgets/clip_tile.dart#L66) → [`ClipPlayer.toggle`](../lib/services/clip_player.dart#L45) |
| Not a snore | Mark or unmark, with no popup. The clip is kept and greyed out, and its snores leave the stats | [`SessionStore.setNotSnore`](../lib/services/session_store.dart#L90) |
| Delete | After confirming, removes the clip and its file. A normal clip's snores stay in the stats; a marked clip's snores stay out | [`SessionStore.deleteClip`](../lib/services/session_store.dart#L94), [`SleepSession.removeClip`](../lib/models/sleep_session.dart#L255) |
| Delete all clips (per night) | After confirming, deletes all of that night's clips. The night and its stats stay | [`SessionStore.deleteAllClips`](../lib/services/session_store.dart#L102) |
| Delete night (Night recap) | After confirming, deletes the night, its clips, log and debug recording | [`SessionStore.delete`](../lib/services/session_store.dart#L111) |

Every confirmation uses [`confirmDelete`](../lib/widgets/confirm_delete.dart#L4).
[`ClipPlayer`](../lib/services/clip_player.dart#L15) plays one clip at a time, and each screen
owns its own player.

## Widget tree

Only the meaningful widgets are shown; padding, spacing and layout boxes are left out.
`_Private` widgets live in the same file as their screen.

### App and tabs

```
SnoreApp                                    main.dart
└─ MaterialApp (dark theme: buildTheme)
   └─ AppShell                              screens/app_shell.dart
      └─ Scaffold
         └─ Stack
            ├─ IndexedStack                 keeps both tabs alive
            │  ├─ HomeScreen                tab 0
            │  └─ HistoryScreen             tab 1
            └─ _AmberNavBar                 see-through bottom bar
```

- [`main`](../lib/main.dart#L10) keeps the splash screen up while YAMNet loads (at most 4 s),
  loads the debug flag and runs [`SnoreApp`](../lib/main.dart#L30).
- [`AppShell`](../lib/screens/app_shell.dart#L9) /
  [`build`](../lib/screens/app_shell.dart#L20), [`_AmberNavBar`](../lib/screens/app_shell.dart#L58).
- Theme: [`buildTheme`](../lib/theme.dart#L79), colours `AmberColors`, card style
  [`amberCard`](../lib/theme.dart#L73).

### Home

[`HomeScreen`](../lib/screens/home_screen.dart#L19) /
[`build`](../lib/screens/home_screen.dart#L102)

```
HomeScreen
└─ AmberBackground                          widgets/amber_background.dart
   └─ SingleChildScrollView
      └─ Column
         ├─ Row
         │  ├─ GestureDetector → AmberWordmark   7 quick taps: debug mode
         │  └─ IconButton (Settings)        opens _SettingsSheet
         ├─ AmberRings
         │  └─ _StartButton                 → RecordingScreen
         ├─ _PrivacyPill
         └─ _NoNights | _LastNight          latest night
                        ├─ minutes of snoring, % and episodes
                        ├─ MiniBars         snoring minutes per hour
                        └─ TextButton       "Listen to clips" → History tab
```

[`_StartButton`](../lib/screens/home_screen.dart#L167),
[`_PrivacyPill`](../lib/screens/home_screen.dart#L209),
[`_NoNights`](../lib/screens/home_screen.dart#L236),
[`_LastNight`](../lib/screens/home_screen.dart#L252),
[`MiniBars`](../lib/widgets/mini_bars.dart#L11),
[`AmberBackground`](../lib/widgets/amber_background.dart#L9),
[`AmberRings`](../lib/widgets/amber_background.dart#L117),
[`AmberWordmark`](../lib/widgets/amber_icons.dart#L110).

### Settings sheet

Opened with [`showModalBottomSheet`](../lib/screens/home_screen.dart#L94); returns the chosen
[`Sensitivity`](../lib/models/sleep_session.dart#L6).

```
_SettingsSheet                              screens/home_screen.dart
└─ SafeArea → Column
   ├─ Slider                                sensitivity (4–16 dB margin)
   ├─ SettingsLink "Send feedback"          mailto: feedbackEmail
   ├─ SettingsLink "Source code"            sourceCodeUrl
   ├─ SwitchListTile "Debug mode"           only once debug mode was unlocked
   └─ FilledButton "Done"
```

[`_SettingsSheet`](../lib/screens/home_screen.dart#L351) /
[`build`](../lib/screens/home_screen.dart#L364),
[`SettingsLink`](../lib/widgets/settings_link.dart#L8). The addresses are in
[`links.dart`](../lib/util/links.dart).

### Recording screen

[`RecordingScreen`](../lib/screens/recording_screen.dart#L12) /
[`build`](../lib/screens/recording_screen.dart#L131). It owns the `NightRecorder` and rebuilds
through a `ListenableBuilder` when the recorder notifies (at most every 150 ms).

```
RecordingScreen
└─ PopScope (canPop: false)                 Back shows "hold to stop"
   └─ Scaffold → GestureDetector            tap: dim / wake
      └─ AmberBackground → SafeArea
         └─ AnimatedOpacity                 dims after 10 s
            └─ IgnorePointer (while dimmed)
               └─ ListenableBuilder (NightRecorder)
                  └─ Column
                     ├─ Row
                     │  ├─ _Counter         snoring episodes
                     │  ├─ _StatusPill      Measuring room / Listening / Snoring heard
                     │  └─ _Counter         time saved as clips
                     ├─ AmberRings → clock + "Recording for …"
                     ├─ _LevelBars          live sound level
                     └─ OutlinedButton      hold: stop and save
```

[`_Counter`](../lib/screens/recording_screen.dart#L288),
[`_StatusPill`](../lib/screens/recording_screen.dart#L315),
[`_LevelBars`](../lib/screens/recording_screen.dart#L352).

### History

[`HistoryScreen`](../lib/screens/history_screen.dart#L15) /
[`build`](../lib/screens/history_screen.dart#L63). It loads all nights with their `NightStats`
and reloads on `SessionStore.changes`.

```
HistoryScreen
└─ AmberBackground → Stack
   ├─ AmberRings
   └─ ListView
      ├─ "History", "Last N nights"
      ├─ _WeekCard                          average + MiniBars for the last 7 nights
      └─ _NightSection (one per night)
         ├─ InkWell (date, snoring time, clip count)   → Night recap
         ├─ ClipTile × first 3 clips
         ├─ Row
         │  ├─ TextButton "All N clips →"   → Night recap
         │  └─ DeleteNightClipsButton
         └─ help text (first night only)
```

[`_WeekCard`](../lib/screens/history_screen.dart#L140),
[`_NightSection`](../lib/screens/history_screen.dart#L193).

### Night recap

[`SessionDetailScreen`](../lib/screens/session_detail_screen.dart#L19) /
[`build`](../lib/screens/session_detail_screen.dart#L85). It is opened from Home after a night
ends, from Home's latest night, and from History.

```
SessionDetailScreen
└─ AmberBackground → Scaffold → Stack
   ├─ AmberRings
   └─ ListView
      ├─ Row: Back, date, Delete night
      ├─ "Night recap", start → end, length
      ├─ _StatGrid → _Stat × 3              snoring time, % of night, episodes
      ├─ card "Through the night"
      │  └─ SnoreTimeline                   % snored graph
      ├─ NightDebugSection                  debug nights only
      ├─ RecordingLogCard                   debug mode only
      ├─ "Recordings", N clips saved
      ├─ ClipTile × first 3 (or all)
      ├─ DeleteNightClipsButton
      └─ TextButton "See all N clips →"
```

[`_StatGrid`](../lib/screens/session_detail_screen.dart#L262),
[`_Stat`](../lib/screens/session_detail_screen.dart#L295),
[`SnoreTimeline`](../lib/widgets/snore_timeline.dart#L13),
[`NightDebugSection`](../lib/widgets/night_debug_section.dart#L14),
[`RecordingLogCard`](../lib/widgets/recording_log_card.dart#L7).

### Clip row

[`ClipTile`](../lib/widgets/clip_tile.dart#L54) /
[`build`](../lib/widgets/clip_tile.dart#L96). It rebuilds when its `ClipPlayer` changes.

```
ClipTile
└─ ListenableBuilder (ClipPlayer)
   └─ Container (amberCard; grey overlay if "Not a snore")
      └─ Material → InkWell                 tap anywhere: play / pause
         └─ Row
            ├─ IconButton.filled            play / pause
            ├─ Column                       time, length (· Not a snore)
            ├─ IconButton                   Not a snore (toggle)
            └─ IconButton                   delete (asks first)
```

## Debug mode

It is turned on with 7 quick taps on the logo
([`_onLogoTap`](../lib/screens/home_screen.dart#L73)) and saved by
[`DebugMode`](../lib/services/debug_mode.dart). On debug nights
[`NightDebugLog`](../lib/services/night_debug_log.dart#L104) also saves the whole night's audio
(about 115 MB per hour), a loudness log, and every sound with why it was kept or rejected.
[`NightDebugSection`](../lib/widgets/night_debug_section.dart#L14) shows them on the Night recap
as a zoomable loudness graph that can be played from any point.

## Platform setup

- **Android** ([`AndroidManifest.xml`](../android/app/src/main/AndroidManifest.xml)):
  `RECORD_AUDIO`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, the
  `NightRecordingService` service, and `<queries>` for opening https and mailto links.
  Native code is in [`android/app/src/main/kotlin`](../android/app/src/main/kotlin).
- **iOS** ([`Info.plist`](../ios/Runner/Info.plist)): `NSMicrophoneUsageDescription` and
  `UIBackgroundModes` → `audio`.

## Tests

Tests are in [`test/`](../test). Run them with `flutter test`.

| Test | Covers |
| --- | --- |
| [`snore_detector_test.dart`](../test/snore_detector_test.dart) | the gates on synthetic sounds, report delay |
| [`recordings_test.dart`](../test/recordings_test.dart) | the detector on real recordings in [`test/recordings`](../test/recordings) |
| [`yamnet_classifier_test.dart`](../test/yamnet_classifier_test.dart) | YAMNet scoring and the window around a sound |
| [`episode_clip_recorder_test.dart`](../test/episode_clip_recorder_test.dart) | one clip per episode over random nights, clip audio, stopping mid-episode |
| [`sleep_session_test.dart`](../test/sleep_session_test.dart) | snores, clips, episodes, stats, "Not a snore", saving and loading |
| [`wav_file_writer_test.dart`](../test/wav_file_writer_test.dart) | WAV files written while recording |
| [`mic_watchdog_test.dart`](../test/mic_watchdog_test.dart) | stall and silencing detection |
| [`recording_log_test.dart`](../test/recording_log_test.dart) | the night's recording log |
| [`night_debug_log_test.dart`](../test/night_debug_log_test.dart) | debug night files |
