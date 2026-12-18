import 'dart:typed_data';

/// Cross-platform selected employee photograph payload (works on Android, iOS, and Web).
class PickedPhoto {
  const PickedPhoto({
    required this.bytes,
    required this.fileName,
    required this.extension,
  });

  final Uint8List bytes;
  final String fileName;
  final String extension;

  int get byteSize => bytes.lengthInBytes;

  String get formattedSize {
    if (byteSize < 1024) return '$byteSize B';
    final kb = byteSize / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }
}
