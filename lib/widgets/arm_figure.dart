import 'dart:math';

import 'package:flutter/material.dart';

/// A side view of the arm doing a curl: the upper arm hangs from the
/// shoulder and the forearm turns about the elbow by [angleDeg] from hanging
/// (0 straight down, 90 level, ~135 at the top). The forearm is coloured by
/// [direction] (+1 lifting, -1 lowering), and the angle is marked at the
/// elbow. With [angleDeg] null the arm is drawn hanging and faded.
class ArmFigure extends StatelessWidget {
  const ArmFigure({super.key, required this.angleDeg, this.direction = 0});

  final double? angleDeg;
  final int direction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final known = angleDeg != null;
    return CustomPaint(
      size: Size.infinite,
      painter: _ArmPainter(
        angleDeg: angleDeg ?? 0,
        known: known,
        body: scheme.onSurfaceVariant.withValues(alpha: known ? 0.55 : 0.25),
        forearm: !known
            ? scheme.onSurfaceVariant.withValues(alpha: 0.25)
            : direction > 0
            ? scheme.primary
            : direction < 0
            ? scheme.tertiary
            : scheme.onSurface,
        arc: scheme.primary.withValues(alpha: 0.35),
        label: scheme.onSurface,
      ),
    );
  }
}

class _ArmPainter extends CustomPainter {
  _ArmPainter({
    required this.angleDeg,
    required this.known,
    required this.body,
    required this.forearm,
    required this.arc,
    required this.label,
  });

  final double angleDeg;
  final bool known;
  final Color body, forearm, arc, label;

  @override
  void paint(Canvas canvas, Size size) {
    // The figure faces right: curling brings the hand forward and up.
    final unit = min(size.width / 1.5, size.height) / 2.2;
    final shoulder = Offset(size.width * 0.32, size.height * 0.12);
    final elbow = shoulder + Offset(0, unit * 1.0);
    final theta = angleDeg.clamp(-10, 175) * pi / 180;
    final hand = elbow + Offset(sin(theta), cos(theta)) * (unit * 0.95);

    final limb = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // Head and torso, for scale.
    canvas.drawCircle(
      shoulder + Offset(-unit * 0.18, -unit * 0.28),
      unit * 0.16,
      Paint()..color = body.withValues(alpha: 0.4),
    );
    canvas.drawLine(
      shoulder + Offset(-unit * 0.2, 0),
      shoulder + Offset(-unit * 0.2, unit * 1.6),
      limb
        ..color = body.withValues(alpha: 0.4)
        ..strokeWidth = unit * 0.22,
    );

    // The angle swept from hanging, at the elbow.
    if (known && angleDeg > 1) {
      final r = unit * 0.38;
      canvas.drawArc(
        Rect.fromCircle(center: elbow, radius: r),
        pi / 2 - theta,
        theta,
        true,
        Paint()..color = arc,
      );
    }

    // Upper arm, then forearm (where the wrist band and its IMU sit).
    canvas.drawLine(
      shoulder,
      elbow,
      limb
        ..color = body
        ..strokeWidth = unit * 0.2,
    );
    canvas.drawLine(
      elbow,
      hand,
      limb
        ..color = forearm
        ..strokeWidth = unit * 0.17,
    );
    canvas.drawCircle(elbow, unit * 0.1, Paint()..color = body);

    final along = Offset(sin(theta), cos(theta));
    final across = Offset(cos(theta), -sin(theta));
    final band = elbow + along * (unit * 0.7);
    canvas.drawLine(
      band - across * (unit * 0.13),
      band + across * (unit * 0.13),
      limb
        ..color = label.withValues(alpha: 0.8)
        ..strokeWidth = unit * 0.08,
    );

    // The dumbbell in the hand: a handle across the forearm, a plate each end.
    final grip = hand + along * (unit * 0.08);
    final plate = Paint()..color = label.withValues(alpha: known ? 0.85 : 0.3);
    canvas.drawLine(
      grip - across * (unit * 0.28),
      grip + across * (unit * 0.28),
      limb
        ..color = label.withValues(alpha: known ? 0.85 : 0.3)
        ..strokeWidth = unit * 0.06,
    );
    for (final end in [-1.0, 1.0]) {
      canvas.drawCircle(grip + across * (unit * 0.3 * end), unit * 0.11, plate);
    }
  }

  @override
  bool shouldRepaint(_ArmPainter old) =>
      old.angleDeg != angleDeg ||
      old.known != known ||
      old.forearm != forearm ||
      old.body != body;
}
