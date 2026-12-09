import 'dart:io' show Platform;

import 'package:bluez/bluez.dart';

/// Makes BlueZ (Linux's Bluetooth service) forget any entry for the wearable
/// it kept from an earlier scan or connection, so the next scan finds it.
///
/// On Linux, flutter_blue_plus only reports a device in a scan when BlueZ
/// adds it to its device list (flutter_blue_plus_linux 9.0.4 listens for
/// BlueZ's "device added" and nothing else). Once the wearable has been
/// connected, BlueZ keeps it in that list, even across reboots, so later
/// scans never report it. Removing the entry makes the scan add it again.
///
/// Only entries that list the wearable's service and aren't connected are
/// removed: everything else BlueZ knows (paired headphones, keyboards) stays.
/// Does nothing off Linux.
Future<void> forgetStaleWearables(String serviceUuid) async {
  if (!Platform.isLinux) return;
  final service = BlueZUUID.fromString(serviceUuid);
  final client = BlueZClient();
  try {
    await client.connect();
    for (final device in client.devices) {
      if (device.connected || !device.uuids.contains(service)) continue;
      await device.adapter.removeDevice(device);
    }
  } finally {
    await client.close();
  }
}
