import 'package:flutter_test/flutter_test.dart';

import 'package:uw_ece475_542_t9_app/fatigue/fatigue_model.dart';
import 'package:uw_ece475_542_t9_app/fatigue/rep_features.dart';
import 'package:uw_ece475_542_t9_app/wearable/protocol.dart';

/// Feeds [extractor] one curl lasting [seconds] that peaks at [peakDps],
/// with EMG at [emgMv], ending in a rep event at [endMs].
RepFeatures _curl(
  RepFeatureExtractor extractor, {
  required int endMs,
  double seconds = 2,
  double peakDps = 200,
  int emgMv = 80,
  double romDeg = 120,
}) {
  final n = (seconds * WearableProtocol.imuRateHz).round();
  final startMs = endMs - (seconds * 1000).round();
  for (var i = 0; i < n; i++) {
    final t = startMs + i * 20;
    // Half a sine: moving the whole time, fastest in the middle.
    final gx = peakDps * (0.2 + 0.8 * (1 - ((i / n) * 2 - 1).abs()));
    extractor.addSample(
      ImuSample(timestampMs: t, ax: 0, ay: 0, az: 1, gx: gx, gy: 0, gz: 0),
    );
    if (i % 5 == 0) {
      extractor.addEmg(
        EmgSnapshot(
          timestampMs: t,
          sampleCount: 200,
          meanMv: 1650,
          rmsMv: emgMv,
          minMv: 1500,
          maxMv: 1800,
        ),
      );
    }
  }
  return extractor.onRep(
    RepUpdate(timestampMs: endMs, reps: 0, romDeg: romDeg),
  )!;
}

/// A set that slows down and needs more EMG every rep.
List<RepFeatures> _tiringSet(int reps) {
  final x = RepFeatureExtractor();
  return [
    for (var i = 0; i < reps; i++)
      _curl(
        x,
        endMs: 10000 + i * 3000,
        peakDps: 200 * (1 - 0.05 * i),
        seconds: 2 + 0.1 * i,
        emgMv: 80 + 5 * i,
        romDeg: 120 - 3.0 * i,
      ),
  ];
}

void main() {
  group('RepFeatureExtractor', () {
    test('first rep is its own baseline', () {
      final r = _curl(RepFeatureExtractor(), endMs: 5000);
      expect(r.repIndex, 1);
      expect(r.velocityLoss, 0);
      expect(r.romRatio, 1);
      expect(r.emgRatio, 1);
      expect(r.peakGyroDps, closeTo(200, 5));
      expect(r.emgRmsMeanMv, 80);
    });

    test('later reps are compared with the start of the set', () {
      final x = RepFeatureExtractor();
      _curl(x, endMs: 3000);
      _curl(x, endMs: 6000);
      final r = _curl(x, endMs: 9000, peakDps: 150, emgMv: 120, romDeg: 90);
      expect(r.repIndex, 3);
      expect(r.velocityLoss, closeTo(0.25, 0.02));
      expect(r.emgRatio, closeTo(1.5, 0.01));
      expect(r.romRatio, closeTo(0.75, 0.01));
      // 1.5x the EMG for 0.75x the speed.
      expect(r.emgPerVelocityRatio, closeTo(2.0, 0.05));
    });

    test('a pause before curling does not count as rep time', () {
      final x = RepFeatureExtractor();
      for (var t = 0; t < 3000; t += 20) {
        x.addSample(
          ImuSample(timestampMs: t, ax: 0, ay: 0, az: 1, gx: 1, gy: 0, gz: 0),
        );
      }
      final r = _curl(x, endMs: 5000);
      expect(r.durationS, closeTo(2, 0.1));
    });
  });

  group('VelocityLossModel', () {
    const model = VelocityLossModel();

    test('needs a few reps first', () {
      expect(model.predict(_tiringSet(2)), isNull);
      expect(model.predict(_tiringSet(3)), isNotNull);
    });

    test('fatigue rises and reps to failure fall as the set slows', () {
      final early = model.predict(_tiringSet(4))!;
      final late = model.predict(_tiringSet(9))!;
      expect(late.fatigue, greaterThan(early.fatigue));
      expect(late.repsToFailure, lessThan(early.repsToFailure));
    });

    test('safe reps left stops short of failure', () {
      const e = FatigueEstimate(fatigue: 0.8, repsToFailure: 3.6, source: '');
      expect(e.safeRepsLeft, 3 - safetyMarginReps);
      const done = FatigueEstimate(fatigue: 1, repsToFailure: 0, source: '');
      expect(done.safeRepsLeft, 0);
    });
  });
}
