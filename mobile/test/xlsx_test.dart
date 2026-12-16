import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/xlsx.dart';

void main() {
  test('an xlsx file is a valid zip with the rows in it', () async {
    final bytes = buildXlsx([
      ['Sales <report> & "more"', 'Total'],
      ['Tea', 12.5],
      ['සිංහල', 3],
      [null, ''],
    ], sheetName: 'Sales: day/1');
    final dir = await Directory.systemTemp.createTemp('xlsx');
    final file = File('${dir.path}/t.xlsx')..writeAsBytesSync(bytes);
    // Python's zipfile checks every entry's checksum and the XML must parse.
    final r = await Process.run('python', [
      '-I',
      '-c',
      'import zipfile,sys,xml.dom.minidom as m\n'
          'z=zipfile.ZipFile(sys.argv[1]); assert z.testzip() is None\n'
          'names=sorted(z.namelist()); print(",".join(names))\n'
          'for n in names: m.parseString(z.read(n))\n'
          's=z.read("xl/worksheets/sheet1.xml").decode(); print("12.5" in s, "සිංහල" in s, "&lt;report&gt;" in s)\n'
          'print(m.parseString(z.read("xl/workbook.xml")).getElementsByTagName("sheet")[0].getAttribute("name"))',
      file.path
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final lines = (r.stdout as String).trim().split(RegExp(r'\r?\n'));
    expect(lines[0], '[Content_Types].xml,_rels/.rels,xl/_rels/workbook.xml.rels,xl/workbook.xml,xl/worksheets/sheet1.xml');
    expect(lines[1], 'True True True');
    expect(lines[2], 'Sales  day 1');
    await dir.delete(recursive: true);
  });
}
