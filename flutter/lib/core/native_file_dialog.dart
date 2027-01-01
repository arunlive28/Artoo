import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

/// Opens native file dialogs properly parented & modal on top of the Linux GTK
/// window (fixing the unparented/minimized XDG Desktop Portal dialog issue).
class NativeFileDialog {
  NativeFileDialog._();

  static const _channel = MethodChannel('artoo/file_dialog');

  static Future<String?> pickImageFile({
    String dialogTitle = 'Choose Image',
  }) {
    return pickFile(
      dialogTitle: dialogTitle,
      type: FileType.image,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
    );
  }

  static Future<String?> pickFile({
    String dialogTitle = 'Choose File',
    FileType type = FileType.any,
    List<String>? allowedExtensions,
  }) async {
    if (Platform.isLinux) {
      try {
        final path = await _channel.invokeMethod<String>('pickFile', {
          'title': dialogTitle,
          'isImage': type == FileType.image,
          'extensions': allowedExtensions ?? const <String>[],
        });
        return (path != null && path.isNotEmpty) ? path : null;
      } on MissingPluginException {
        // Fallback in tests or older runners.
      }
    }
    final picked = await FilePicker.pickFile(
      dialogTitle: dialogTitle,
      type: type,
      allowedExtensions: type == FileType.custom ? allowedExtensions : null,
    );
    return picked?.path;
  }

  static Future<String?> pickDirectory({
    String dialogTitle = 'Choose Folder',
  }) async {
    if (Platform.isLinux) {
      try {
        final path = await _channel.invokeMethod<String>('pickDirectory', {
          'title': dialogTitle,
        });
        return (path != null && path.isNotEmpty) ? path : null;
      } on MissingPluginException {
        // Fallback below.
      }
    }
    final uri = await FilePicker.pickDirectory(dialogTitle: dialogTitle);
    return uri?.toFilePath();
  }

  static Future<Uri?> saveFile({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (Platform.isLinux) {
      try {
        final path = await _channel.invokeMethod<String>('saveFile', {
          'title': dialogTitle,
          'fileName': fileName,
        });
        if (path == null || path.isEmpty) return null;
        await File(path).writeAsBytes(bytes);
        return Uri.file(path);
      } on MissingPluginException {
        // Fallback below.
      }
    }
    return FilePicker.saveFile(
      dialogTitle: dialogTitle,
      fileName: fileName,
      bytes: bytes,
    );
  }
}
