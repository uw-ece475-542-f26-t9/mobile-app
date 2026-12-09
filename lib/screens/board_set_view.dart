import 'package:flutter/material.dart';

import '../wearable/protocol.dart';
import '../widgets/arm_figure.dart';
import '../widgets/charts.dart';
import '../workout/workout_controller.dart';

/// A set as the wearable's on-device model (model v1) sees it: the
/// prediction up top, then the latest lift's form and muscle signal, then
/// every lift so far. Everything here comes from the model's own output.
class BoardSetView extends StatelessWidget {
  const BoardSetView({super.key, required this.workout});

  final WorkoutController workout;

  @override
  Widget build(BuildContext context) {
    final board = workout.boardModel!;
    final lift = workout.latestLift;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PredictionCard(board: board, lift: lift),
        const SizedBox(height: 12),
        _ArmCard(workout: workout),
        const SizedBox(height: 12),
        _FormCard(lift: lift),
        const SizedBox(height: 12),
        _MuscleCard(lift: lift),
        const SizedBox(height: 12),
        _LiftTable(lifts: workout.boardLifts),
      ],
    );
  }
}

const _amber = Color(0xFFE0A100);
const _orange = Color(0xFFE8671E);
const _red = Color(0xFFD9452B);
const _green = Color(0xFF2E9E6A);

/// Lifts so far and the model's seconds to the stop point.
class _PredictionCard extends StatelessWidget {
  const _PredictionCard({required this.board, required this.lift});

  final RepUpdate board;
  final LiftUpdate? lift;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final left = board.secondsLeft;
    final big = text.displayMedium?.copyWith(
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final leftColor = board.stop
        ? _red
        : board.warn1
        ? _orange
        : board.warn2
        ? _amber
        : scheme.onSurface;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _Headline(
                      label: 'LIFTS',
                      child: Text('${board.reps}', style: big),
                    ),
                  ),
                  VerticalDivider(color: scheme.outlineVariant, width: 32),
                  Expanded(
                    child: _Headline(
                      label: 'FORM BREAKS DOWN IN',
                      child: left == null
                          ? Text(
                              'Learning',
                              style: text.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          : Text(
                              '${left.round()} s',
                              style: big?.copyWith(color: leftColor),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            if (left == null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (board.reps / 3).clamp(0, 1),
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'The model learns your normal lift from your first 3 lifts '
                '(${board.reps.clamp(0, 3)} of 3)',
                style: text.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (board.stop)
                  const _Pill(color: _red, label: 'Stop')
                else if (board.warn1)
                  const _Pill(color: _orange, label: '1 rep left')
                else if (board.warn2)
                  const _Pill(color: _amber, label: '2 reps left'),
                board.calibrated
                    ? const _Pill(color: _green, label: 'Calibrated')
                    : const _Pill(color: _amber, label: 'Not calibrated'),
                if (lift != null && !lift!.hangFound)
                  const _Pill(
                    color: _amber,
                    label: 'Let your arm hang straight',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(label, style: text.labelSmall?.copyWith(letterSpacing: 0.8)),
        const SizedBox(height: 4),
        FittedBox(fit: BoxFit.scaleDown, child: child),
      ],
    );
  }
}

/// The arm as the model sees it, live: an animated figure at the model's
/// forearm angle, the angle itself, and its last few seconds as a waveform.
class _ArmCard extends StatelessWidget {
  const _ArmCard({required this.workout});

  final WorkoutController workout;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your arm', style: text.titleSmall),
            Text("Live, from the model's forearm angle", style: text.bodySmall),
            SizedBox(
              height: 170,
              child: ValueListenableBuilder<ArmPose?>(
                valueListenable: workout.arm,
                builder: (context, pose, _) => Row(
                  children: [
                    Expanded(
                      flex: 5,
                      child: ArmFigure(
                        angleDeg: pose?.angleDeg,
                        direction: pose?.direction ?? 0,
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (pose == null)
                            Text(
                              'Let your arm hang straight for a moment',
                              style: text.bodyMedium,
                            )
                          else ...[
                            Text(
                              '${pose.angleDeg.round()}°',
                              style: text.displaySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              switch (pose.direction) {
                                1 => 'Lifting',
                                -1 => 'Lowering',
                                _ => 'Holding',
                              },
                              style: text.titleSmall?.copyWith(
                                color: pose.direction > 0
                                    ? scheme.primary
                                    : pose.direction < 0
                                    ? scheme.tertiary
                                    : null,
                              ),
                            ),
                            Text('from hanging', style: text.bodySmall),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 64,
              child: MotionLine(
                values: workout.angles,
                range: 150,
                signed: false,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  '${WorkoutController.motionWindow} s ago',
                  style: text.labelSmall,
                ),
                const Spacer(),
                Text('now', style: text.labelSmall),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The latest lift's speed, curl height and tremor vs the first 3 lifts.
class _FormCard extends StatelessWidget {
  const _FormCard({required this.lift});

  final LiftUpdate? lift;

  @override
  Widget build(BuildContext context) {
    final l = lift;
    return _Section(
      title: 'Your form',
      subtitle: l == null || l.baseline
          ? 'Compared with your first 3 lifts, from lift 4'
          : 'Lift ${l.lift} compared with your first 3',
      rows: [
        _Metric(
          icon: Icons.speed,
          label: 'Speed',
          value: _speed(l?.speedLoss),
          raw: _number(l?.peakDps, '°/s peak'),
        ),
        _Metric(
          icon: Icons.height,
          label: 'Curl height',
          value: _signedDeg(l?.topChangeDeg),
          raw: _number(l?.topDeg, '° from hanging'),
        ),
        _Metric(
          icon: Icons.vibration,
          label: 'Shakiness',
          value: _ratio(l?.tremorRatio),
        ),
      ],
    );
  }
}

/// The latest lift's EMG: whether it's usable, its pitch and loudness.
class _MuscleCard extends StatelessWidget {
  const _MuscleCard({required this.lift});

  final LiftUpdate? lift;

  @override
  Widget build(BuildContext context) {
    final l = lift;
    final (color, status) = switch (l) {
      null => (Colors.grey, 'Waiting for the first lift'),
      LiftUpdate(emgDead: true) => (_red, 'Signal lost: check the electrodes'),
      LiftUpdate(emgOk: false, baseline: false) => (
        _amber,
        'Not usable on this lift',
      ),
      _ => (_green, 'Electrodes OK'),
    };
    return _Section(
      title: 'Muscle signal (EMG)',
      subtitle: l == null || l.baseline
          ? 'Compared with your first 3 lifts, from lift 4'
          : 'Lift ${l.lift} compared with your first 3',
      header: _Pill(color: color, label: status),
      rows: [
        _Metric(
          icon: Icons.graphic_eq,
          label: 'Pitch (median frequency)',
          value: _ratio(l?.mdfRatio),
        ),
        _Metric(
          icon: Icons.bolt,
          label: 'Effort (loudness)',
          value: _ratio(l?.loudRatio),
        ),
        _Metric(
          icon: Icons.show_chart,
          label: 'Signal level',
          value: _number(l?.rmsMv, ' mV'),
        ),
      ],
    );
  }
}

/// Every lift so far: the model's estimate and measurements.
class _LiftTable extends StatelessWidget {
  const _LiftTable({required this.lifts});

  final List<BoardLift> lifts;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    const columns = ['Lift', 'Left', 'Speed', 'Height', 'Pitch', 'Effort'];
    TextStyle? cell(BoardLift l) => text.bodySmall?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
      color: l.warn1
          ? _orange
          : l.warn2
          ? _amber
          : null,
      fontWeight: l.warn2 || l.warn1 ? FontWeight.w600 : null,
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text('Lift by lift', style: text.titleSmall),
        subtitle: Text(
          lifts.isEmpty
              ? 'Each lift appears here'
              : '${lifts.length} ${lifts.length == 1 ? 'lift' : 'lifts'}',
          style: text.bodySmall,
        ),
        shape: const Border(),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: DataTable(
              headingRowHeight: 32,
              dataRowMinHeight: 30,
              dataRowMaxHeight: 30,
              horizontalMargin: 0,
              columnSpacing: 18,
              headingTextStyle: text.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              columns: [
                for (final c in columns)
                  DataColumn(label: Text(c), numeric: c != 'Lift'),
              ],
              rows: [
                for (final l in lifts.reversed)
                  DataRow(
                    cells: [
                      for (final v in [
                        '${l.number}',
                        l.secondsLeft == null
                            ? 'base'
                            : '${l.secondsLeft!.round()} s',
                        _speed(l.measures?.speedLoss),
                        _signedDeg(l.measures?.topChangeDeg),
                        _ratio(l.measures?.mdfRatio),
                        _ratio(l.measures?.loudRatio),
                      ])
                        DataCell(Text(v, style: cell(l))),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A titled card of metric rows.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.subtitle,
    required this.rows,
    this.header,
  });

  final String title, subtitle;
  final List<_Metric> rows;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleSmall),
            Text(subtitle, style: text.bodySmall),
            if (header != null) ...[const SizedBox(height: 10), header!],
            const SizedBox(height: 4),
            for (final r in rows) r,
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.raw,
  });

  final IconData icon;
  final String label;

  /// The comparison with the first 3 lifts.
  final String value;

  /// The lift's own value, shown small.
  final String? raw;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.bodyMedium),
                if (raw != null && raw != '–')
                  Text('This lift: $raw', style: text.bodySmall),
              ],
            ),
          ),
          SizedBox(
            width: 92,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: text.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

String _ratio(double? v) => v == null ? '–' : '×${v.toStringAsFixed(2)}';

String _number(double? v, String unit) => v == null ? '–' : '${v.round()}$unit';

String _signedDeg(double? v) {
  if (v == null) return '–';
  final r = v.round();
  return r == 0 ? '0°' : '${r > 0 ? '+' : '−'}${r.abs()}°';
}

/// Speed loss as "x% slower" (or faster).
String _speed(double? loss) {
  if (loss == null) return '–';
  final pct = (loss * 100).round();
  if (pct == 0) return 'same';
  return pct > 0 ? '$pct% slower' : '${-pct}% faster';
}
