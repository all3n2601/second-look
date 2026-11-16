import '../../core/models.dart';
import '../../data/scan_api.dart' show ScanFailure;

/// What the result screen shows: a usable [scan], a [failure] explaining why
/// there is none, or neither (the user chose "Pick from list").
class ResultArgs {
  const ResultArgs({this.scan, this.failure});

  final ScanResult? scan;
  final ScanFailure? failure;
}
