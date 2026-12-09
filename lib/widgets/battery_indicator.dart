import 'package:flutter/material.dart';

import '../wearable/protocol.dart';

/// The wearable's battery as an icon and a short label ("72%", or "USB"
/// when it runs from USB), in the error color when low.
class BatteryIndicator extends StatelessWidget {
  const BatteryIndicator({
    super.key,
    required this.battery,
    this.color,
    this.size = 16,
  });

  final BatteryStatus battery;

  /// Color when the battery isn't low; defaults to the surrounding text's.
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = battery.low ? Theme.of(context).colorScheme.error : color;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(batteryIcon(battery), size: size, color: c),
        const SizedBox(width: 2),
        Text(
          batteryLabel(battery),
          style: TextStyle(color: c, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

IconData batteryIcon(BatteryStatus b) {
  if (b.usb) return Icons.battery_charging_full;
  final p = b.percent;
  if (p == null) return Icons.battery_unknown;
  if (b.low) return Icons.battery_alert;
  if (p >= 95) return Icons.battery_full;
  const bars = [
    Icons.battery_0_bar,
    Icons.battery_1_bar,
    Icons.battery_2_bar,
    Icons.battery_3_bar,
    Icons.battery_4_bar,
    Icons.battery_5_bar,
    Icons.battery_6_bar,
  ];
  return bars[(p * bars.length ~/ 100).clamp(0, bars.length - 1)];
}

/// "72%", "USB", or "–" before the first reading.
String batteryLabel(BatteryStatus b) {
  if (b.usb) return 'USB';
  final p = b.percent;
  return p == null ? '–' : '$p%';
}

/// A sentence for the device pages.
String batteryDescription(BatteryStatus b) {
  if (b.usb) return 'Running on USB power';
  final p = b.percent;
  if (p == null) return 'Battery level not read yet';
  if (b.low) return 'Battery low ($p%): charge it soon';
  return 'Battery $p%';
}
