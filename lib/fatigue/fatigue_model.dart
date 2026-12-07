import 'dart:math';

import 'rep_features.dart';

/// Reps to stop short of failure: the goal is ending the set 2–3 reps
/// before failure, not at it.
const safetyMarginReps = 2;

/// The model's view of the set after the latest rep.
class FatigueEstimate {
  const FatigueEstimate({
    required this.fatigue,
    required this.repsToFailure,
    required this.source,
  });

  /// 0 = fresh, 1 = at failure.
  final double fatigue;

  /// Predicted reps left before failure (reps in reserve).
  final double repsToFailure;

  /// Which model produced this, shown in the UI.
  final String source;

  /// Reps left before the safe stopping point.
  int get safeRepsLeft => max(0, repsToFailure.floor() - safetyMarginReps);
}

/// Predicts fatigue from the reps so far in a set.
abstract class FatigueModel {
  String get name;

  /// Null until there are enough reps to say anything.
  FatigueEstimate? predict(List<RepFeatures> reps);
}

/// Velocity-loss baseline, used until a trained model is bundled.
///
/// Reps slow down as the muscle tires. This tracks how much slower the
/// latest rep is than the set's first ones and extrapolates the trend to
/// [failureLoss]. The 50% failure point is a rough figure from the
/// velocity-based-training literature, not something we've calibrated.
class VelocityLossModel implements FatigueModel {
  const VelocityLossModel({this.failureLoss = 0.5});

  final double failureLoss;

  @override
  String get name => 'Velocity baseline';

  @override
  FatigueEstimate? predict(List<RepFeatures> reps) {
    if (reps.length < 3) return null;
    final recent = reps.sublist(reps.length - 2);
    final loss = max(
      0.0,
      recent.map((r) => r.velocityLoss).reduce((a, b) => a + b) / 2,
    );

    // Slope of velocity loss per rep, by least squares over the set.
    final n = reps.length;
    final xs = [for (final r in reps) r.repIndex.toDouble()];
    final ys = [for (final r in reps) r.velocityLoss];
    final mx = xs.reduce((a, b) => a + b) / n;
    final my = ys.reduce((a, b) => a + b) / n;
    var num = 0.0, den = 0.0;
    for (var i = 0; i < n; i++) {
      num += (xs[i] - mx) * (ys[i] - my);
      den += (xs[i] - mx) * (xs[i] - mx);
    }
    final slope = den == 0 ? 0.0 : num / den;
    // Not slowing down yet: plenty left, but we can't say how many.
    final toFailure = slope <= 0.005
        ? 20.0
        : ((failureLoss - loss) / slope).clamp(0.0, 20.0);

    return FatigueEstimate(
      fatigue: (loss / failureLoss).clamp(0.0, 1.0),
      repsToFailure: toFailure,
      source: name,
    );
  }
}
