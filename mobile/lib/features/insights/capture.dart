import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:typed_data';
import '../../core/pick_file.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/i18n.dart';

/// Takes a photo of a document and has the server read it. Null if the person
/// backed out or it failed; they are told why. Nothing is saved by reading.
Future<({String photo, Map data})?> captureDocument(BuildContext context, String kind, {bool pdf = false}) async {
  final api = context.read<ApiClient>();
  final messenger = ScaffoldMessenger.of(context);
  void say(String message) => messenger.showSnackBar(SnackBar(content: Text(message)));
  try {
    final Uint8List bytes;
    final String type;
    if (pdf) {
      final file = await pickPdf();
      if (file == null) return null;
      bytes = file;
      type = 'application/pdf';
    } else {
      // A phone has a camera; a computer picks a file.
      final source = !kIsWeb && (Platform.isAndroid || Platform.isIOS) ? ImageSource.camera : ImageSource.gallery;
      final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, maxHeight: 2000, imageQuality: 75);
      if (file == null) return null;
      bytes = await file.readAsBytes();
      type = file.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
    }
    if (bytes.length > 3000000) {
      say(tr('That file is too large. It must be under 3 MB.'));
      return null;
    }
    final photo = base64Encode(bytes);
    say(pdf ? tr('Reading the PDF…') : tr('Reading the picture…'));
    final data = await api.post('/capture/$kind', body: {'data': photo, 'mediaType': type}) as Map;
    messenger.hideCurrentSnackBar();
    return (photo: photo, data: data);
  } catch (e) {
    messenger.hideCurrentSnackBar();
    say(e is ApiException ? e.message : tr('Could not open or read the file. Reading needs a connection.'));
    return null;
  }
}
