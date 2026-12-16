import 'dart:typed_data';
import 'pdf.dart';

/// Code 128 bar widths for symbol values 0..105, then the stop pattern.
const _patterns = [
  '212222', '222122', '222221', '121223', '121322', '131222', '122213', '122312', '132212', '221213', //
  '221312', '231212', '112232', '122132', '122231', '113222', '123122', '123221', '223211', '221132',
  '221231', '213212', '223112', '312131', '311222', '321122', '321221', '312212', '322112', '322211',
  '212123', '212321', '232121', '111323', '131123', '131321', '112313', '132113', '132311', '211313',
  '231113', '231311', '112133', '112331', '132131', '113123', '113321', '133121', '313121', '211331',
  '231131', '213113', '213311', '213131', '311123', '311321', '331121', '312113', '312311', '332111',
  '314111', '221411', '431111', '111224', '111422', '121124', '121421', '141122', '141221', '112214',
  '112412', '122114', '122411', '142112', '142211', '241211', '221114', '413111', '241112', '134111',
  '111242', '121142', '121241', '114212', '124112', '124211', '411212', '421112', '421211', '212141',
  '214121', '412121', '111143', '111341', '131141', '114113', '114311', '411113', '411311', '113141',
  '114131', '311141', '411131', '211412', '211214', '211232', '2331112',
];

/// Widths of alternating bars and spaces (bar first) for set B, or null when
/// the text has characters a barcode can't hold.
List<int>? code128(String text) {
  if (text.isEmpty || text.codeUnits.any((c) => c < 32 || c > 126)) return null;
  final values = [104, for (final c in text.codeUnits) c - 32];
  var check = values.first;
  for (var i = 1; i < values.length; i++) {
    check += i * values[i];
  }
  return [for (final v in [...values, check % 103, 106]) ..._patterns[v].split('').map(int.parse)];
}

class Label {
  final String name;
  final String? code;
  final String? price;
  const Label(this.name, {this.code, this.price});
}

/// Labels on A4 sheets, three across and eight down.
/// Paper and label sizes a shop can print on. Sizes are in points (72 to the inch).
enum LabelSize {
  a4x24('A4 sheet, 24 labels', 595, 842, 3, 8),
  a4x14('A4 sheet, 14 large labels', 595, 842, 2, 7),
  a4x40('A4 sheet, 40 small labels', 595, 842, 4, 10),
  roll50x30('Label printer, 50 x 30 mm', 141.7, 85, 1, 1),
  roll40x25('Label printer, 40 x 25 mm', 113.4, 70.9, 1, 1);

  final String title;
  final double pageWidth, pageHeight;
  final int columns, rows;
  const LabelSize(this.title, this.pageWidth, this.pageHeight, this.columns, this.rows);
}

Uint8List labelsPdf(List<Label> labels, [LabelSize size = LabelSize.a4x24]) {
  final pdf = Pdf(width: size.pageWidth, height: size.pageHeight);
  final columns = size.columns, rows = size.rows;
  final width = size.pageWidth / columns, height = size.pageHeight / rows;
  // Everything was drawn for a label this tall; other sizes scale from it.
  final k = height / (842 / 8);
  for (var i = 0; i < labels.length; i++) {
    if (i > 0 && i % (columns * rows) == 0) pdf.newPage();
    final label = labels[i];
    final x = (i % columns) * width, y = (i ~/ columns % rows) * height;
    void centred(String text, double top, double size, {bool bold = false}) {
      final most = ((width - 16 * k) / (size * 0.6)).floor();
      final shown = text.length > most ? text.substring(0, most) : text;
      pdf.text(x + (width - Pdf.textWidth(shown, size)) / 2, y + top, shown, size: size, bold: bold);
    }

    centred(label.name, 14 * k, 9 * k, bold: true);
    final bars = label.code == null ? null : code128(label.code!);
    if (bars != null) {
      final modules = bars.fold<int>(0, (a, b) => a + b);
      // Narrow enough to fit, never wider than scanners need.
      final unit = ((width - 24 * k) / modules).clamp(0.0, 1.2);
      var at = x + (width - modules * unit) / 2;
      for (var b = 0; b < bars.length; b++) {
        if (b.isEven) pdf.rect(at, y + 30 * k, bars[b] * unit, 32 * k);
        at += bars[b] * unit;
      }
      centred(label.code!, 66 * k, 8 * k);
    }
    if (label.price != null) centred(label.price!, 82 * k, 12 * k, bold: true);
  }
  return pdf.build();
}
