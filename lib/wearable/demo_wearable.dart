import 'dart:async';
import 'dart:math';

import 'protocol.dart';

/// A simulated wearable so the app can be designed and demoed without the
/// ESP32. It idles until a set starts, then streams bicep-curl motion that
/// slows down and shortens as simulated fatigue builds, EMG snapshots that
/// rise with each curl, and lift and rep updates shaped like the on-device
/// model's (model v1), and a battery that runs down slowly. Every number is
/// made up to look plausible; none of it comes from the real model.
class DemoWearable {
  static const _failureReps = 12;
  static const _baselineLifts = 3;
  static const _warnSeconds = 5.5;
  static const _batteryStartPercent = 76;

  final _samples = StreamController<ImuSample>.broadcast();
  final _emg = StreamController<EmgSnapshot>.broadcast();
  final _reps = StreamController<RepUpdate>.broadcast();
  final _lifts = StreamController<LiftUpdate>.broadcast();
  final _battery = StreamController<BatteryStatus>.broadcast();
  final _random = Random();

  Timer? _timer;
  int _clockMs = 0;
  bool _active = false;
  double _phase = 0; // completed curl cycles, fractional
  int _repsThisSet = 0;
  double _basePeak = 0, _baseTop = 0;
  int _lowLifts = 0; // lifts in a row at or under _warnSeconds
  bool _warn2 = false, _warn1 = false, _stop = false;
  double _angle = 0; // forearm angle from hanging, like the model's

  Stream<ImuSample> get samples => _samples.stream;
  Stream<EmgSnapshot> get emg => _emg.stream;
  Stream<RepUpdate> get reps => _reps.stream;
  Stream<LiftUpdate> get lifts => _lifts.stream;
  Stream<BatteryStatus> get battery => _battery.stream;

  void start() {
    if (_timer == null) _sendBattery();
    _timer ??= Timer.periodic(
      const Duration(milliseconds: 1000 ~/ WearableProtocol.imuRateHz),
      (_) => _tick(),
    );
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _active = false;
  }

  void setActive(bool active) {
    _active = active;
    _phase = 0;
    _repsThisSet = 0;
    _basePeak = _baseTop = 0;
    _lowLifts = 0;
    _warn2 = _warn1 = _stop = false;
    _angle = 0;
    if (active) {
      _reps.add(
        RepUpdate(
          timestampMs: _clockMs,
          reps: 0,
          romDeg: 0,
          calibrated: true,
          hasModel: true,
        ),
      );
    }
  }

  void _tick() {
    const dt = 1 / WearableProtocol.imuRateHz;
    _clockMs += 1000 ~/ WearableProtocol.imuRateHz;
    double noise(double scale) => (_random.nextDouble() - 0.5) * scale;

    var gx = noise(4.0), gy = noise(4.0), gz = noise(4.0);
    var ax = noise(0.02), ay = noise(0.02), az = 1.0 + noise(0.02);
    var effort = 0.0; // biceps activation, 0 = relaxed
    var direction = 0;

    if (_active) {
      final progress = min(_phase / _failureReps, 1.0);
      // Reps get slower and shorter as fatigue builds.
      final periodS = 2.2 + 1.8 * progress * progress;
      final romDeg = 130 - 50 * progress;
      _phase += dt / periodS;
      final angle = 2 * pi * _phase;
      // The elbow angle goes 0 -> romDeg -> 0 each cycle; gx is its rate.
      gx = romDeg * pi / periodS * sin(angle) + noise(8);
      _angle = romDeg * (1 - cos(angle)) / 2;
      direction = gx > 20
          ? 1
          : gx < -20
          ? -1
          : 0;
      gy += 15 * progress * sin(angle * 2); // late-set wobble
      ax += 0.4 * sin(angle);
      ay += 0.3 * cos(angle);
      // Holding the weight takes some effort, lifting it the most, and a
      // tiring muscle recruits more fibres for the same curl.
      effort = (0.45 + 0.35 * sin(angle)) * (1 + 0.5 * progress);

      // Like the firmware, count each curl part way down (~3/4 cycle).
      if ((_phase + 0.25).floor() > _repsThisSet) {
        _repsThisSet++;
        _sendLift(progress, periodS, romDeg, noise);
      }
    }

    // Like the wearable: a battery reading every 5 s, only while idle.
    if (!_active && _clockMs % 5000 == 0) _sendBattery();

    if (_clockMs % (1000 ~/ WearableProtocol.emgSnapshotHz) == 0) {
      // Made-up levels, not measured ones: a few mV of noise at rest, ~100+
      // mV RMS when working, on a DC level near the middle of the ADC range.
      final mean = 1650 + noise(6);
      final rms = 4 + 140 * effort * (1 + noise(0.2));
      final peak = rms * (3 + noise(0.6));
      _emg.add(
        EmgSnapshot(
          timestampMs: _clockMs,
          sampleCount: 200,
          meanMv: mean.round(),
          rmsMv: rms.round(),
          minMv: (mean - peak).round(),
          maxMv: (mean + peak).round(),
        ),
      );
    }

    _samples.add(
      ImuSample(
        timestampMs: _clockMs,
        ax: ax,
        ay: ay,
        az: az,
        gx: gx,
        gy: gy,
        gz: gz,
        angleDeg: _angle,
        direction: direction,
      ),
    );
  }

  /// A lift as the model would report it: measurements, then the
  /// prediction (none for the first 3 lifts), with the firmware's warning
  /// rules (2-rep: first time at or under 5.5 s; 1-rep: two in a row).
  void _sendLift(
    double progress,
    double periodS,
    double romDeg,
    double Function(double) noise,
  ) {
    final lift = _repsThisSet;
    final baseline = lift <= _baselineLifts;
    final peak = romDeg * pi / periodS * (1 + noise(0.06));
    final top = romDeg + noise(4);
    if (baseline) {
      _basePeak += peak / _baselineLifts;
      _baseTop += top / _baselineLifts;
    }
    _lifts.add(
      LiftUpdate(
        lift: lift,
        baseline: baseline,
        emgOk: true,
        emgDead: false,
        hangFound: true,
        topDeg: top,
        peakDps: peak,
        rmsMv: 60 * (1 + 0.5 * progress) * (1 + noise(0.15)),
        mdfRatio: baseline ? null : 1 - 0.15 * progress + noise(0.04),
        loudRatio: baseline ? null : 1 + 0.4 * progress + noise(0.08),
        speedLoss: baseline ? null : 1 - peak / _basePeak,
        topChangeDeg: baseline ? null : top - _baseTop,
        tremorRatio: baseline ? null : 1 + 1.5 * progress + noise(0.2),
      ),
    );

    double? left;
    if (!baseline) {
      // Like the wearable's cues: stop is the lift after the 1-rep warning.
      _stop = _stop || _warn1;
      left = max(0.0, (_failureReps - lift) * periodS + noise(2));
      _lowLifts = left <= _warnSeconds ? _lowLifts + 1 : 0;
      _warn2 = _warn2 || _lowLifts >= 1;
      _warn1 = _warn1 || _lowLifts >= 2;
    }
    _reps.add(
      RepUpdate(
        timestampMs: _clockMs,
        reps: lift,
        romDeg: top,
        secondsLeft: left,
        warn2: _warn2,
        warn1: _warn1,
        stop: _stop,
        calibrated: true,
        hasModel: true,
      ),
    );
  }

  /// Starts at [_batteryStartPercent] and loses 1 % a minute.
  void _sendBattery() {
    final percent = max(0, _batteryStartPercent - _clockMs ~/ 60000);
    _battery.add(
      BatteryStatus(
        timestampMs: _clockMs,
        volts: 3.3 + 0.009 * percent,
        percent: percent,
        low: percent <= 10,
      ),
    );
  }

  void dispose() {
    stop();
    _samples.close();
    _emg.close();
    _reps.close();
    _lifts.close();
    _battery.close();
  }
}
