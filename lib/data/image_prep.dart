// Flutter-free image preparation, shared by the app (scan upload and listing
// photos) and the command-line eval harness (tool/eval/eval.dart), which
// cannot import Flutter.
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Longest image edge sent anywhere (identify function, listing bucket).
const int kMaxImageEdge = 1024;
const int kJpegQuality = 80;

/// Decodes [bytes] (any common image format), bakes EXIF orientation into the
/// pixels, scales so the longer side is at most [kMaxImageEdge] (never
/// upscales) and re-encodes as JPEG at [kJpegQuality].
///
/// All metadata is removed: the result is uploaded to a public bucket or sent
/// to the identify function and an LLM provider, and camera photos can carry
/// GPS coordinates in EXIF. `bakeOrientation` and `copyResize` both copy EXIF,
/// so it is cleared explicitly before encoding (and the ICC profile with it).
/// Returns null when [bytes] is not a decodable image.
///
/// Top-level so it can run on a background isolate (`compute`).
Uint8List? preparePhotoJpeg(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var image = img.bakeOrientation(decoded);
  final longest = image.width > image.height ? image.width : image.height;
  if (longest > kMaxImageEdge) {
    image = image.width >= image.height
        ? img.copyResize(image, width: kMaxImageEdge)
        : img.copyResize(image, height: kMaxImageEdge);
  }
  // Orientation is already in the pixels, so dropping it is safe.
  image.exif = img.ExifData();
  image.iccProfile = null;
  return Uint8List.fromList(img.encodeJpg(image, quality: kJpegQuality));
}

/// Same work as [preparePhotoJpeg], but throws [FormatException] when [bytes]
/// is not a decodable image (the scan path treats that as "unrecognized").
Uint8List downscaleJpeg(Uint8List bytes) {
  final out = preparePhotoJpeg(bytes);
  if (out == null) throw const FormatException('Not a decodable image');
  return out;
}
