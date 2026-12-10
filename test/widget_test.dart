import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:uw_ece475_542_t9_app/main.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('splash → connect → home, demo wearable runs a set', (
    tester,
  ) async {
    await tester.pumpWidget(const FatigueCoachApp());
    expect(find.text('Hercules Fatigue Monitor'), findsOneWidget);

    // Splash plays, then fades to the connect page.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Connect your wearable'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);

    await tester.tap(find.text('No hardware? Try the demo wearable'));
    await tester.pump();
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Battery 76%'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Ready for some curls?'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    // The battery, in the app bar and on the device card.
    expect(find.text('76%'), findsNWidgets(2));

    await tester.tap(find.text('Start a set'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pump();

    // The demo reports like the on-device model: it learns from the first
    // 3 lifts, then estimates the seconds until form breaks down.
    expect(find.text('LIFTS'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('Learning'), findsOneWidget);
    // Demo curls take ~2.2 s each; give it time for 4+ lifts.
    for (var i = 0; i < 110; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('0'), findsNothing);
    expect(find.text('Learning'), findsNothing);
    expect(find.text('FORM BREAKS DOWN IN'), findsOneWidget);
    expect(find.text('Your arm'), findsOneWidget);
    expect(find.text('Your form'), findsOneWidget);
    expect(find.text('Electrodes OK'), findsOneWidget);
    expect(find.textContaining('slower'), findsWidgets);
    await tester.tap(find.text('End set'));
    await tester.pumpAndSettle();

    // The set shows on Home and in History.
    await tester.tap(find.byIcon(Icons.home_outlined));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('See all'), 200);
    expect(find.text('No sets yet'), findsNothing);
    await tester.tap(find.byIcon(Icons.insights));
    await tester.pumpAndSettle();
    expect(find.text('Reps per set'), findsOneWidget);

    // Disconnect from the device page so the demo's timers stop.
    await tester.tap(find.text('Connected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(find.text('Not connected'), findsOneWidget);
  });

  testWidgets('the stop warning shows a popup whose only option is End set', (
    tester,
  ) async {
    await tester.pumpWidget(const FatigueCoachApp());
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No hardware? Try the demo wearable'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start a set'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pump();

    // Curl until the demo's model says stop (a minute or so of lifts).
    final popup = find.text('Stop now');
    for (var i = 0; i < 1500 && popup.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(popup, findsOneWidget);
    expect(find.textContaining('Rack the weight'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300)); // pop-in done

    // Taps outside the popup (another tab, the old End set) do nothing.
    await tester.tap(find.byIcon(Icons.home_outlined), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Workout'), findsWidgets);
    expect(popup, findsOneWidget);

    // Its End set ends the set and closes it.
    await tester.tap(
      find.descendant(
        of: find.ancestor(of: popup, matching: find.byType(Material)).first,
        matching: find.text('End set'),
      ),
    );
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
    expect(find.text('Start'), findsOneWidget);

    await tester.tap(find.text('Connected'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
  });

  testWidgets('skip connecting goes straight to home', (tester) async {
    await tester.pumpWidget(const FatigueCoachApp());
    await tester.tapAt(const Offset(20, 20)); // a tap skips the splash
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip for now'));
    await tester.pumpAndSettle();
    expect(find.text('No wearable'), findsOneWidget);
    expect(find.text('Connect to start'), findsOneWidget);
  });
}
