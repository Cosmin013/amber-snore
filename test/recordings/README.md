# Test recordings

Put real night recordings here (WAV, M4A, MP3, anything ffmpeg can read), then run:

    flutter test test/recordings_test.dart

The report shows, for each sensitivity, how many snores the app would count and
why the rest were missed (too quiet, not low-pitched, tail of the last sound,
YAMNet score too low, …).

Most useful: several minutes from a phone on the nightstand, as the app would
hear it, ideally with some quiet before the snoring starts. Clips of other
night sounds (fan, talking, traffic) help check nothing else gets counted.

Audio files in this folder are git-ignored, since they are private recordings.
