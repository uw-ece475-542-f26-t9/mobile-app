import 'package:flutter/material.dart';

import '../workout/workout_controller.dart';

/// When the wearable's model says stop, covers the whole app (every tab and
/// page) with a popup whose only button is End set.
class StopPopup extends StatelessWidget {
  const StopPopup({super.key, required this.workout, required this.child});

  final WorkoutController workout;

  /// The app underneath.
  final Widget child;

  static const color = Color(0xFFD9452B);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: workout,
      child: child,
      builder: (context, app) {
        final show = workout.active && workout.advice == SetAdvice.stop;
        return Stack(
          children: [
            // While it shows, the app underneath can't be focused or read
            // out, and the barrier takes every tap.
            ExcludeFocus(
              excluding: show,
              child: ExcludeSemantics(excluding: show, child: app!),
            ),
            if (show) ...[
              const ModalBarrier(dismissible: false, color: Colors.black54),
              Center(child: _StopCard(workout: workout)),
            ],
          ],
        );
      },
    );
  }
}

class _StopCard extends StatelessWidget {
  const _StopCard({required this.workout});

  final WorkoutController workout;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final lifts = workout.reps;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.85, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutBack,
      builder: (context, scale, card) =>
          Transform.scale(scale: scale, child: card),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Material(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(28),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: StopPopup.color,
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: const Column(
                    children: [
                      Icon(Icons.front_hand, color: Colors.white, size: 56),
                      SizedBox(height: 8),
                      Text(
                        'Stop now',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Your form is about to break down. Rack the weight, '
                        'then end the set.',
                        textAlign: TextAlign.center,
                        style: text.bodyLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$lifts ${lifts == 1 ? 'lift' : 'lifts'} this set',
                        textAlign: TextAlign.center,
                        style: text.titleSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: workout.endSet,
                        icon: const Icon(Icons.stop_rounded),
                        label: const Text('End set'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(56),
                          backgroundColor: StopPopup.color,
                          foregroundColor: Colors.white,
                          textStyle: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
