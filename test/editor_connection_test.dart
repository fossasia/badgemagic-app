import 'dart:async';

import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

class _BadgePlatform extends UniversalBlePlatform {
  final disconnected = Completer<String>();

  @override
  Future<BleConnectionState> getConnectionState(String deviceId) async =>
      BleConnectionState.connected;

  @override
  Future<void> disconnect(String deviceId) async {
    updateConnection(deviceId, false);
    disconnected.complete(deviceId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final lateTransfer in [false, true]) {
    test('editor releases a non-streaming badge (late transfer: $lateTransfer)',
        () async {
      final ble = _BadgePlatform();
      UniversalBle.setInstance(ble);
      final provider = AnimationBadgeProvider();
      final device = BleDevice(deviceId: 'editor-test', name: 'Badge');
      if (lateTransfer) provider.dispose();
      provider.setNgConnected(true, device: device);
      if (!lateTransfer) provider.dispose();
      expect(await ble.disconnected.future, device.deviceId);
    });
  }
}
