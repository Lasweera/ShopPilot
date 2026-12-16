import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// In a browser the database is SQLite compiled to WebAssembly (web/sqlite3.wasm), saved in IndexedDB.
/// It runs on the page itself, so no separate worker script has to be built or served.
Future<void> setUpDesktopDatabase() async {
  databaseFactory = databaseFactoryFfiWebNoWebWorker;
}
