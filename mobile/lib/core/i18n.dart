import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'i18n_si.dart';
import 'i18n_ta.dart';

/// The languages the app can be shown in, each named in itself.
const appLanguages = {'en': 'English', 'si': 'සිංහල', 'ta': 'தமிழ்'};

/// Chosen on each device, not for the whole business.
final appLanguage = ValueNotifier<String>('en');

const _key = 'language';

Future<void> loadLanguage() async {
  try {
    final saved = await const FlutterSecureStorage().read(key: _key);
    if (appLanguages.containsKey(saved)) appLanguage.value = saved!;
  } catch (_) {
    // Stays in English.
  }
}

Future<void> setLanguage(String code) async {
  appLanguage.value = code;
  try {
    await const FlutterSecureStorage().write(key: _key, value: code);
  } catch (_) {}
}

/// The text in the chosen language, or the English given if there is none.
/// {0}, {1} and so on are replaced by [args].
String tr(String english, [List<Object?> args = const []]) {
  var text = switch (_english ? 'en' : appLanguage.value) { 'si' => sinhala[english], 'ta' => tamil[english], _ => null } ?? (english == 'Change due' ? 'Change' : english);
  for (var i = 0; i < args.length; i++) {
    text = text.replaceAll('{$i}', '${args[i]}');
  }
  return text;
}

var _english = false;

/// For what can only be written in English, such as a PDF.
T inEnglish<T>(T Function() build) {
  _english = true;
  try {
    return build();
  } finally {
    _english = false;
  }
}

/// Draws every screen again, including the parts that would not otherwise change.
void redrawAll(BuildContext context) {
  void mark(Element element) {
    element.markNeedsBuild();
    element.visitChildren(mark);
  }

  (context as Element).visitChildren(mark);
}
