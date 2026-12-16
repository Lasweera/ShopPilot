import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Speech is heard by the phone's own recogniser, so no extra permission or
/// package is needed. Computers have their own dictation (Windows key + H).
bool get canListen => !kIsWeb && Platform.isAndroid;

/// What was said, or null if the person cancelled.
Future<String?> listen(String language) => const MethodChannel('shoppilot/voice').invokeMethod<String>('listen', {'language': language});
