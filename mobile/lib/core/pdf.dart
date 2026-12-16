import 'dart:typed_data';

/// Just enough PDF for reports and labels: text in the built-in Courier font and
/// filled rectangles. Sizes are in points, measured from the top left.
class Pdf {
  final double width;
  final double height;
  final List<StringBuffer> _pages = [];

  /// A4 unless told otherwise.
  Pdf({this.width = 595, this.height = 842}) {
    newPage();
  }

  int get pageCount => _pages.length;

  void newPage() => _pages.add(StringBuffer());

  /// Courier is 0.6 of its size wide, whatever the letter.
  static double textWidth(String text, double size) => text.length * size * 0.6;

  /// The built-in font only has Latin letters.
  static String _safe(String text) =>
      String.fromCharCodes(text.codeUnits.map((c) => c >= 32 && c < 127 || c >= 160 && c <= 255 ? c : 63)).replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');

  void text(double x, double y, String value, {double size = 10, bool bold = false}) =>
      _pages.last.writeln('BT /${bold ? 'B' : 'R'} $size Tf ${x.toStringAsFixed(2)} ${(height - y - size).toStringAsFixed(2)} Td (${_safe(value)}) Tj ET');

  void rect(double x, double y, double w, double h) =>
      _pages.last.writeln('${x.toStringAsFixed(2)} ${(height - y - h).toStringAsFixed(2)} ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)} re f');

  Uint8List build() {
    final objects = <String>[
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Count ${_pages.length} /Kids [${[for (var i = 0; i < _pages.length; i++) '${5 + i * 2} 0 R'].join(' ')}] >>',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>',
      '<< /Type /Font /Subtype /Type1 /BaseFont /Courier-Bold /Encoding /WinAnsiEncoding >>',
    ];
    for (var i = 0; i < _pages.length; i++) {
      final content = _pages[i].toString();
      objects.add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $width $height] /Resources << /Font << /R 3 0 R /B 4 0 R >> >> /Contents ${6 + i * 2} 0 R >>');
      objects.add('<< /Length ${content.length} >>\nstream\n${content}endstream');
    }
    // Every character is one byte, so lengths double as byte offsets.
    final out = StringBuffer('%PDF-1.4\n');
    final offsets = <int>[];
    for (var i = 0; i < objects.length; i++) {
      offsets.add(out.length);
      out.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
    }
    final xref = out.length;
    out.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
    for (final o in offsets) {
      out.write('${o.toString().padLeft(10, '0')} 00000 n \n');
    }
    out.write('trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF');
    return Uint8List.fromList(out.toString().codeUnits);
  }
}

/// A title, some lines above, and a table that runs onto as many pages as needed.
Uint8List tablePdf(String title, List<String> lead, List<String> header, List<List<String>> rows) {
  final pdf = Pdf();
  const margin = 36.0, size = 9.0, line = 13.0;
  var y = margin;
  pdf.text(margin, y, title, size: 16, bold: true);
  y += 26;
  for (final l in lead) {
    pdf.text(margin, y, l, size: size);
    y += line;
  }
  y += 8;
  if (header.isEmpty) return pdf.build();

  // Share the width by how long each column's contents are.
  final room = ((pdf.width - margin * 2) / (size * 0.6)).floor() - (header.length - 1);
  final wanted = [
    for (var i = 0; i < header.length; i++) rows.fold<int>(header[i].length, (n, r) => r[i].length > n ? r[i].length : n),
  ];
  final total = wanted.fold<int>(0, (a, b) => a + b);
  final widths = total <= room ? wanted : [for (final w in wanted) (w * room / total).floor().clamp(4, w > 4 ? w : 4)];

  String row(List<String> cells) => [
        for (var i = 0; i < cells.length; i++)
          () {
            final c = cells[i].length > widths[i] ? cells[i].substring(0, widths[i]) : cells[i];
            // Words to the left, numbers to the right.
            return i == 0 ? c.padRight(widths[i]) : c.padLeft(widths[i]);
          }(),
      ].join(' ');

  void head() {
    pdf.text(margin, y, row(header), size: size, bold: true);
    y += line;
    pdf.rect(margin, y - 2, pdf.width - margin * 2, 0.5);
    y += 3;
  }

  head();
  for (final r in rows) {
    if (y > pdf.height - margin - line) {
      pdf.newPage();
      y = margin;
      head();
    }
    pdf.text(margin, y, row(r), size: size);
    y += line;
  }
  return pdf.build();
}
