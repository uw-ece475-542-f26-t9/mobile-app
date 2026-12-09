import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:uw_ece475_542_t9_app/wearable/protocol.dart';
import 'package:uw_ece475_542_t9_app/widgets/battery_indicator.dart';

void main() {
  const full = BatteryStatus(timestampMs: 0, volts: 4.18, percent: 98);
  const half = BatteryStatus(timestampMs: 0, volts: 3.84, percent: 50);
  const low = BatteryStatus(timestampMs: 0, volts: 3.6, percent: 5, low: true);
  const usb = BatteryStatus(
    timestampMs: 0,
    volts: 4.2,
    percent: 100,
    usb: true,
  );
  const unread = BatteryStatus(timestampMs: 0);

  test('labels and sentences', () {
    expect(batteryLabel(half), '50%');
    expect(batteryLabel(usb), 'USB');
    expect(batteryLabel(unread), '–');
    expect(batteryDescription(half), 'Battery 50%');
    expect(batteryDescription(low), 'Battery low (5%): charge it soon');
    expect(batteryDescription(usb), 'Running on USB power');
    expect(batteryDescription(unread), 'Battery level not read yet');
  });

  test('icons', () {
    expect(batteryIcon(full), Icons.battery_full);
    expect(batteryIcon(half), Icons.battery_3_bar);
    expect(batteryIcon(low), Icons.battery_alert);
    expect(batteryIcon(usb), Icons.battery_charging_full);
    expect(batteryIcon(unread), Icons.battery_unknown);
    expect(
      batteryIcon(const BatteryStatus(timestampMs: 0, percent: 0)),
      Icons.battery_0_bar,
    );
  });

  testWidgets('a low battery shows in the error color', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: BatteryIndicator(battery: low)),
    );
    final context = tester.element(find.byType(BatteryIndicator));
    final error = Theme.of(context).colorScheme.error;
    expect(tester.widget<Text>(find.text('5%')).style?.color, error);
    expect(tester.widget<Icon>(find.byType(Icon)).color, error);
  });
}
