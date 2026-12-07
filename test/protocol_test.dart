import 'package:uw_ece475_542_t9_app/wearable/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> u16(int v) => [v & 0xFF, (v >> 8) & 0xFF];

void main() {
  test('an 8-byte rep packet from older firmware has no model output', () {
    final u = RepUpdate.fromPacket([1, 0, 0, 0, ...u16(5), ...u16(1234)])!;
    expect(u.reps, 5);
    expect(u.romDeg, closeTo(123.4, 1e-9));
    expect(u.hasModel, isFalse);
    expect(u.secondsLeft, isNull);
    expect(u.warn2 || u.warn1 || u.calibrated, isFalse);
  });

  test('a model v1 rep packet before the first prediction', () {
    final u = RepUpdate.fromPacket([
      1, 0, 0, 0, ...u16(2), ...u16(950), ...u16(0xFFFF), 0xFF, 4, //
    ])!;
    expect(u.hasModel, isTrue);
    expect(u.reps, 2);
    expect(u.secondsLeft, isNull);
    expect(u.calibrated, isTrue);
    expect(u.warn2 || u.warn1, isFalse);
  });

  test('a model v1 rep packet with a prediction and warnings', () {
    final u = RepUpdate.fromPacket([
      1, 0, 0, 0, ...u16(9), ...u16(1010), ...u16(63), 0xFF, 1 | 2, //
    ])!;
    expect(u.secondsLeft, closeTo(6.3, 1e-9));
    expect(u.warn2, isTrue);
    expect(u.warn1, isTrue);
    expect(u.calibrated, isFalse);
  });

  test('a short packet is rejected', () {
    expect(RepUpdate.fromPacket([1, 2, 3]), isNull);
  });
}
