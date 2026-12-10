import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uw_ece475_542_t9_app/workout/metronome.dart';

class _FakeTicks extends TickPlayer {
  final played = <Beat>[];
  var alarms = 0;

  @override
  Future<void> play(Beat beat) async => played.add(beat);

  @override
  Future<void> playStopAlarm() async => alarms++;

  @override
  Future<void> dispose() async {}
}

void main() {
  test('60 bpm: one tick a second, alternating up and down', () {
    fakeAsync((async) {
      final ticks = _FakeTicks();
      final metronome = Metronome(player: ticks);
      metronome.start();
      expect(ticks.played, [Beat.up]);
      expect(metronome.beat.value, Beat.up);

      async.elapse(const Duration(milliseconds: 999));
      expect(ticks.played, [Beat.up]);
      async.elapse(const Duration(milliseconds: 1));
      expect(ticks.played, [Beat.up, Beat.down]);
      async.elapse(const Duration(seconds: 2));
      expect(ticks.played, [Beat.up, Beat.down, Beat.up, Beat.down]);

      metronome.stop();
      expect(metronome.running, isFalse);
      expect(metronome.beat.value, isNull);
      async.elapse(const Duration(seconds: 5));
      expect(ticks.played, hasLength(4));
    });
  });

  test('a restart begins on the up beat again', () {
    fakeAsync((async) {
      final ticks = _FakeTicks();
      final metronome = Metronome(player: ticks)..start();
      async.elapse(const Duration(seconds: 1));
      metronome
        ..stop()
        ..start();
      expect(ticks.played, [Beat.up, Beat.down, Beat.up]);
      metronome.stop();
    });
  });
}
