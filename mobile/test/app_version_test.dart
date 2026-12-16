import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/api/api_config.dart';
import 'package:shoppilot/core/api/api_exception.dart';

void main() {
  test('the version sent to the server is the one in pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(ApiConfig.appVersion, line.split(':')[1].trim().split('+').first);
  });

  test('being told to update keeps queued work for later', () {
    expect(ApiException(426, 'update').isRetryable, isTrue);
  });
}
