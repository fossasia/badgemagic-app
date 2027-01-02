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

  test('downscaling ignores hidden RGB of fully transparent source pixels', () {
    Uint8List build5x1Rgba(
        {required int bgR, required int bgG, required int bgB}) {
      final image = img.Image(width: 5, height: 1, numChannels: 4);
      for (int x = 0; x < 3; x++) {
        image.setPixelRgba(x, 0, 0, 0, 0, 255);
      }
      for (int x = 3; x < 5; x++) {
        image.setPixelRgba(x, 0, bgR, bgG, bgB, 0);
      }
      return Uint8List.fromList(img.encodePng(image));
    }

    final blackTransparent = ImageToBadgeConverter.convertBytesToGrid(
      build5x1Rgba(bgR: 0, bgG: 0, bgB: 0),
      targetRows: 1,
      targetCols: 1,
    );
    final whiteTransparent = ImageToBadgeConverter.convertBytesToGrid(
      build5x1Rgba(bgR: 255, bgG: 255, bgB: 255),
      targetRows: 1,
      targetCols: 1,
    );

    // 3 opaque black + 2 transparent composited over white => avg luminance 102 (< 128).
    expect(blackTransparent, [
      [true],
    ]);
    expect(whiteTransparent, [
      [true],
    ]);
  });

  test('downscaling ignores hidden RGB in palette PNGs with tRNS alpha', () {
    Uint8List build5x1Palette(
        {required int bgR, required int bgG, required int bgB}) {
      final palette = img.PaletteUint8(2, 4);
      palette.setRgba(0, 0, 0, 0, 255);
      palette.setRgba(1, bgR, bgG, bgB, 0);
      final image =
          img.Image(width: 5, height: 1, palette: palette, numChannels: 1);
      for (int x = 0; x < 5; x++) {
        image.setPixelIndex(x, 0, x < 3 ? 0 : 1);
      }
      return Uint8List.fromList(img.encodePng(image));
    }

    expect(
      ImageToBadgeConverter.convertBytesToGrid(
        build5x1Palette(bgR: 0, bgG: 0, bgB: 0),
        targetRows: 1,
        targetCols: 1,
      ),
      [
        [true],
      ],
    );
    expect(
      ImageToBadgeConverter.convertBytesToGrid(
        build5x1Palette(bgR: 255, bgG: 255, bgB: 255),
        targetRows: 1,
        targetCols: 1,
      ),
      [
        [true],
      ],
    );
  });
}
