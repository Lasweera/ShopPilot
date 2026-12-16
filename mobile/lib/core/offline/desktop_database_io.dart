import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi, sqfliteFfiInit;

/// Every platform opens its database through the same encrypted SQLite, so what is stored
/// on the device is unreadable without the key. Call before the first query.
Future<void> setUpDesktopDatabase() async {
  // On a phone the usual place for databases is asked for before the switch.
  final phonePath = Platform.isAndroid || Platform.isIOS ? await getDatabasesPath() : null;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  if (phonePath != null) {
    await databaseFactory.setDatabasesPath(phonePath);
    await _bringOverOldDatabase(phonePath, phonePath);
    return;
  }
  if (!Platform.isWindows && !Platform.isLinux) return;
  // The desktop default is relative to wherever the app was started from.
  final home = Platform.environment[Platform.isWindows ? 'APPDATA' : 'HOME'];
  if (home == null) return;
  final folder = Directory(join(home, Platform.isWindows ? 'ShopPilot' : '.shoppilot'));
  await folder.create(recursive: true);
  await databaseFactory.setDatabasesPath(folder.path);
  await _bringOverOldDatabase(join(home, Platform.isWindows ? 'XpertPOS' : '.xpertpos'), folder.path);
}

/// Versions from before the app was renamed kept their data under the old name. Copied once,
/// so unsent sales survive the update; the old files are left where they are.
Future<void> _bringOverOldDatabase(String from, String to) async {
  final target = join(to, 'shoppilot.db');
  final source = join(from, 'xpertpos.db');
  if (await File(target).exists() || !await File(source).exists()) return;
  // The main file goes last: its presence is what marks the copy as finished.
  for (final suffix in ['-wal', '-journal', '']) {
    final file = File('$source$suffix');
    if (await file.exists()) await file.copy('$target$suffix');
  }
}
