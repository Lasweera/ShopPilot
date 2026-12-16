/// Picks where the local database lives: a file on phones and computers, IndexedDB in a browser.
export 'desktop_database_io.dart' if (dart.library.js_interop) 'desktop_database_web.dart';
