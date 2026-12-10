import 'package:flutter/material.dart';

import '../widgets/battery_indicator.dart';
import '../widgets/charts.dart';
import '../workout/metronome.dart';
import '../workout/workout_controller.dart';
import 'board_set_view.dart';

class WorkoutScreen extends StatelessWidget {
  const WorkoutScreen({
    super.key,
    required this.workout,
    required this.onConnect,
  });

  final WorkoutController workout;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([workout, workout.wearable]),
      builder: (context, _) {
        if (!workout.wearable.isConnected) {
          return _NotConnected(onConnect: onConnect);
        }
        return workout.active
            ? _ActiveSet(workout: workout)
            : _Ready(workout: workout);
      },
    );
  }
}

class _NotConnected extends StatelessWidget {
  const _NotConnected({required this.onConnect});

  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bluetooth_disabled,
              size: 56,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text('No wearable connected', style: text.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Connect your sensor to start tracking a set.',
              textAlign: TextAlign.center,
              style: text.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onConnect,
              icon: const Icon(Icons.bluetooth_searching),
              label: const Text('Connect wearable'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ready extends StatelessWidget {
  const _Ready({required this.workout});

  final WorkoutController workout;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final last = workout.history.firstOrNull;
    final battery = workout.wearable.battery;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SizedBox(height: 16),
        Icon(Icons.fitness_center, size: 56, color: scheme.primary),
        const SizedBox(height: 16),
        Text(
          'Bicep curls',
          textAlign: TextAlign.center,
          style: text.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(
          workout.wearable.countsPerSet
              ? 'Tap Start, then curl. The wearable\'s model learns your '
                    'normal lift from your first 3 lifts, then tells you when '
                    'your form is about to break down.'
              : 'Tap Start, then curl. The wearable counts each rep, and the '
                    'app estimates your fatigue from the third rep on.',
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        if (workout.wearable.exercising != null) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                workout.wearable.exercising! ? Icons.sensors : Icons.bedtime,
                size: 16,
                color: scheme.outline,
              ),
              const SizedBox(width: 6),
              Text(
                workout.wearable.exercising!
                    ? 'Wearable awake'
                    : 'Wearable idle: sensors off until you tap Start',
                style: text.bodySmall,
              ),
            ],
          ),
        ],
        if (battery != null && battery.low) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(batteryIcon(battery), size: 16, color: scheme.error),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '${batteryDescription(battery)}. It turns itself off when '
                  'the battery runs flat.',
                  style: text.bodySmall?.copyWith(color: scheme.error),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 28),
        SizedBox(
          height: 160,
          child: Center(
            child: SizedBox.square(
              dimension: 160,
              child: FilledButton(
                onPressed: workout.startSet,
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  textStyle: text.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Start'),
              ),
            ),
          ),
        ),
        const SizedBox(height: 28),
        if (last != null) ...[
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.history),
              title: Text('Last set: ${last.reps} reps'),
              subtitle: Text(_formatDuration(last.duration)),
            ),
          ),
        ],
      ],
    );
  }
}

class _ActiveSet extends StatelessWidget {
  const _ActiveSet({required this.workout});

  final WorkoutController workout;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final fatigue = workout.fatigue;

    return Column(
      children: [
        _AdviceBanner(
          advice: workout.advice,
          started: fatigue != null || workout.boardModel?.secondsLeft != null,
          fromBoard: workout.adviceFromBoard,
        ),
        _MetronomeStrip(metronome: workout.metronome),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (workout.boardModel != null)
                BoardSetView(workout: workout)
              else
                ..._appEstimate(context),
              // The wearable's model sends the arm's angle (the arm card
              // shows it); older firmware only the raw turning speed.
              if (!workout.hasAngle) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Arm motion', style: text.titleSmall),
                        Text(
                          'How fast your forearm is turning, last '
                          '${WorkoutController.motionWindow} s',
                          style: text.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 90,
                          child: MotionLine(
                            values: workout.motion,
                            range: 250,
                            signed: false,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: FilledButton.icon(
            onPressed: workout.endSet,
            icon: const Icon(Icons.stop_rounded),
            label: const Text('End set'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: scheme.inverseSurface,
              foregroundColor: scheme.onInverseSurface,
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Older firmware without the on-device model: the app's own estimate.
  List<Widget> _appEstimate(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rom = workout.lastRomDeg;
    final fatigue = workout.fatigue;
    return [
      SizedBox(
        height: 230,
        child: FatigueRing(
          fatigue: fatigue?.fatigue,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${workout.reps}',
                style: text.displayLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(workout.reps == 1 ? 'rep' : 'reps', style: text.titleMedium),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          _Stat(
            label: 'Fatigue',
            value: fatigue == null
                ? '–'
                : '${(fatigue.fatigue * 100).round()}%',
          ),
          _Stat(
            label: 'Safe reps left',
            value: fatigue == null ? '–' : '${fatigue.safeRepsLeft}',
          ),
          _Stat(
            label: 'Last rep range',
            value: rom == null ? '–' : '${rom.round()}°',
          ),
          _Stat(label: 'Time', value: _formatDuration(workout.elapsed)),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        fatigue == null
            ? 'Fatigue appears after a few reps. Model: '
                  '${workout.modelName}.'
            : '≈${fatigue.repsToFailure.toStringAsFixed(1)} reps to '
                  'failure · ${fatigue.source}',
        textAlign: TextAlign.center,
        style: text.bodySmall,
      ),
    ];
  }
}

/// The metronome's beat: Up on the high tick, Down on the low one.
class _MetronomeStrip extends StatelessWidget {
  const _MetronomeStrip({required this.metronome});

  final Metronome metronome;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<Beat?>(
      valueListenable: metronome.beat,
      builder: (context, beat, _) {
        Widget half(Beat b, IconData icon, String label) {
          final on = beat == b;
          return Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: on ? scheme.primary : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: on ? scheme.onPrimary : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: text.titleSmall?.copyWith(
                      color: on ? scheme.onPrimary : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              Icon(
                beat == null ? Icons.music_off : Icons.music_note,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text(
                beat == null ? 'Metronome off' : '${metronome.bpm} bpm',
                style: text.labelLarge,
              ),
              const SizedBox(width: 12),
              half(Beat.up, Icons.arrow_upward_rounded, 'Up'),
              const SizedBox(width: 8),
              half(Beat.down, Icons.arrow_downward_rounded, 'Down'),
            ],
          ),
        );
      },
    );
  }
}

class _AdviceBanner extends StatelessWidget {
  const _AdviceBanner({
    required this.advice,
    required this.started,
    required this.fromBoard,
  });

  final SetAdvice advice;

  /// Whether there's an estimate yet.
  final bool started;

  /// Whether the advice is the wearable model's 2-rep / 1-rep warnings.
  final bool fromBoard;

  @override
  Widget build(BuildContext context) {
    final (color, icon, message) = switch (advice) {
      SetAdvice.keepGoing => (
        const Color(0xFF2E9E6A),
        Icons.trending_up,
        started ? 'Looking strong — keep going' : 'Set in progress',
      ),
      SetAdvice.almostDone => (
        const Color(0xFFE0A100),
        Icons.warning_amber_rounded,
        fromBoard ? '2 reps left' : 'Almost there — one more safe rep',
      ),
      SetAdvice.lastRep => (
        const Color(0xFFE8671E),
        Icons.looks_one_rounded,
        'Last rep',
      ),
      SetAdvice.stop => (
        const Color(0xFFD9452B),
        Icons.front_hand,
        'Stop now — rack the weight',
      ),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: double.infinity,
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: text.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(label, textAlign: TextAlign.center, style: text.bodySmall),
        ],
      ),
    );
  }
}

String _formatDuration(Duration d) {
  final m = d.inMinutes;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}
