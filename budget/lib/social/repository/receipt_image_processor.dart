import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Validated, resized, and EXIF-stripped receipt JPEG ready for upload.
class ProcessedReceipt {
  const ProcessedReceipt({
    required this.bytes,
    required this.width,
    required this.height,
    this.contentType = 'image/jpeg',
    this.ext = 'jpg',
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final String contentType;
  final String ext;
}

/// Client-side receipt image sanitizer (`F-022`):
/// 1. Validates and decodes raw image bytes (`FormatException` if invalid).
/// 2. Bakes orientation, strips ALL EXIF/TIFF/GPS/XMP metadata.
/// 3. Resizes and re-encodes as JPEG under [maxBytes] (default `300 KB`).
class ReceiptImageProcessor {
  static const int defaultMaxBytes = 300 * 1024;
  static const int defaultMaxDimension = 1600;

  static ProcessedReceipt process(
    Uint8List rawBytes, {
    int maxBytes = defaultMaxBytes,
    int maxDimension = defaultMaxDimension,
  }) {
    if (rawBytes.isEmpty) {
      throw const FormatException('Receipt image payload is empty.');
    }
    final img.Image? decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw const FormatException('Unsupported or corrupted receipt image.');
    }

    img.Image working = img.bakeOrientation(decoded);
    // Construct a fresh 3-channel RGB image and clear EXIF containers so no
    // GPS coordinates, camera make/model, or embedded thumbnails survive.
    working = _cloneStrippedRgb(working);

    if (working.width > maxDimension || working.height > maxDimension) {
      working = working.width >= working.height
          ? img.copyResize(working, width: maxDimension)
          : img.copyResize(working, height: maxDimension);
    }

    const List<int> qualitySteps = <int>[85, 72, 60, 48, 36, 26];
    Uint8List bestBytes = Uint8List(0);
    for (int round = 0; round < 5; round++) {
      for (final int quality in qualitySteps) {
        final Uint8List encoded = Uint8List.fromList(
          img.encodeJpg(working, quality: quality),
        );
        bestBytes = encoded;
        if (encoded.length < maxBytes) {
          return ProcessedReceipt(
            bytes: encoded,
            width: working.width,
            height: working.height,
          );
        }
      }
      final int nextWidth = (working.width * 0.72).round().clamp(240, maxDimension);
      final int nextHeight =
          (working.height * 0.72).round().clamp(240, maxDimension);
      if (nextWidth == working.width && nextHeight == working.height) {
        break;
      }
      working = img.copyResize(working, width: nextWidth, height: nextHeight);
    }

    if (bestBytes.isEmpty || bestBytes.length >= maxBytes) {
      throw FormatException(
        'Receipt image exceeds ${maxBytes ~/ 1024} KB limit even after compression.',
      );
    }
    return ProcessedReceipt(
      bytes: bestBytes,
      width: working.width,
      height: working.height,
    );
  }

  static img.Image _cloneStrippedRgb(img.Image src) {
    final img.Image copy = img.Image(
      width: src.width,
      height: src.height,
      numChannels: 3,
    );
    for (int y = 0; y < src.height; y++) {
      for (int x = 0; x < src.width; x++) {
        final img.Pixel p = src.getPixel(x, y);
        copy.setPixelRgb(x, y, p.r, p.g, p.b);
      }
    }
    copy.exif.clear();
    return copy;
  }
}
