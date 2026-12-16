import 'xlsx.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'browser_files_io.dart' if (dart.library.js_interop) 'browser_files_web.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Reads comma or tab separated text, with quoted cells. Rows of blank cells are skipped.
List<List<String>> parseTable(String text) {
  // Cells copied out of a spreadsheet arrive tab separated.
  final separator = text.split('\n').first.contains('\t') ? '\t' : ',';
  final rows = <List<String>>[];
  var row = <String>[];
  var cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString().trim());
    cell = StringBuffer();
  }

  void endRow() {
    endCell();
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == separator) {
      endCell();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  endRow();
  return rows;
}

String toCsv(List<List<Object?>> rows) => rows.map((r) => r.map((v) {
      var s = v?.toString() ?? '';
      // A spreadsheet would run a cell that starts like a formula.
      if (v is String && s.startsWith(RegExp(r'[=+\-@]'))) s = "'$s";
      return s.contains(RegExp(r'[",\n\t]')) ? '"${s.replaceAll('"', '""')}"' : s;
    }).join(',')).join('\r\n');

/// Puts a file in Downloads. Returns its path, or null if it can't be written.
Future<String?> saveToDownloads(String name, String extension, List<int> bytes) async {
  if (kIsWeb) return saveInBrowser('$name.$extension', bytes) ? '$name.$extension' : null;
  final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  final folder = Platform.isAndroid
      ? '/storage/emulated/0/Download'
      : (Platform.isWindows || Platform.isMacOS || Platform.isLinux) && home != null
          ? '$home${Platform.pathSeparator}Downloads'
          : null;
  if (folder == null) return null;
  try {
    final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
    final file = File('$folder${Platform.pathSeparator}$name-$stamp.$extension');
    await file.writeAsBytes(bytes);
    return file.path;
  } on FileSystemException {
    return null;
  }
}

/// Saves the rows as a spreadsheet file, or copies them where files can't be saved.
Future<void> exportCsv(BuildContext context, String name, List<List<Object?>> rows) async {
  final messenger = ScaffoldMessenger.of(context);
  final csv = toCsv(rows);
  // The marker at the front lets Excel read non-English text correctly.
  final path = await saveToDownloads(name, 'csv', utf8.encode('\uFEFF$csv'));
  if (path != null) {
    messenger.showSnackBar(SnackBar(content: Text('Saved to $path')));
    return;
  }
  await Clipboard.setData(ClipboardData(text: csv));
  messenger.showSnackBar(const SnackBar(content: Text('Copied. Paste it into a spreadsheet.')));
}

/// Saves the rows as an Excel file (.xlsx), keeping numbers as numbers.
Future<void> exportXlsx(BuildContext context, String name, List<List<Object?>> rows, {String sheetName = 'Sheet1'}) async {
  final messenger = ScaffoldMessenger.of(context);
  final path = await saveToDownloads(name, 'xlsx', buildXlsx(rows, sheetName: sheetName));
  messenger.showSnackBar(SnackBar(content: Text(path != null ? 'Saved to $path' : 'This device would not let the file be saved. Export it on a computer.')));
}

Future<void> savePdf(BuildContext context, String name, List<int> bytes) async {
  final messenger = ScaffoldMessenger.of(context);
  final path = await saveToDownloads(name, 'pdf', bytes);
  messenger.showSnackBar(SnackBar(content: Text(path != null ? 'Saved to $path' : 'This device would not let the file be saved. Export it on a computer.')));
}
