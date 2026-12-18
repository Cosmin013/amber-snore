import 'dart:io';

import 'package:audio_session/audio_session.dart';

/// The app's audio session while a night is recorded.
///
/// Recording must never interrupt or quieten other apps' audio:
///  * iOS: play-and-record that mixes with other apps (no ducking), and the
///    session is activated for the night.
///  * Android: the session is configured, but audio focus is not requested.
///    Holding focus is what pauses or ducks other apps, and recording from
///    the microphone doesn't need it.
abstract final class RecordingAudioSession {
  static final _configuration = AudioSessionConfiguration(
    avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
    avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.mixWithOthers |
        AVAudioSessionCategoryOptions.defaultToSpeaker,
    avAudioSessionMode: AVAudioSessionMode.defaultMode,
    // Only used if the app requests focus itself, i.e. when just_audio plays
    // a clip on the night screen: ordinary media playback.
    androidAudioAttributes: const AndroidAudioAttributes(
      contentType: AndroidAudioContentType.speech,
      usage: AndroidAudioUsage.media,
    ),
    androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
  );

  /// Configures (and on iOS activates) the session for a night.
  static Future<AudioSession> begin() async {
    final session = await AudioSession.instance;
    await session.configure(_configuration);
    if (Platform.isIOS) await session.setActive(true);
    return session;
  }

  /// On iOS, activates the session again. An interruption (a phone call,
  /// Siri, an alarm) deactivates it, and since the app manages the session
  /// itself, nothing else turns it back on: the microphone would stay
  /// silent for the rest of the night. Call before reopening the microphone.
  static Future<void> reactivate(AudioSession session) async {
    if (Platform.isIOS) await session.setActive(true);
  }

  /// Releases the session after a night; on iOS other apps are told they
  /// may resume.
  static Future<void> end(AudioSession session) async {
    if (!Platform.isIOS) return;
    await session.setActive(false,
        avAudioSessionSetActiveOptions:
            AVAudioSessionSetActiveOptions.notifyOthersOnDeactivation);
  }
}
