import 'dart:typed_data';

import '../../core/models.dart';
import '../../data/scan_api.dart' show ScanFailure;

/// What the result screen shows: a usable [scan], a [failure] explaining why
/// there is none, or neither (the user chose "Pick from list").
class ResultArgs {
  const ResultArgs({this.scan, this.failure, this.photo});

  final ScanResult? scan;
  final ScanFailure? failure;

  /// The user's own photo of the item (JPEG/PNG bytes), when the scan has one.
  /// Shown in the Result medallion instead of the category emoji. Never sent
  /// anywhere from here.
  final Uint8List? photo;
}
