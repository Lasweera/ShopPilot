import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:shoppilot/core/offline/local_database.dart';

const _key = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

Future<Uint8List> _head(String path) async => Uint8List.fromList(await File(path).openRead(0, 16).first);
bool _looksPlain(Uint8List b) => String.fromCharCodes(b.sublist(0, 15)) == 'SQLite format 3';

void main() {
  late String path;

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('enc');
    await databaseFactory.setDatabasesPath(dir.path);
    path = join(dir.path, 'shoppilot.db');
    LocalDatabase.keyProvider = () async => _key;
    await LocalDatabase.closeForTest();
  });

  tearDown(() async {
    await LocalDatabase.closeForTest();
    LocalDatabase.keyProvider = () async => null;
  });

  test('a new database is encrypted on disk and still works', () async {
    await LocalDatabase.setCache('hello', 'secret shop data');
    expect(await LocalDatabase.getCache('hello'), 'secret shop data');
    await LocalDatabase.closeForTest();
    expect(_looksPlain(await _head(path)), isFalse, reason: 'the file must not start with the plain SQLite header');
    final bytes = await File(path).readAsBytes();
    expect(String.fromCharCodes(bytes).contains('secret shop data'), isFalse, reason: 'the data must not be readable in the file');
    // Reopening with the same key reads it back.
    expect(await LocalDatabase.getCache('hello'), 'secret shop data');
  });

  test('a database made before encryption is locked in place and keeps everything', () async {
    LocalDatabase.keyProvider = () async => null;
    await LocalDatabase.setCache('old', 'sale waiting to sync');
    await LocalDatabase.enqueue(id: 'o1', type: 'CREATE_SALE', payload: {'total': 10});
    await LocalDatabase.closeForTest();
    expect(_looksPlain(await _head(path)), isTrue);

    LocalDatabase.keyProvider = () async => _key;
    expect(await LocalDatabase.getCache('old'), 'sale waiting to sync');
    expect(await LocalDatabase.readOutbox(), hasLength(1));
    await LocalDatabase.closeForTest();
    expect(_looksPlain(await _head(path)), isFalse);
    expect(String.fromCharCodes(await File(path).readAsBytes()).contains('sale waiting to sync'), isFalse);
  });

  test('with the wrong key the file is kept aside and a fresh database starts', () async {
    await LocalDatabase.setCache('k', 'v');
    await LocalDatabase.closeForTest();
    LocalDatabase.keyProvider = () async => 'ff' * 32;
    expect(await LocalDatabase.getCache('k'), isNull);
    await LocalDatabase.setCache('k2', 'v2');
    expect(await LocalDatabase.getCache('k2'), 'v2');
    final kept = Directory(dirname(path)).listSync().where((f) => basename(f.path).contains('unreadable')).toList();
    expect(kept, hasLength(1), reason: 'the old file is not deleted');
  });
}
