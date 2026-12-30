import 'dart:typed_data';

import 'package:badgemagic/others/pixy/layout.dart';
import 'package:badgemagic/others/pixy/planner.dart';
import 'package:badgemagic/others/pixy/renderer.dart';
import 'package:badgemagic/others/pixy/tokenizer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';

void main() {
  List<List<bool>> canvas() => List.generate(11, (_) => List.filled(44, false));
  final square = Uint8List(256)..fillRange(0, 256, 4);
  Sprite at(int x, {int y = 5, int height = 11}) =>
      Sprite('item', x, y, height);

  test('the plan parser rejects extra data, missing fields and bad bounds', () {
    const valid = '{"subject":"one","x":43,"y":0,"height":11}';
    expect(sceneOutput.parse('[$valid]').single['x'], 43);
    for (final json in [
      '[]',
      '[$valid',
      '[{}]',
      '[${valid.replaceFirst("43", "44")}]',
      '[${valid.replaceFirst("11", "0")}]',
      '[${valid.replaceFirst("one", "")}]',
      '[${valid.replaceFirst("}", ",\"args\":[]}")}]',
      '[${List.filled(9, valid).join(",")}]'
    ]) {
      expect(() => sceneOutput.parse(json),
          throwsA(isA<LlamaInferenceException>()),
          reason: json);
    }
    expect(() => Sprite(' ', 4, 4, 4), throwsFormatException);
  });

  test('CLIP merges words separately and reserves room for EOS', () {
    final encoder = PixyTokenizer({
      'tokens': ['a', 'b</w>', 'ab</w>', 'a</w>'],
      'merges': ['a b</w>'],
      'bos': 4,
      'eos': 5,
      'pad': 5,
      'max_len': 5
    });
    final single = encoder.encode('Ab');
    expect(single.ids, [4, 2, 5, 5, 5]);
    expect(single.mask, [1, 1, 1, 0, 0]);
    expect(encoder.encode('a b ab ab').ids, [4, 3, 1, 2, 5]);
  });

  test('transparent padding is cropped, outline and interior ink survive', () {
    final sprite = Uint8List(256);
    for (var y = 1; y <= 3; y++) {
      sprite.fillRange(16 * y + 10, 16 * y + 15, 4);
    }
    sprite[16 * 2 + 12] = 1;
    final result = renderSprite(sprite, at(20, y: 6), 3)!;
    expect(
        (result.left, result.top, result.width, result.height), (18, 5, 5, 3));
    expect(result.points, hasLength(13));
    expect(result.points, contains((x: 20, y: 6)));
    expect(result.points, isNot(contains((x: 19, y: 6))));
  });

  test('box collisions move both subjects minimally and preserve order', () {
    final result =
        layoutSprites([at(22), at(5), at(30)], {'item': square}, canvas());
    expect(result.map((tile) => tile.left), [15, 0, 27]);
    expect(result.every((tile) => tile.height == 11), isTrue);
  });

  test('objects sharing columns and separated vertically do not move', () {
    final result = layoutSprites(
        [at(6, y: 2, height: 4), at(6, y: 8, height: 4)],
        {'item': square},
        canvas());
    expect(result.map((tile) => (tile.left, tile.top)), [(4, 0), (4, 6)]);
  });

  test('narrow layouts shrink without merging repeated subjects', () {
    final result =
        layoutSprites(List.filled(5, at(22)), {'item': square}, canvas());
    var edge = 0;
    for (final tile in result) {
      expect(tile.left, greaterThanOrEqualTo(edge == 0 ? 0 : edge + 1));
      expect(tile.height, inInclusiveRange(8, 9));
      edge = tile.end;
    }
    expect(result, hasLength(5));
    expect(edge, lessThanOrEqualTo(44));
  });

  test('new art avoids existing pixels and reports a full badge', () {
    final occupied = canvas();
    for (final row in occupied) {
      row.fillRange(16, 29, true);
    }
    final result = layoutSprites([at(22)], {'item': square}, occupied);
    expect(result.single.height, 11);
    expect(result.single.covers(occupied), isFalse);
    for (final row in occupied) {
      row.fillRange(0, 44, true);
    }
    expect(() => layoutSprites([at(22)], {'item': square}, occupied),
        throwsFormatException);
  });

  test('a cancelled renderer cannot load models or publish a preview',
      () async {
    final renderer = PixyRenderer()..close();
    await expectLater(
        renderer.render('', [at(22)], canvas()), throwsStateError);
  });
}
