import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../fatigue/fatigue_model.dart';
import '../fatigue/rep_features.dart';
import '../wearable/protocol.dart';
import '../wearable/wearable_controller.dart';
import 'history_store.dart';
import 'metronome.dart';

/// How close the lifter is to the safe end of the set. With the wearable's
/// model: its 2-rep warning, its 1-rep warning, then stop on the lift after
/// that (the same steps the wearable buzzes for).
enum SetAdvice { keepGoing, almostDone, lastRep, stop }

/// The forearm as the wearable's model sees it right now.
class ArmPose {
  const ArmPose(this.angleDeg, this.direction);

  /// From hanging: 0 hanging straight, ~135 at the top of a curl.
  final double angleDeg;

  /// +1 lifting, -1 lowering, 0 neither.
  final int direction;
}

/// One lift as the wearable's on-device model (model v1) reported it.
class BoardLift {
  BoardLift(this.number);

  /// Lift number in the set, from 1.
  final int number;

  /// The model's measurements of the lift.
  LiftUpdate? measures;

  /// The model's seconds to the stop point after this lift; null for the
  /// first 3 lifts.
  double? secondsLeft;
  bool warn2 = false, warn1 = false;
}

/// Runs a set: starts and stops the wearable, follows its on-device model
/// (or, with older firmware, estimates fatigue in the app), and keeps the
/// history.
class WorkoutController extends ChangeNotifier {
  WorkoutController(
    this.wearable, {
    HistoryStore? store,
    FatigueModel? model,
    Metronome? metronome,
  }) : _store = store ?? HistoryStore(),
       _model = model ?? const VelocityLossModel(),
       metronome = metronome ?? Metronome() {
    _subs
      ..add(wearable.samples.listen(_onSample))
      ..add(wearable.emg.listen(_onEmg))
      ..add(wearable.reps.listen(_onReps))
      ..add(wearable.lifts.listen(_onLift));
    wearable.addListener(_onWearableChanged);
    this.metronome.preload();
    _loadHistory();
  }

  /// Seconds of arm motion (and arm angle) kept for the live charts.
  static const motionWindow = 4;

  /// The forearm's angle from the wearable's model, every IMU sample (null
  /// until the model has found the arm hanging). Its own notifier, so the
  /// arm animation redraws at the full 50 Hz without the rest of the screen.
  final ValueNotifier<ArmPose?> arm = ValueNotifier(null);

  final WearableController wearable;

  /// Keeps the set's tempo (up on the lift, down on the lowering) from Start
  /// until the stop warning.
  final Metronome metronome;
  final HistoryStore _store;
  final _subs = <StreamSubscription<dynamic>>[];

  final FatigueModel _model;
  bool _active = false;
  DateTime? _startedAt;
  Timer? _clock;
  int _repsAtStart = 0;
  int _reps = 0;
  double? _lastRomDeg;
  List<WorkoutSet> _history = const [];
  final List<double> _motion = [];
  final List<double> _angles = [];
  bool _hasAngle = false;
  int _sinceRedraw = 0;

  RepFeatureExtractor _extractor = RepFeatureExtractor();
  FatigueEstimate? _fatigue;
  double? _peakFatigue;
  RepUpdate? _board;
  final Map<int, BoardLift> _boardLifts = {};

  bool get active => _active;
  int get reps => _reps;
  Duration get elapsed => _startedAt == null
      ? Duration.zero
      : DateTime.now().difference(_startedAt!);

  /// How far the forearm swung on the set's latest rep, in degrees.
  double? get lastRomDeg => _lastRomDeg;

  /// How fast the forearm is turning (deg/s), oldest first.
  List<double> get motion => _motion;

  /// The model's forearm angle (deg from hanging), oldest first.
  List<double> get angles => _angles;

  /// Whether the wearable sends the model's forearm angle.
  bool get hasAngle => _hasAngle;

  /// Newest first.
  List<WorkoutSet> get history => _history;

  /// The model's latest estimate, or null early in the set.
  FatigueEstimate? get fatigue => _fatigue;
  String get modelName => _model.name;

  /// Features of each rep so far in the set.
  List<RepFeatures> get repFeatures => _extractor.reps;

  /// The wearable's on-device model (model v1) as of its latest lift this
  /// set, or null if its firmware has no model or nothing has come yet.
  RepUpdate? get boardModel => _board;

  /// Whether the advice comes from the wearable's model rather than the
  /// app's own estimate.
  bool get adviceFromBoard => _board != null;

  /// The wearable model's lifts this set, oldest first.
  List<BoardLift> get boardLifts =>
      _boardLifts.values.toList()..sort((a, b) => a.number - b.number);

  /// The model's measurements of the latest lift.
  LiftUpdate? get latestLift => boardLifts.lastOrNull?.measures;

  SetAdvice get advice {
    final board = _board;
    if (board != null) {
      if (board.stop) return SetAdvice.stop;
      if (board.warn1) return SetAdvice.lastRep;
      if (board.warn2) return SetAdvice.almostDone;
      return SetAdvice.keepGoing;
    }
    final f = _fatigue;
    if (f == null || f.safeRepsLeft > 1) return SetAdvice.keepGoing;
    if (f.safeRepsLeft > 0) return SetAdvice.almostDone;
    return SetAdvice.stop;
  }

  void startSet() {
    if (_active || !wearable.isConnected) return;
    _active = true;
    _startedAt = DateTime.now();
    // A wearable that takes start commands begins its own set from zero;
    // older firmware counts reps since it booted, so this set's reps are
    // the ones after this count.
    _repsAtStart = wearable.countsPerSet
        ? 0
        : (wearable.lastRepUpdate?.reps ?? 0);
    _board = null;
    _boardLifts.clear();
    _reps = 0;
    _lastRomDeg = null;
    _motion.clear();
    _angles.clear();
    _hasAngle = false;
    arm.value = null;
    _extractor = RepFeatureExtractor();
    _fatigue = null;
    _peakFatigue = null;
    wearable.setActive(true);
    metronome.start();
    _clock = Timer.periodic(
      const Duration(seconds: 1),
      (_) => notifyListeners(),
    );
    notifyListeners();
  }

  Future<void> endSet() async {
    if (!_active) return;
    final set = WorkoutSet(
      startedAt: _startedAt!,
      duration: elapsed,
      reps: _reps,
      peakFatigue: _peakFatigue,
    );
    _stop();
    if (set.reps > 0) {
      _history = [set, ..._history];
      await _store.save(_history);
    }
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _history = const [];
    await _store.save(_history);
    notifyListeners();
  }

  void _stop() {
    _active = false;
    _startedAt = null;
    _clock?.cancel();
    _clock = null;
    metronome.stop();
    wearable.setActive(false);
  }

  void _onSample(ImuSample s) {
    if (!_active) return;
    _extractor.addSample(s);
    _motion.add(sqrt(s.gx * s.gx + s.gy * s.gy + s.gz * s.gz));
    const maxPoints = motionWindow * WearableProtocol.imuRateHz;
    if (_motion.length > maxPoints) _motion.removeAt(0);
    final angle = s.angleDeg;
    if (angle != null) {
      _hasAngle = true;
      _angles.add(angle);
      if (_angles.length > maxPoints) _angles.removeAt(0);
      arm.value = ArmPose(angle, s.direction);
    }
    // Redraw at ~10 fps rather than on every 50 Hz packet.
    if (++_sinceRedraw >= 5) {
      _sinceRedraw = 0;
      notifyListeners();
    }
  }

  void _onEmg(EmgSnapshot e) {
    if (!_active) return;
    _extractor.addEmg(e);
  }

  void _onReps(RepUpdate update) {
    if (!_active) return;
    final before = advice;
    if (update.hasModel) {
      _board = update;
      if (update.reps > 0) {
        _boardLifts.putIfAbsent(update.reps, () => BoardLift(update.reps))
          ..secondsLeft = update.secondsLeft
          ..warn2 = update.warn2
          ..warn1 = update.warn1;
      }
    }
    final reps = max(0, update.reps - _repsAtStart);
    _lastRomDeg = update.romDeg;
    // One feature row per new rep; the wearable may repeat a count we
    // already have (e.g. the read on connect).
    if (reps > _reps) {
      _reps = reps;
      if (_extractor.onRep(update) != null) {
        _fatigue = _model.predict(_extractor.reps);
        if (_fatigue != null) {
          _peakFatigue = max(_peakFatigue ?? 0, _fatigue!.fatigue);
        }
      }
    }
    if (advice != before && advice != SetAdvice.keepGoing) {
      HapticFeedback.heavyImpact();
    }
    // The stop warning (rack the weight) ends the tempo with an alarm.
    if (advice == SetAdvice.stop && before != SetAdvice.stop) {
      metronome.stopWithAlarm();
    }
    notifyListeners();
  }

  void _onLift(LiftUpdate lift) {
    if (!_active || lift.lift == 0) return;
    _boardLifts.putIfAbsent(lift.lift, () => BoardLift(lift.lift)).measures =
        lift;
    notifyListeners();
  }

  void _onWearableChanged() {
    // Losing the wearable mid-set ends the set so the reps aren't lost.
    if (_active && !wearable.isConnected) endSet();
  }

  Future<void> _loadHistory() async {
    _history = await _store.load();
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    wearable.removeListener(_onWearableChanged);
    _clock?.cancel();
    metronome.dispose();
    arm.dispose();
    super.dispose();
  }
}
