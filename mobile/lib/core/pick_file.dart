import 'dart:io';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';

/// Android uses the system's own file chooser (see MainActivity); computers use
/// theirs. There is no iOS project.
bool get canPickFile => !Platform.isIOS;

/// The chosen file's bytes, or null if nothing was chosen. On Android a file
/// longer than [maxBytes] comes back one chunk over, so the caller can tell.
Future<Uint8List?> pickFile({required String label, required String extension, required String mimeType, required int maxBytes}) async {
  if (Platform.isAndroid) {
    // Android often doesn't know a .json file's type, so anything may be chosen.
    return const MethodChannel('xpertpos/files').invokeMethod<Uint8List>('pick', {'type': extension == 'json' ? '*/*' : mimeType, 'max': maxBytes});
  }
  final file = await FileSelectorPlatform.instance.openFile(acceptedTypeGroups: [
    XTypeGroup(label: label, extensions: [extension], mimeTypes: [mimeType]),
  ]);
  return file?.readAsBytes();
}

Future<Uint8List?> pickPdf() => pickFile(label: 'PDF', extension: 'pdf', mimeType: 'application/pdf', maxBytes: 3000000);
