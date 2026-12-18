import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../models/picked_photo.dart';

/// Cross-platform employee photograph selection and validation service.
class PhotoPickerService {
  PhotoPickerService({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  static const int maxPhotoBytes = 2 * 1024 * 1024; // 2 MB
  static const Set<String> _allowedExtensions = {'jpg', 'jpeg', 'png', 'webp'};

  Future<PickedPhoto?> pickImage(ImageSource source) async {
    final XFile? picked = await _picker.pickImage(
      source: source,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 85,
    );

    if (picked == null) return null;

    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      throw ArgumentError('Selected photograph file is empty.');
    }
    if (bytes.lengthInBytes > maxPhotoBytes) {
      throw ArgumentError(
        'Photograph exceeds 2 MB (${(bytes.lengthInBytes / (1024 * 1024)).toStringAsFixed(2)} MB selected).',
      );
    }

    final ext = _resolveExtension(picked.name, picked.mimeType, bytes);
    if (!_allowedExtensions.contains(ext)) {
      throw ArgumentError(
        'Unsupported image format "$ext". Use JPG, PNG, or WEBP.',
      );
    }

    final safeName = picked.name.isNotEmpty
        ? picked.name
        : 'employee_photo.$ext';
    return PickedPhoto(bytes: bytes, fileName: safeName, extension: ext);
  }

  static String _resolveExtension(
    String fileName,
    String? mimeType,
    Uint8List bytes,
  ) {
    final lowerName = fileName.trim().toLowerCase();
    final dotIndex = lowerName.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < lowerName.length - 1) {
      final rawExt = lowerName.substring(dotIndex + 1);
      if (_allowedExtensions.contains(rawExt)) {
        return rawExt;
      }
    }

    if (mimeType != null) {
      switch (mimeType.toLowerCase()) {
        case 'image/jpeg':
        case 'image/jpg':
          return 'jpg';
        case 'image/png':
          return 'png';
        case 'image/webp':
          return 'webp';
      }
    }

    // Fallback to image magic headers when Web/camera filenames omit extensions.
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'webp';
    }

    return dotIndex != -1 ? lowerName.substring(dotIndex + 1) : 'jpg';
  }
}
