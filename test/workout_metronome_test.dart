import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uw_ece475_542_t9_app/wearable/wearable_controller.dart';
import 'package:uw_ece475_542_t9_app/workout/metronome.dart';
import 'package:uw_ece475_542_t9_app/workout/workout_controller.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('the metronome runs from Start until the stop warning, then the alarm plays', () {
    fakeAsync((async) {
      final ticks = _FakeTicks();
      final wearable = WearableController()..connectDemo();
      final workout = WorkoutController(
        wearable,
        metronome: Metronome(player: ticks),
      );
      async.flushMicrotasks();

      workout.startSet();
      expect(workout.metronome.running, isTrue);
      expect(ticks.played.first, Beat.up);

      // The demo wearable tires and sends its stop flag within a few
      // minutes; the metronome keeps going through the 2-rep and 1-rep
      // warnings and stops only then.
      var sawLastRep = false;
      for (var s = 0; s < 600 && workout.advice != SetAdvice.stop; s++) {
        async.elapse(const Duration(seconds: 1));
        if (workout.advice == SetAdvice.lastRep) {
          sawLastRep = true;
          expect(workout.metronome.running, isTrue);
          expect(ticks.alarms, 0);
        }
      }
      expect(sawLastRep, isTrue);
      expect(workout.advice, SetAdvice.stop);
      expect(workout.metronome.running, isFalse);
      expect(workout.metronome.beat.value, isNull);
      expect(ticks.alarms, 1);
      expect(ticks.played.length, greaterThan(4));

      // Still in the set, but no more ticks.
      final count = ticks.played.length;
      async.elapse(const Duration(seconds: 5));
      expect(ticks.played, hasLength(count));
      expect(ticks.alarms, 1, reason: 'the alarm plays once, not every lift');

      workout.endSet();
      async.flushMicrotasks();
      workout.dispose();
      wearable.disconnect();
      async.flushMicrotasks();
    });
  });
}
