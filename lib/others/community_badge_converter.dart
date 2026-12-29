import 'dart:typed_data';

import 'package:badgemagic/models/data.dart';
import 'package:badgemagic/models/messages.dart';
import 'package:badgemagic/models/mode.dart';
import 'package:badgemagic/models/speed.dart';
import 'package:badgemagic/others/converters.dart';
import 'package:badgemagic/others/custom_transfers/common.dart';
import 'package:image/image.dart' as img;

typedef BadgeFrames = List<List<List<bool>>>;

/// Converts the PNGs of the community library, which hold all frames of a
/// design side by side.
abstract final class CommunityBadgeConverter {
  /// The badge advances 48 columns per frame, but shows only 44 of them.
  static const int _frameStride = 48;
  static const int _maxFrames = 123;

  static BadgeFrames decode(Uint8List pngBytes) {
    final decoder = img.PngDecoder();
    // Check the size first, as a small file can hold a huge image.
    final info = decoder.startDecode(pngBytes);
    if (info == null) {
      throw const FormatException('The design is not a valid PNG');
    }
    if (info.height != animationBadgeHeight ||
        info.width == 0 ||
        info.width % animationBadgeWidth != 0) {
      throw FormatException(
          'Unsupported design size: ${info.width}x${info.height}');
    }
    final frameCount = info.width ~/ animationBadgeWidth;
    if (frameCount > _maxFrames) {
      throw FormatException('Too many frames: $frameCount');
    }
    final image = decoder.decode(pngBytes);
    if (image == null) {
      throw const FormatException('The design is not a valid PNG');
    }

    return List.generate(
      frameCount,
      (frame) => List.generate(
        animationBadgeHeight,
        (y) => List.generate(
          animationBadgeWidth,
          (x) => _isLit(image.getPixel(frame * animationBadgeWidth + x, y)),
        ),
      ),
    );
  }

  static bool _isLit(img.Pixel pixel) =>
      pixel.aNormalized > 0.5 && pixel.luminanceNormalized > 0.5;

  static Data toBadgeData(BadgeFrames frames, Speed speed) {
    const padding = _frameStride - animationBadgeWidth;
    return Data(messages: [
      Message(
        text: [
          for (final frame in frames)
            ...Converters.convertBitmapToLEDHex(
              boolToIntBitmap([
                for (final row in frame)
                  [...row, ...List.filled(padding, false)]
              ]),
              false,
            ),
        ],
        speed: speed,
        mode: Mode.animation,
      ),
    ]);
  }
}
