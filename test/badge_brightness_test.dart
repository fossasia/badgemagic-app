import 'package:badgemagic/models/badge_brightness.dart';
import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/models/messages.dart';
import 'package:badgemagic/others/data_to_bytearray_converter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Data singleMessage() => Data(messages: [
        Message(text: ['A'])
      ]);

  test('brightness byte defaults to 0x00 (100%)', () {
    final result = DataToByteArrayConverter().convert(singleMessage());

    expect(result[0].sublist(0, 6), [0x77, 0x61, 0x6E, 0x67, 0x00, 0x00]);
  });

  test('brightness byte uses the tested header values', () {
    final expected = {
      BadgeBrightness.full: 0x00,
      BadgeBrightness.threeQuarters: 0x10,
      BadgeBrightness.half: 0x20,
      BadgeBrightness.quarter: 0x30,
    };

    expected.forEach((brightness, byte) {
      final result = DataToByteArrayConverter()
          .convert(singleMessage(), brightness: brightness);

      expect(result[0][5], byte, reason: '${brightness.percent}%');
    });
  });

  test('brightness does not shift the flash and marquee bytes', () {
    final data = Data(messages: [
      Message(text: ['A'], flash: true, marquee: true)
    ]);

    final dimmed = DataToByteArrayConverter()
        .convert(data, brightness: BadgeBrightness.quarter);
    final full = DataToByteArrayConverter().convert(data);

    expect(dimmed[0].length, full[0].length);
    expect(dimmed[0].sublist(6), full[0].sublist(6));
  });

  test('fromName falls back to full brightness', () {
    expect(BadgeBrightness.fromName('half'), BadgeBrightness.half);
    expect(BadgeBrightness.fromName(null), BadgeBrightness.full);
    expect(BadgeBrightness.fromName('unknown'), BadgeBrightness.full);
  });
}
