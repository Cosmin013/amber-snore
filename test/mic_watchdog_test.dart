import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/services/mic_watchdog.dart';

void main() {
  const rate = 16000;
  late Duration now;
  late List<String> events;
  late MicWatchdog dog;

  setUp(() {
    now = Duration.zero;
    events = [];
    dog = MicWatchdog(
      sampleRate: rate,
      clock: () => now,
      onStall: (quiet) => events.add('stall ${quiet.inSeconds}'),
      onSilenced: () => events.add('silenced'),
      onUnsilenced: () => events.add('back'),
    );
  });

  /// [seconds] of audio in 100 ms chunks, ticking once a second.
  void feed(double seconds, {bool zeros = false}) {
    for (var i = 0; i < seconds * 10; i++) {
      now += const Duration(milliseconds: 100);
      dog.onSamples(zeros ? Int16List(rate ~/ 10) : _noise(rate ~/ 10));
      if (i % 10 == 9) dog.tick();
    }
  }

  void wait(int seconds) {
    for (var i = 0; i < seconds; i++) {
      now += const Duration(seconds: 1);
      dog.tick();
    }
  }

  test('steady audio, even very quiet, raises nothing', () {
    feed(60);
    expect(events, isEmpty);
  });

  test('a stall is reported after 5 s, then retried with backoff', () {
    feed(3);
    wait(4);
    expect(events, isEmpty);
    wait(1);
    expect(events, ['stall 5']);
    // The restart didn't help: next tries after 10 s, then 20 s.
    wait(10);
    wait(20);
    expect(events, ['stall 5', 'stall 10', 'stall 20']);
    // Audio is back: the wait starts from 5 s again.
    feed(2);
    wait(5);
    expect(events.last, 'stall 5');
  });

  test('the backoff stops growing at one minute', () {
    wait(5 + 10 + 20 + 40 + 60 + 60);
    expect(events, [
      'stall 5',
      'stall 10',
      'stall 20',
      'stall 40',
      'stall 60',
      'stall 60'
    ]);
  });

  test('reopening the microphone restarts the stall count', () {
    wait(4);
    dog.reset();
    wait(4);
    expect(events, isEmpty);
  });

  test('2 s of exact zeros is a silenced microphone, until real audio', () {
    feed(5);
    feed(1.5, zeros: true);
    expect(events, isEmpty);
    feed(1, zeros: true);
    expect(events, ['silenced']);
    feed(10, zeros: true);
    expect(events, ['silenced'], reason: 'reported once');
    expect(dog.silenced, isTrue);
    feed(0.1);
    expect(events, ['silenced', 'back']);
    expect(dog.silenced, isFalse);
  });

  test('short runs of zeros are not silence', () {
    for (var i = 0; i < 20; i++) {
      feed(1.5, zeros: true);
      feed(0.2);
    }
    expect(events, isEmpty);
  });
}

/// Faint noise, the way a real microphone sounds in a quiet room.
Int16List _noise(int n) =>
    Int16List.fromList([for (var i = 0; i < n; i++) (i * 7919) % 5 - 2 | 1]);
