import 'dart:io';
import 'package:flutter/services.dart';

/// Speech is heard by the phone's own recogniser, so no extra permission or
/// package is needed. Computers have their own dictation (Windows key + H).
bool get canListen => Platform.isAndroid;

/// What was said, or null if the person cancelled.
Future<String?> listen(String language) => const MethodChannel('xpertpos/voice').invokeMethod<String>('listen', {'language': language});
