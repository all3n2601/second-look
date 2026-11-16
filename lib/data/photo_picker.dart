import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

enum PhotoSource { camera, gallery }

/// Seam over the platform photo picker so tests can inject fakes.
abstract class PhotoPicker {
  /// Returns the picked photo's bytes, or null when the user cancels. May
  /// throw when the camera or library is unavailable.
  Future<Uint8List?> pick({PhotoSource source = PhotoSource.camera});
}

class ImagePickerPhotoPicker implements PhotoPicker {
  ImagePickerPhotoPicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<Uint8List?> pick({PhotoSource source = PhotoSource.camera}) async {
    // The platform side already downsizes; the repo downscales again before
    // upload as the guarantee.
    final file = await _picker.pickImage(
      source: source == PhotoSource.camera
          ? ImageSource.camera
          : ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    return file?.readAsBytes();
  }
}
