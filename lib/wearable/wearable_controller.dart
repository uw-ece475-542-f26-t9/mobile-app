import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'demo_wearable.dart';
import 'forget_stale_wearables_stub.dart'
    if (dart.library.io) 'forget_stale_wearables.dart';
import 'protocol.dart';

enum LinkStatus { disconnected, scanning, connecting, connected }

/// A wearable seen during a scan.
class FoundWearable {
  const FoundWearable({
    required this.id,
    required this.name,
    required this.rssi,
    this.device,
  });

  /// The wearable in a scan result, or null if the device doesn't advertise
  /// our service.
  ///
  /// The scan filter alone isn't enough on Linux: BlueZ merges it with other
  /// apps' scans (e.g. the desktop's Bluetooth settings), and
  /// flutter_blue_plus passes on every device that turns up. Web results
  /// carry no UUIDs, but Chrome's device picker has already filtered them.
  static FoundWearable? fromScanResult(ScanResult r) {
    final ours = r.advertisementData.serviceUuids.contains(
      WearableController._serviceGuid,
    );
    if (!kIsWeb && !ours) return null;
    final name = r.advertisementData.advName.isNotEmpty
        ? r.advertisementData.advName
        : r.device.platformName;
    return FoundWearable(
      id: r.device.remoteId.str,
      // Never fill in our firmware's name, or anything that slips past the
      // filter would look like our hardware.
      name: name.isNotEmpty ? name : unnamed,
      rssi: r.rssi,
      device: r.device,
    );
  }

  /// Shown for a device that doesn't advertise a name.
  static const unnamed = 'Unnamed device';

  final String id;
  final String name;
  final int rssi;

  /// Null for the demo wearable.
  final BluetoothDevice? device;
}

/// Owns the link to the wearable (real ESP32 over BLE, or the demo) and
/// republishes its data as plain streams the rest of the app listens to.
class WearableController extends ChangeNotifier {
  static final _serviceGuid = Guid(WearableProtocol.serviceUuid);
  static final _imuCharGuid = Guid(WearableProtocol.imuCharUuid);
  static final _emgCharGuid = Guid(WearableProtocol.emgCharUuid);
  static final _repCharGuid = Guid(WearableProtocol.repCharUuid);
  static final _controlCharGuid = Guid(WearableProtocol.controlCharUuid);
  static final _liftCharGuid = Guid(WearableProtocol.liftCharUuid);
  static final _batteryCharGuid = Guid(WearableProtocol.batteryCharUuid);

  /// Shown when the wearable disconnects after saying it's turning off.
  static const batteryOffMessage =
      'The wearable turned itself off because its battery is flat. Charge '
      'it, then press its power button to turn it back on.';

  LinkStatus _status = LinkStatus.disconnected;
  List<FoundWearable> _found = const [];
  bool _scanFinished = false;
  FoundWearable? _connected;
  String? _error;
  RepUpdate? _lastRepUpdate;
  BatteryStatus? _battery;
  BluetoothCharacteristic? _controlChar;
  bool? _exercising;

  final _samples = StreamController<ImuSample>.broadcast();
  final _emg = StreamController<EmgSnapshot>.broadcast();
  final _reps = StreamController<RepUpdate>.broadcast();
  final _lifts = StreamController<LiftUpdate>.broadcast();
  final _demo = DemoWearable();
  final _subs = <StreamSubscription<dynamic>>[];
  StreamSubscription<List<ScanResult>>? _scanSub;
  bool _userDisconnect = false;

  LinkStatus get status => _status;
  List<FoundWearable> get found => _found;

  /// True once a scan has ended, so the UI can say "nothing found".
  bool get scanFinished => _scanFinished;
  FoundWearable? get connected => _connected;
  bool get isConnected => _status == LinkStatus.connected;
  bool get isDemo => isConnected && _connected?.device == null;
  String? get error => _error;

  /// The wearable's rep count as of its latest update.
  RepUpdate? get lastRepUpdate => _lastRepUpdate;

  /// The wearable's battery as of its latest update, or null if it hasn't
  /// sent one (older firmware has no battery reading).
  BatteryStatus? get battery => _battery;

  /// Whether the wearable takes start / stop commands (firmware with the
  /// idle state). Older firmware streams all the time.
  bool get canControl => _controlChar != null;

  /// The wearable's own state: true exercising, false idle (sensors off),
  /// null if it doesn't say.
  bool? get exercising => _exercising;

  /// Whether the wearable starts its own set (and lift count) when the app
  /// starts one. Older firmware counts reps since it booted.
  bool get countsPerSet => canControl || isDemo;

  Stream<ImuSample> get samples => _samples.stream;
  Stream<EmgSnapshot> get emg => _emg.stream;
  Stream<RepUpdate> get reps => _reps.stream;

  /// The on-device model's measurements of each lift.
  Stream<LiftUpdate> get lifts => _lifts.stream;

  Future<void> scan() async {
    if (_status != LinkStatus.disconnected) return;
    _error = null;
    _found = const [];
    _scanFinished = false;
    _setStatus(LinkStatus.scanning);

    try {
      if (!await FlutterBluePlus.isSupported) {
        throw 'Bluetooth LE is not available on this device.';
      }
      if (!kIsWeb) await _ensureAdapterOn();

      // Linux: BlueZ's saved entry for the wearable would hide it from the
      // scan (see forget_stale_wearables.dart). Best effort: if it fails,
      // scan anyway.
      await forgetStaleWearables(WearableProtocol.serviceUuid)
          .timeout(const Duration(seconds: 3))
          .catchError((_) {});

      await _scanSub?.cancel();
      _scanSub = FlutterBluePlus.onScanResults.listen((results) {
        _found = results.map(FoundWearable.fromScanResult).nonNulls.toList()
          ..sort((a, b) => b.rssi.compareTo(a.rssi));
        notifyListeners();
      });

      // Filtering on our service UUID hides every other BLE device nearby.
      await FlutterBluePlus.startScan(
        withServices: [_serviceGuid],
        webOptionalServices: [_serviceGuid],
        timeout: const Duration(seconds: 8),
      );
      await FlutterBluePlus.isScanning.where((s) => !s).first;
    } catch (e) {
      _error = _describe(e);
    }
    _scanFinished = true;
    if (_status == LinkStatus.scanning) _setStatus(LinkStatus.disconnected);
  }

  Future<void> stopScan() async {
    if (_status != LinkStatus.scanning) return;
    await FlutterBluePlus.stopScan();
  }

  Future<void> _ensureAdapterOn() async {
    if (defaultTargetPlatform == TargetPlatform.android &&
        FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
      try {
        await FlutterBluePlus.turnOn();
      } catch (_) {
        // The user declined; the check below reports it.
      }
    }
    final state = await FlutterBluePlus.adapterState
        .where((s) => s != BluetoothAdapterState.unknown)
        .first
        .timeout(
          const Duration(seconds: 3),
          onTimeout: () => BluetoothAdapterState.unknown,
        );
    if (state != BluetoothAdapterState.on) {
      throw 'Bluetooth is off. Turn it on and try again.';
    }
  }

  Future<void> connect(FoundWearable wearable) async {
    final device = wearable.device;
    if (device == null) return connectDemo();
    if (_status == LinkStatus.scanning) await stopScan();
    _error = null;
    _userDisconnect = false;
    _setStatus(LinkStatus.connecting);

    try {
      // Every packet fits the default MTU, so no MTU request.
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 12),
        mtu: null,
      );
      final services = await device.discoverServices();
      final chars = services
          .where((s) => s.uuid == _serviceGuid)
          .expand((s) => s.characteristics)
          .toList();
      BluetoothCharacteristic? find(Guid uuid) =>
          chars.where((c) => c.uuid == uuid).firstOrNull;
      final imuChar = find(_imuCharGuid);
      final emgChar = find(_emgCharGuid);
      final repChar = find(_repCharGuid);
      final controlChar = find(_controlCharGuid);
      final liftChar = find(_liftCharGuid);
      final batteryChar = find(_batteryCharGuid);
      if (imuChar == null || emgChar == null || repChar == null) {
        throw 'This device is not running the Team 9 firmware.';
      }

      await _subscribe(device, imuChar, (bytes) {
        final sample = ImuSample.fromPacket(bytes);
        if (sample != null) _samples.add(sample);
      });
      await _subscribe(device, emgChar, (bytes) {
        final snapshot = EmgSnapshot.fromPacket(bytes);
        if (snapshot != null) _emg.add(snapshot);
      });
      await _subscribe(device, repChar, (bytes) {
        final update = RepUpdate.fromPacket(bytes);
        if (update != null) _onReps(update);
      });
      // Notifications only come with new reps, so read where the count is
      // now; the value arrives through the listener above.
      await repChar.read();
      if (liftChar != null) {
        await _subscribe(device, liftChar, (bytes) {
          final lift = LiftUpdate.fromPacket(bytes);
          if (lift != null) _lifts.add(lift);
        });
      }
      if (controlChar != null) {
        await _subscribe(device, controlChar, _onControlState);
        await controlChar.read();
        _controlChar = controlChar;
      }
      if (batteryChar != null) {
        await _subscribe(device, batteryChar, (bytes) {
          final status = BatteryStatus.fromPacket(bytes);
          if (status != null) _onBattery(status);
        });
        // Read the level now rather than wait up to 5 s for the next one.
        await batteryChar.read();
      }

      _subs.add(
        device.connectionState.listen((state) {
          if (state == BluetoothConnectionState.disconnected &&
              _status == LinkStatus.connected) {
            if (!_userDisconnect) {
              _error = _battery?.turningOff == true
                  ? batteryOffMessage
                  : 'Connection to the wearable was lost.';
            }
            _teardown();
          }
        }),
      );

      _connected = wearable;
      _setStatus(LinkStatus.connected);
    } catch (e) {
      _error = _describe(e);
      await device.disconnect().catchError((_) {});
      _teardown();
    }
  }

  Future<void> _subscribe(
    BluetoothDevice device,
    BluetoothCharacteristic characteristic,
    void Function(List<int> bytes) onValue,
  ) async {
    final valueSub = characteristic.onValueReceived.listen(onValue);
    device.cancelWhenDisconnected(valueSub);
    _subs.add(valueSub);
    await characteristic.setNotifyValue(true);
  }

  void connectDemo() {
    if (_status == LinkStatus.connected) return;
    _error = null;
    _subs
      ..add(_demo.samples.listen(_samples.add))
      ..add(_demo.emg.listen(_emg.add))
      ..add(_demo.reps.listen(_onReps))
      ..add(_demo.lifts.listen(_lifts.add))
      ..add(_demo.battery.listen(_onBattery));
    _demo.start();
    _connected = const FoundWearable(
      id: 'demo',
      name: 'Demo wearable',
      rssi: -40,
    );
    _setStatus(LinkStatus.connected);
  }

  Future<void> disconnect() async {
    _userDisconnect = true;
    final device = _connected?.device;
    if (device != null) await device.disconnect().catchError((_) {});
    _teardown();
  }

  /// Tells the wearable a set started or ended. The real wearable wakes its
  /// sensors and starts a set for its model on start, and idles on stop;
  /// the demo begins or stops curling.
  Future<void> setActive(bool active) async {
    _demo.setActive(active);
    final control = _controlChar;
    if (control == null) return;
    try {
      await control.write([
        active ? WearableProtocol.controlStart : WearableProtocol.controlStop,
      ]);
    } catch (e) {
      _error =
          'Could not ${active ? 'start' : 'stop'} the wearable: '
          '${_describe(e)}';
      notifyListeners();
    }
  }

  void _onControlState(List<int> bytes) {
    if (bytes.isEmpty) return;
    _exercising = bytes[0] == WearableProtocol.controlStart;
    notifyListeners();
  }

  void _onBattery(BatteryStatus status) {
    _battery = status;
    notifyListeners();
  }

  void _onReps(RepUpdate update) {
    _lastRepUpdate = update;
    _reps.add(update);
    notifyListeners();
  }

  void _teardown() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _demo.stop();
    _lastRepUpdate = null;
    _battery = null;
    _controlChar = null;
    _exercising = null;
    _connected = null;
    _setStatus(LinkStatus.disconnected);
  }

  void _setStatus(LinkStatus status) {
    _status = status;
    notifyListeners();
  }

  String _describe(Object e) {
    if (e is String) return e;
    if (e is FlutterBluePlusException) {
      return e.description ?? 'Bluetooth error (${e.function}).';
    }
    if (e is TimeoutException) return 'The wearable did not respond in time.';
    return e.toString();
  }

  @override
  void dispose() {
    _teardown();
    _scanSub?.cancel();
    _demo.dispose();
    _samples.close();
    _emg.close();
    _reps.close();
    _lifts.close();
    super.dispose();
  }
}
