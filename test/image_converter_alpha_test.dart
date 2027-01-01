import 'dart:typed_data';

import 'package:badgemagic/providers/image_converter_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('treats fully transparent pixels as off even when RGB is black', () {
    final image = img.Image(width: 4, height: 2, numChannels: 4);
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        image.setPixelRgba(x, y, 0, 0, 0, 0);
      }
    }
    // Opaque black pixel in top-left corner should remain lit.
    image.setPixelRgba(0, 0, 0, 0, 0, 255);

    final grid = ImageToBadgeConverter.convertBytesToGrid(
      Uint8List.fromList(img.encodePng(image)),
      targetRows: 2,
      targetCols: 4,
    );

    expect(grid, isNotNull);
    expect(grid![0][0], isTrue);
    expect(grid[0][1], isFalse);
    expect(grid[0][2], isFalse);
    expect(grid[0][3], isFalse);
    expect(grid[1], everyElement(isFalse));
  });

  test('composites semi-transparent black pixels over white', () {
    final image = img.Image(width: 2, height: 1, numChannels: 4);
    image.setPixelRgba(0, 0, 0, 0, 0, 64); // ~25% alpha -> light gray (off)
    image.setPixelRgba(1, 0, 0, 0, 0, 200); // ~78% alpha -> dark gray (on)

    final grid = ImageToBadgeConverter.convertBytesToGrid(
      Uint8List.fromList(img.encodePng(image)),
      targetRows: 1,
      targetCols: 2,
    );

    expect(grid, isNotNull);
    expect(grid![0][0], isFalse);
    expect(grid[0][1], isTrue);
  });

  test('preserves opaque RGB image conversion', () {
    final image = img.Image(width: 2, height: 1, numChannels: 3);
    image.setPixelRgb(0, 0, 0, 0, 0);
    image.setPixelRgb(1, 0, 255, 255, 255);

    final grid = ImageToBadgeConverter.convertBytesToGrid(
      Uint8List.fromList(img.encodePng(image)),
      targetRows: 1,
      targetCols: 2,
    );

    expect(grid, isNotNull);
    expect(grid![0][0], isTrue);
    expect(grid[0][1], isFalse);
  });

  test('handles 1-channel grayscale, 2-channel gray+alpha, and 16-bit PNGs',
      () {
    final gray = img.Image(width: 2, height: 1, numChannels: 1);
    gray.setPixelR(0, 0, 0);
    gray.setPixelR(1, 0, 255);
    expect(
      ImageToBadgeConverter.convertBytesToGrid(
        Uint8List.fromList(img.encodePng(gray)),
        targetRows: 1,
        targetCols: 2,
      ),
      [
        [true, false],
      ],
    );

    final grayAlpha = img.Image(width: 2, height: 1, numChannels: 2);
    grayAlpha.setPixelRgba(0, 0, 0, 0, 0, 0);
    grayAlpha.setPixelRgba(1, 0, 0, 0, 0, 255);
    expect(
      ImageToBadgeConverter.convertBytesToGrid(
        Uint8List.fromList(img.encodePng(grayAlpha)),
        targetRows: 1,
        targetCols: 2,
      ),
      [
        [false, true],
      ],
    );

    final rgba16 = img.Image(
      width: 2,
      height: 1,
      numChannels: 4,
      format: img.Format.uint16,
    );
    rgba16.setPixelRgba(0, 0, 0, 0, 0, 0);
    rgba16.setPixelRgba(1, 0, 0, 0, 0, 65535);
    expect(
      ImageToBadgeConverter.convertBytesToGrid(
        Uint8List.fromList(img.encodePng(rgba16)),
        targetRows: 1,
        targetCols: 2,
      ),
      [
        [false, true],
      ],
    );
  });
}
