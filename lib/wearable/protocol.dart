import 'dart:typed_data';

/// BLE identifiers advertised by the fatigue sensor firmware
/// (fatigue_sensor.ino in the embedded repo). Keep these in sync with the
/// #defines in the sketch.
class WearableProtocol {
  static const deviceName = 'Hercules Fatigue Monitor';
  static const serviceUuid = '7fc2f476-4996-49df-b915-54e84d61fedb';
  static const imuCharUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';
  static const emgCharUuid = '53e27fb3-6de1-4f27-8303-d663c79b818b';
  static const repCharUuid = '65719722-b91f-43b3-adbc-7c455a80c50c';

  /// Starts and stops an exercise: the wearable idles (sensors off) until
  /// the app writes [controlStart], and idles again on [controlStop]. It
  /// reads and notifies the state as one byte (1 exercising, 0 idle).
  static const controlCharUuid = '6ea4a8f9-f607-48e5-9fee-31dd5c8f10e9';
  static const controlStop = 0;
  static const controlStart = 1;

  /// The on-device model's measurements of each lift ([LiftUpdate]).
  static const liftCharUuid = 'd1cb6c95-991f-4973-8bdf-d257c69b0c1c';
  static const liftPacketLength = 19;

  /// The wearable's battery ([BatteryStatus]).
  static const batteryCharUuid = '45355fed-a1e1-4bd6-b0ea-e630d8626fb2';
  static const batteryPacketLength = 8;
  static const imuRateHz = 50;
  static const imuPacketLength = 16;

  /// IMU packets from model v1 firmware also carry the model's forearm
  /// angle (bytes 16-18).
  static const imuAnglePacketLength = 19;
  static const emgSnapshotHz = 10;
  static const emgPacketLength = 14;
  static const repPacketLength = 8;

  /// Rep packets from firmware with the on-device model (model v1) carry
  /// its output in bytes 8-11.
  static const repModelPacketLength = 12;
}

/// One IMU reading from the forearm sensor.
class ImuSample {
  const ImuSample({
    required this.timestampMs,
    required this.ax,
    required this.ay,
    required this.az,
    required this.gx,
    required this.gy,
    required this.gz,
    this.angleDeg,
    this.direction = 0,
  });

  /// Milliseconds since the ESP32 booted.
  final int timestampMs;

  /// The on-device model's forearm angle from hanging (0 = arm hanging
  /// straight, ~135 = top of a curl), or null until the model has found the
  /// arm hanging, or with firmware that doesn't send it.
  final double? angleDeg;

  /// Which way the model sees the forearm moving: +1 lifting, -1 lowering,
  /// 0 neither.
  final int direction;

  /// Acceleration in g.
  final double ax, ay, az;

  /// Angular velocity in deg/s, with the gyro's bias removed.
  final double gx, gy, gz;

  /// Decodes the 16-byte little-endian packet:
  ///   [0..3]   uint32 timestamp (ms)
  ///   [4..9]   int16  ax, ay, az (milli-g)
  ///   [10..15] int16  gx, gy, gz (0.1 deg/s)
  /// and from model v1 firmware:
  ///   [16..17] int16  forearm angle from hanging (0.1 deg), 0x8000 unknown
  ///   [18]     int8   +1 lifting, -1 lowering, 0 neither
  /// Returns null if the packet is too short.
  static ImuSample? fromPacket(List<int> bytes) {
    if (bytes.length < WearableProtocol.imuPacketLength) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    double milliG(int offset) => data.getInt16(offset, Endian.little) / 1000;
    double deciDeg(int offset) => data.getInt16(offset, Endian.little) / 10;
    final hasAngle = bytes.length >= WearableProtocol.imuAnglePacketLength;
    final angle = hasAngle ? data.getInt16(16, Endian.little) : -0x8000;
    return ImuSample(
      angleDeg: angle == -0x8000 ? null : angle / 10,
      direction: hasAngle ? data.getInt8(18) : 0,
      timestampMs: data.getUint32(0, Endian.little),
      ax: milliG(4),
      ay: milliG(6),
      az: milliG(8),
      gx: deciDeg(10),
      gy: deciDeg(12),
      gz: deciDeg(14),
    );
  }
}

/// A summary of the raw MyoWare EMG signal over one short window. The
/// firmware samples at 2 kHz and sends one of these every 100 ms. Voltages
/// are as measured at the ESP32's ADC pin.
class EmgSnapshot {
  const EmgSnapshot({
    required this.timestampMs,
    required this.sampleCount,
    required this.meanMv,
    required this.rmsMv,
    required this.minMv,
    required this.maxMv,
  });

  /// Milliseconds since the ESP32 booted, at the end of the window.
  final int timestampMs;

  /// Raw samples in the window (about 200).
  final int sampleCount;

  /// DC level the raw signal sits on, in mV.
  final int meanMv;

  /// RMS of the signal around [meanMv], in mV. Rises when the muscle
  /// contracts.
  final int rmsMv;

  /// Lowest and highest raw sample in the window, in mV.
  final int minMv, maxMv;

  /// Decodes the 14-byte little-endian packet:
  ///   [0..3]   uint32 timestamp (ms)
  ///   [4..5]   uint16 sample count
  ///   [6..13]  uint16 mean, rms, min, max (mV)
  /// Returns null if the packet is too short.
  static EmgSnapshot? fromPacket(List<int> bytes) {
    if (bytes.length < WearableProtocol.emgPacketLength) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    int u16(int offset) => data.getUint16(offset, Endian.little);
    return EmgSnapshot(
      timestampMs: data.getUint32(0, Endian.little),
      sampleCount: u16(4),
      meanMv: u16(6),
      rmsMv: u16(8),
      minMv: u16(10),
      maxMv: u16(12),
    );
  }
}

/// The wearable's rep counter and on-device fatigue model. Sent after each
/// lift, and read once on connecting.
class RepUpdate {
  const RepUpdate({
    required this.timestampMs,
    required this.reps,
    required this.romDeg,
    this.secondsLeft,
    this.warn2 = false,
    this.warn1 = false,
    this.calibrated = false,
    this.stop = false,
    this.hasModel = false,
  });

  /// Milliseconds since the ESP32 booted.
  final int timestampMs;

  /// Lifts in the wearable's current set (model v1 firmware, which starts a
  /// set when the app starts an exercise). Older firmware sent reps since
  /// boot here.
  final int reps;

  /// The latest lift's top angle (model v1) or range of motion (older
  /// firmware), in degrees; 0 before the first.
  final double romDeg;

  /// The model's estimate of the seconds until form breaks down (the stop
  /// point), or null before its first prediction in the set (it learns from
  /// the first 3 lifts).
  final double? secondsLeft;

  /// The model's 2-rep and 1-rep warnings. The wearable buzzes on the
  /// 2-rep one.
  final bool warn2, warn1;

  /// Whether the wearable has this person's rest calibration.
  final bool calibrated;

  /// The lift after the 1-rep warning is done: time to stop. The wearable
  /// buzzes three times.
  final bool stop;

  /// Whether the packet came from firmware with the on-device model.
  final bool hasModel;

  /// Decodes the little-endian packet:
  ///   [0..3]   uint32 timestamp (ms)
  ///   [4..5]   uint16 lifts this set
  ///   [6..7]   uint16 top angle of the latest lift (0.1 deg)
  /// and from model v1 firmware:
  ///   [8..9]   uint16 seconds to the stop point (0.1 s), 0xFFFF before the
  ///            first prediction
  ///   [10]     reserved
  ///   [11]     flags: bit 0 2-rep warning, bit 1 1-rep warning,
  ///            bit 2 calibrated, bit 3 stop
  /// Returns null if the packet is too short.
  static RepUpdate? fromPacket(List<int> bytes) {
    if (bytes.length < WearableProtocol.repPacketLength) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final hasModel = bytes.length >= WearableProtocol.repModelPacketLength;
    final left = hasModel ? data.getUint16(8, Endian.little) : 0xFFFF;
    final flags = hasModel ? bytes[11] : 0;
    return RepUpdate(
      timestampMs: data.getUint32(0, Endian.little),
      reps: data.getUint16(4, Endian.little),
      romDeg: data.getUint16(6, Endian.little) / 10,
      secondsLeft: left == 0xFFFF ? null : left / 10,
      warn2: flags & 1 != 0,
      warn1: flags & 2 != 0,
      calibrated: flags & 4 != 0,
      stop: flags & 8 != 0,
      hasModel: hasModel,
    );
  }
}

/// The on-device model's (model v1's) measurements of one lift, sent just
/// before the [RepUpdate] with its prediction. The ratios and changes
/// compare the lift with the set's first 3 lifts, so they're null for those
/// lifts, and null wherever the model couldn't measure them.
class LiftUpdate {
  const LiftUpdate({
    required this.lift,
    required this.baseline,
    required this.emgOk,
    required this.emgDead,
    required this.hangFound,
    this.topDeg,
    this.peakDps,
    this.rmsMv,
    this.mdfRatio,
    this.loudRatio,
    this.speedLoss,
    this.topChangeDeg,
    this.tremorRatio,
  });

  /// Lift number in the set, from 1.
  final int lift;

  /// One of the set's first 3 lifts, which the rest are compared with.
  final bool baseline;

  /// The EMG was usable on this lift.
  final bool emgOk;

  /// The EMG has gone dead: no EMG measurements for the rest of the set
  /// (usually an electrode that came loose).
  final bool emgDead;

  /// The model has found the arm hanging straight, which it measures the
  /// curl's angle from.
  final bool hangFound;

  /// How high the curl went, in degrees from hanging.
  final double? topDeg;

  /// Fastest the forearm turned during the lift (deg/s).
  final double? peakDps;

  /// EMG level over the lift (mV RMS).
  final double? rmsMv;

  /// EMG middle (median) frequency vs the first 3 lifts. Falls with
  /// fatigue.
  final double? mdfRatio;

  /// EMG loudness vs the first 3 lifts. Rises with fatigue.
  final double? loudRatio;

  /// 1 - peak speed / the first 3 lifts' (0.2 = 20% slower).
  final double? speedLoss;

  /// Top angle minus the first 3 lifts', in degrees.
  final double? topChangeDeg;

  /// Forearm tremor vs the first 3 lifts.
  final double? tremorRatio;

  /// Decodes the 19-byte little-endian packet (see sendLift() in the
  /// firmware). Missing values are 0xFFFF (unsigned) or 0x8000 (signed).
  static LiftUpdate? fromPacket(List<int> bytes) {
    if (bytes.length < WearableProtocol.liftPacketLength) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    double? u(int offset, double scale) {
      final v = data.getUint16(offset, Endian.little);
      return v == 0xFFFF ? null : v / scale;
    }

    double? i(int offset, double scale) {
      final v = data.getInt16(offset, Endian.little);
      return v == -0x8000 ? null : v / scale;
    }

    final flags = bytes[2];
    return LiftUpdate(
      lift: data.getUint16(0, Endian.little),
      baseline: flags & 1 != 0,
      emgOk: flags & 2 != 0,
      emgDead: flags & 4 != 0,
      hangFound: flags & 8 != 0,
      topDeg: i(3, 10),
      peakDps: u(5, 10),
      rmsMv: u(7, 10),
      mdfRatio: u(9, 1000),
      loudRatio: u(11, 1000),
      speedLoss: i(13, 1000),
      topChangeDeg: i(15, 10),
      tremorRatio: u(17, 1000),
    );
  }
}

/// The wearable's battery. The wearable reads it every 5 s while it idles
/// and sends it after each reading; the app also reads it once on
/// connecting. The wearable can't read it during a set, so the level can be
/// one set old.
class BatteryStatus {
  const BatteryStatus({
    required this.timestampMs,
    this.volts,
    this.percent,
    this.low = false,
    this.usb = false,
    this.turningOff = false,
  });

  /// Milliseconds since the ESP32 booted, when it read the battery.
  final int timestampMs;

  /// Battery voltage (smoothed), or null before the wearable's first
  /// reading.
  final double? volts;

  /// Charge left, 0-100, or null before the first reading. An estimate from
  /// a typical LiPo voltage curve, so only roughly right. 0 is where the
  /// wearable turns itself off (3.3 V).
  final int? percent;

  /// 10 % or under: time to charge it.
  final bool low;

  /// A computer is on the wearable's USB port. It runs from USB then, and
  /// the level reads the charger, so it reads high.
  final bool usb;

  /// The battery is flat and the wearable is turning its power off: the
  /// last packet before it disconnects.
  final bool turningOff;

  /// Decodes the 8-byte little-endian packet (see sendBattery() in the
  /// firmware):
  ///   [0..3]  uint32 when it was read (ms since boot)
  ///   [4..5]  uint16 battery voltage (mV), 0 before the first reading
  ///   [6]     uint8  charge 0-100 %, 0xFF before the first reading
  ///   [7]     flags: bit 0 low, bit 1 on USB, bit 2 turning off
  /// Returns null if the packet is too short.
  static BatteryStatus? fromPacket(List<int> bytes) {
    if (bytes.length < WearableProtocol.batteryPacketLength) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final mv = data.getUint16(4, Endian.little);
    final percent = bytes[6];
    final flags = bytes[7];
    return BatteryStatus(
      timestampMs: data.getUint32(0, Endian.little),
      volts: mv == 0 ? null : mv / 1000,
      percent: percent > 100 ? null : percent,
      low: flags & 1 != 0,
      usb: flags & 2 != 0,
      turningOff: flags & 4 != 0,
    );
  }
}
