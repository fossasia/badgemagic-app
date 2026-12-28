import 'dart:core';
import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/models/messages.dart';
import 'package:badgemagic/models/mode.dart';
import 'package:badgemagic/models/speed.dart';
import 'package:badgemagic/others/byte_array_utils.dart';
import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/others/data_to_bytearray_converter.dart';
import 'package:badgemagic/providers/font_provider.dart';
import 'package:badgemagic/providers/service_locator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(setupLocator);

  test('remapped clipart IDs render the same with either font path', () async {
    final converter = Converters();
    final images = converter.controllerData;
    final font = getIt<FontProvider>();
    addTearDown(() {
      font.changeFont(null);
      images.imageCache.clear();
      images.clipartsCache.clear();
    });
    images.clipartsCache['symbol.json'] = [
      [1, 0, 1]
    ];
    images.imageCache[['symbol.json', 60]] = null;
    const expected = ['0000000000500000000000'];
    expect(await converter.messageTohex('<<60>>', false), expected);
    images.imageCache.clear();
    images.imageCache[['symbol.json', 100]] = null;
    expect(await converter.messageTohex('<<100>>', false), expected);
    font.changeFont('Test');
    expect(await converter.messageTohex('<<100>>', false), expected);
  });

  test('result should start with 77616E670000', () {
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    var data = Data(messages: [
      Message(text: ['A'])
    ]);

    List<List<int>> result = converter.convert(data);

    expect(result[0].sublist(0, 6), [0x77, 0x61, 0x6E, 0x67, 0x00, 0x00]);
  });

  test('flash should be 0x00 when no messages have flash option enabled', () {
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    var data = Data(messages: [
      Message(text: ['A'])
    ]);

    var result = converter.convert(data);
    expect(result[0].sublist(6, 7), [0x00]);
  });

  test(
      "flash should contain 8 bits, each bit representing the flash value of each message, 1 when flash is enabled, 0 otherwise",
      () async {
    Converters converters = Converters();
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    var data = Data(messages: [
      Message(text: await converters.messageTohex('Hii', false), flash: true),
      Message(text: await converters.messageTohex('Hii', false), flash: true),
      Message(text: await converters.messageTohex('Hii', false), flash: false),
      Message(text: await converters.messageTohex('Hii', false), flash: false),
      Message(text: await converters.messageTohex('Hii', false), flash: true),
      Message(text: await converters.messageTohex('Hii', false), flash: false),
      Message(text: await converters.messageTohex('Hii', false), flash: true),
      Message(text: await converters.messageTohex('Hii', false), flash: false)
    ]);

    var result = converter.convert(data);

    expect(result[0].sublist(6, 7), [0x53]); //binary is 01010011
  });

  test('marquee should be 0x00 when no messages have marquee option enabled',
      () async {
    Converters converters = Converters();
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    var data = Data(messages: [
      Message(text: await converters.messageTohex('Hii', false), marquee: false)
    ]);

    var result = converter.convert(data);

    expect(result[0].sublist(7, 8), [0x00]);
  });

  test(
      'marquee should contain 8 bits, each bit representing the marquee value of each message, 1 when marquee is enabled, 0 otherwise',
      () async {
    Converters converters = Converters();
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    var data = Data(messages: [
      Message(text: await converters.messageTohex('Hii', false), marquee: true),
      Message(text: await converters.messageTohex('Hii', false), marquee: true),
      Message(
          text: await converters.messageTohex('Hii', false), marquee: false),
      Message(
          text: await converters.messageTohex('Hii', false), marquee: false),
      Message(text: await converters.messageTohex('Hii', false), marquee: true),
      Message(
          text: await converters.messageTohex('Hii', false), marquee: false),
      Message(text: await converters.messageTohex('Hii', false), marquee: true),
      Message(text: await converters.messageTohex('Hii', false), marquee: false)
    ]);

    var result = converter.convert(data);

    expect(result[0].sublist(7, 8), [0x53]);
  });

  test(
      'option should be a single byte containing the speed and the mode, repeated for all 8 messages',
      () async {
    Converters converters = Converters();
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    Data data = Data(messages: [
      Message(
          text: await converters.messageTohex('Hii', false),
          speed: Speed.one,
          mode: Mode.right),
      Message(
          text: await converters.messageTohex('Hii', false),
          speed: Speed.two,
          mode: Mode.left),
      Message(
          text: await converters.messageTohex('Hii', false),
          speed: Speed.three,
          mode: Mode.up),
      Message(
          text: await converters.messageTohex('Hii', false),
          speed: Speed.four,
          mode: Mode.fixed),
      Message(
          text: await converters.messageTohex("Hii", false),
          speed: Speed.five,
          mode: Mode.animation),
      Message(
          text: await converters.messageTohex('Hii', false),
          speed: Speed.six,
          mode: Mode.laser),
      Message(
          text: await converters.messageTohex('Hii', false),
          speed: Speed.seven,
          mode: Mode.snowflake),
      Message(
          text: await converters.messageTohex('Hii', false),
          speed: Speed.eight,
          mode: Mode.picture),
    ]);

    var result = converter.convert(data);

    expect(result[0].sublist(8, 16),
        [0x01, 0x10, 0x22, 0x34, 0x45, 0x58, 0x66, 0x77]);
  });

  test(
      'size should contain the 2 bytes hexadecimal value for each message, skipping invalid characters if any',
      () async {
    Converters converters = Converters();
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    Data data = Data(messages: [
      Message(text: await converters.messageTohex('A', false)),
      Message(text: await converters.messageTohex('...', false)),
      Message(
          text: await converters.messageTohex(
              'abcdefghijklmnopqrstuvwxyz', false)),
      Message(text: await converters.messageTohex('_' * 500, false)),
      Message(text: await converters.messageTohex('°', false)),
      Message(text: await converters.messageTohex('ÇÇÇÇÇabc', false)),
      Message(text: await converters.messageTohex('', false)),
    ]);

    List<List<int>> result = converter.convert(data);

    expect(result[1].sublist(0, 16), [
      0x00,
      0x01,
      0x00,
      0x02,
      0x00,
      0x19,
      0x02,
      0x33,
      0x00,
      0x00,
      0x00,
      0x08,
      0x00,
      0x00,
      0x00,
      0x00
    ]);
  });

  test('the 6 next bytes after the size should all be equal to 0x00', () async {
    Converters converters = Converters();

    DataToByteArrayConverter converter = DataToByteArrayConverter();
    var data = Data(
        messages: [Message(text: await converters.messageTohex('A', false))]);

    var result = converter.convert(data);
    expect(result[2].sublist(0, 6), [0x00, 0x00, 0x00, 0x00, 0x00, 0x00]);
  });

  test('timestamp should hold the year byte, month 1 to 12, day and time', () {
    DataToByteArrayConverter converter = DataToByteArrayConverter();

    var time = converter.getTime(DateTime(2026, 12, 22, 13, 5, 9));

    // The firmware reads year 2000 + (byte - 208) and month 1 to 12.
    expect(hexStringToByteArray(time), [0xEA, 0x0C, 0x16, 0x0D, 0x05, 0x09]);
  });

  test('the 20 next bytes after the timestamp should all be equal to 0x00', () {
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    var data = Data(messages: [
      Message(text: ['A'])
    ]);

    var result = converter.convert(data);

    expect(result[2].sublist(12, 16) + result[3].sublist(0, 16),
        List.filled(20, 0x00));
  });

  test(
      '`message should be located at the end and containing hex code for each character, skipping invalid characters',
      () async {
    Converters converters = Converters();
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    Data data = Data(messages: [
      Message(text: await converters.messageTohex('AB', false)),
      Message(text: await converters.messageTohex('°C', false)),
    ]);

    List<List<int>> result = converter.convert(data);

    expect([toHex(result[4] + result[5] + result[6].sublist(0, 1))],
        ["00386CC6C6FEC6C6C6C60000FC6666667C666666FC00007CC6C6C0C0C0C6C67C00"]);
  });

  test('each packet should contain 16 bytes', () async {
    Converters converters = Converters();
    DataToByteArrayConverter converter = DataToByteArrayConverter();
    // Given
    final data1 = Data(
        messages: [Message(text: await converters.messageTohex('A', false))]);
    final data2 = Data(messages: [
      Message(text: await converters.messageTohex('B', false)),
      Message(text: await converters.messageTohex('BBB', false))
    ]);
    final data3 = Data(messages: [
      Message(text: await converters.messageTohex('C', false)),
      Message(text: await converters.messageTohex('CCC', false)),
      Message(text: await converters.messageTohex('CCCCC', false)),
      Message(text: await converters.messageTohex('CCCCCCCC', false))
    ]);

    // When
    final result1 = converter.convert(data1);
    final result2 = converter.convert(data2);
    final result3 = converter.convert(data3);

    // Then
    for (var packet in result1) {
      expect(packet.length, 16);
    }
    for (var packet in result2) {
      expect(packet.length, 16);
    }
    for (var packet in result3) {
      expect(packet.length, 16);
    }
  });
}
