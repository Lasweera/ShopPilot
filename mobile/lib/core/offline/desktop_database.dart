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
    return;
  }
  if (!Platform.isWindows && !Platform.isLinux) return;
  // The desktop default is relative to wherever the app was started from.
  final home = Platform.environment[Platform.isWindows ? 'APPDATA' : 'HOME'];
  if (home == null) return;
  final folder = Directory(join(home, Platform.isWindows ? 'XpertPOS' : '.xpertpos'));
  await folder.create(recursive: true);
  await databaseFactory.setDatabasesPath(folder.path);
}
