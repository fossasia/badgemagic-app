import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/models/messages.dart';
import 'package:badgemagic/models/mode.dart';
import 'package:badgemagic/models/speed.dart';
import 'package:badgemagic/providers/animation_badge_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

class _RecordingBadgeData {
  bool called = false;
  Mode? mode;

  Future<Data> generateData(
      String? text,
      bool? flash,
      bool? marq,
      bool? inverted,
      Speed? speed,
      Mode? mode,
      Map<String, dynamic>? jsonData) async {
    called = true;
    this.mode = mode;
    return Data(messages: [Message(text: const [], mode: mode ?? Mode.left)]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('live update on a next-gen badge passes a Mode to generateData',
      () async {
    final provider = AnimationBadgeProvider();
    provider.setNgConnected(true,
        device: BleDevice(deviceId: '', name: 'LED Badge Magic'));
    final badgeData = _RecordingBadgeData();

    await provider.sendDirectLegacyUpdate(
      text: 'Hi',
      badgeData: badgeData,
      flash: false,
      marquee: false,
      invert: false,
      speed: 1,
    );

    expect(badgeData.called, isTrue);
    expect(badgeData.mode, Mode.left);
  });
}
