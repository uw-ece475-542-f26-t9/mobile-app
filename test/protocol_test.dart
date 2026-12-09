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

  test('a model v1 rep packet with the stop flag', () {
    final u = RepUpdate.fromPacket([
      1, 0, 0, 0, ...u16(11), ...u16(900), ...u16(0), 0xFF, 1 | 2 | 8, //
    ])!;
    expect(u.stop, isTrue);
    expect(u.warn2 && u.warn1, isTrue);
  });

  test('IMU packets: the model\'s forearm angle when sent', () {
    final base = [1, 0, 0, 0, ...List.filled(12, 0)];
    final old = ImuSample.fromPacket(base)!;
    expect(old.angleDeg, isNull);
    expect(old.direction, 0);

    final lifting = ImuSample.fromPacket([...base, ...u16(845), 1])!;
    expect(lifting.angleDeg, closeTo(84.5, 1e-9));
    expect(lifting.direction, 1);

    final lowering = ImuSample.fromPacket([
      ...base,
      ...u16(-25 & 0xFFFF),
      0xFF,
    ])!;
    expect(lowering.angleDeg, closeTo(-2.5, 1e-9));
    expect(lowering.direction, -1);

    final unknown = ImuSample.fromPacket([...base, ...u16(0x8000), 0])!;
    expect(unknown.angleDeg, isNull);
  });

  test('a short packet is rejected', () {
    expect(RepUpdate.fromPacket([1, 2, 3]), isNull);
    expect(BatteryStatus.fromPacket([1, 0, 0, 0, ...u16(3950), 70]), isNull);
  });

  test('a battery packet', () {
    final b = BatteryStatus.fromPacket([
      0x10,
      0x27,
      0,
      0,
      ...u16(3954),
      71,
      0,
    ])!;
    expect(b.timestampMs, 10000);
    expect(b.volts, closeTo(3.954, 1e-9));
    expect(b.percent, 71);
    expect(b.low || b.usb || b.turningOff, isFalse);
  });

  test('a battery packet before the first reading', () {
    final b = BatteryStatus.fromPacket([0, 0, 0, 0, ...u16(0), 0xFF, 0])!;
    expect(b.volts, isNull);
    expect(b.percent, isNull);
  });

  test('battery flags: low, on USB, turning off', () {
    final low = BatteryStatus.fromPacket([1, 0, 0, 0, ...u16(3290), 0, 1 | 4])!;
    expect(low.percent, 0);
    expect(low.low, isTrue);
    expect(low.turningOff, isTrue);
    expect(low.usb, isFalse);

    final usb = BatteryStatus.fromPacket([1, 0, 0, 0, ...u16(4180), 99, 2])!;
    expect(usb.usb, isTrue);
    expect(usb.low || usb.turningOff, isFalse);
  });
}
