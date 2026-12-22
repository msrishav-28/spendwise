import 'dart:math';
import 'dart:typed_data';

import 'package:budget/social/repository/receipt_image_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  group('ReceiptImageProcessor (F-022)', () {
    test(
        'resizes large image below 300 KB and strips all EXIF metadata',
        () async {
      // Build a noisy 2400x1800 image so uncompressed/raw size far exceeds 300 KB.
      final img.Image large = img.Image(width: 2400, height: 1800);
      final Random rng = Random(42);
      for (int y = 0; y < large.height; y++) {
        for (int x = 0; x < large.width; x++) {
          large.setPixelRgb(
            x,
            y,
            (x + rng.nextInt(32)) % 256,
            (y + rng.nextInt(32)) % 256,
            rng.nextInt(256),
          );
        }
      }
      large.exif.imageIfd['Make'] = 'SecretPhoneCamera';
      large.exif.gpsIfd['GPSLatitudeRef'] = 'N';

      final Uint8List rawWithExif =
          Uint8List.fromList(img.encodeJpg(large, quality: 95));
      expect(rawWithExif.length, greaterThan(300 * 1024));

      final ProcessedReceipt processed =
          ReceiptImageProcessor.process(rawWithExif);

      expect(processed.ext, 'jpg');
      expect(processed.contentType, 'image/jpeg');
      expect(processed.bytes.length, lessThan(300 * 1024));
      expect(processed.width, lessThanOrEqualTo(1600));
      expect(processed.height, lessThanOrEqualTo(1600));

      final img.Image? decodedOut = img.decodeJpg(processed.bytes);
      expect(decodedOut, isNotNull);
      expect(decodedOut!.exif.isEmpty, isTrue);
      final String asciiDump = String.fromCharCodes(processed.bytes);
      expect(asciiDump, isNot(contains('SecretPhoneCamera')));
    });

    test('rejects empty or non-image bytes with FormatException', () {
      expect(
        () => ReceiptImageProcessor.process(Uint8List(0)),
        throwsFormatException,
      );
      expect(
        () => ReceiptImageProcessor.process(
          Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6]),
        ),
        throwsFormatException,
      );
    });
  });
}
