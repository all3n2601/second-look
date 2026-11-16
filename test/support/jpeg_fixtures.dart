import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// True when [bytes] contain a JPEG APP1 "Exif" segment.
bool hasExifSegment(Uint8List bytes) {
  for (var i = 0; i + 9 < bytes.length; i++) {
    if (bytes[i] == 0xFF &&
        bytes[i + 1] == 0xE1 &&
        bytes[i + 4] == 0x45 && // E
        bytes[i + 5] == 0x78 && // x
        bytes[i + 6] == 0x69 && // i
        bytes[i + 7] == 0x66) {
      return true;
    }
  }
  return false;
}

/// A JPEG whose EXIF carries a GPS IFD (Boston) plus camera make/model,
/// built with the image package's own EXIF writer.
Uint8List jpegWithGps(int w, int h) {
  final image = img.Image(width: w, height: h);
  image.exif.imageIfd['Make'] = 'TestCam';
  image.exif.imageIfd['Model'] = 'Secret 9000';
  final gps = image.exif.gpsIfd;
  // Typed values: the map setters ignore plain lists for GPS tags.
  gps.data[0x0001] = img.IfdValueAscii('N'); // GPSLatitudeRef
  gps.data[0x0002] = img.IfdValueRational.list([
    img.Rational(42, 1),
    img.Rational(20, 1),
    img.Rational(23, 1),
  ]); // GPSLatitude (deg, min, sec)
  gps.data[0x0003] = img.IfdValueAscii('W'); // GPSLongitudeRef
  gps.data[0x0004] = img.IfdValueRational.list([
    img.Rational(71, 1),
    img.Rational(5, 1),
    img.Rational(21, 1),
  ]); // GPSLongitude
  return Uint8List.fromList(img.encodeJpg(image));
}
