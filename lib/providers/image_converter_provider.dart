import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

class ImageToBadgeConverter {
  static Future<Uint8List?> pickImageBytes() async {
    final ImagePicker picker = ImagePicker();
    final XFile? pickedFile =
        await picker.pickImage(source: ImageSource.gallery);
    if (pickedFile == null) return null;
    return await pickedFile.readAsBytes();
  }

  static List<List<bool>>? convertBytesToGrid(
    Uint8List imageBytes, {
    int targetRows = 11,
    int targetCols = 44,
    int threshold = 128,
  }) {
    img.Image? originalImage = img.decodeImage(imageBytes);
    if (originalImage == null) return null;

    final bool hasAlpha = originalImage.hasAlpha ||
        (originalImage.hasPalette && originalImage.palette?.numChannels == 4);
    img.Image sourceImage = originalImage;
    if (hasAlpha) {
      // Composite over white before resizing so transparent RGB cannot affect averages.
      final img.Image rgba = originalImage.format == img.Format.uint8 &&
              originalImage.numChannels == 4 &&
              !originalImage.hasPalette
          ? originalImage
          : originalImage.convert(
              format: img.Format.uint8,
              numChannels: 4,
              withPalette: false,
            );
      for (final pixel in rgba) {
        final double alpha = pixel.a / 255.0;
        pixel
          ..r = (pixel.r * alpha + 255.0 * (1.0 - alpha)).round()
          ..g = (pixel.g * alpha + 255.0 * (1.0 - alpha)).round()
          ..b = (pixel.b * alpha + 255.0 * (1.0 - alpha)).round()
          ..a = 255;
      }
      sourceImage = rgba;
    }

    final img.Image resizedImage = img
        .copyResize(
          sourceImage,
          width: targetCols,
          height: targetRows,
          interpolation: img.Interpolation.average,
        )
        .convert(format: img.Format.uint8, numChannels: 3);

    List<List<bool>> grid = List.generate(
      targetRows,
      (_) => List.generate(targetCols, (_) => false),
    );

    for (int y = 0; y < targetRows; y++) {
      for (int x = 0; x < targetCols; x++) {
        img.Pixel pixel = resizedImage.getPixel(x, y);
        double luminance =
            (0.299 * pixel.r) + (0.587 * pixel.g) + (0.114 * pixel.b);
        grid[y][x] = luminance < threshold;
      }
    }
    return grid;
  }
}
