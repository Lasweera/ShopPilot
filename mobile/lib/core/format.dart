/// How this shop likes dates and amounts written. Set from the shop's settings when they load.
class AppFormat {
  static String dateOrder = 'YMD'; // YMD, DMY or MDY
  static bool commas = false;

  static String date(DateTime d) {
    final t = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return switch (dateOrder) {
      'DMY' => '${two(t.day)}/${two(t.month)}/${t.year}',
      'MDY' => '${two(t.month)}/${two(t.day)}/${t.year}',
      _ => '${t.year}-${two(t.month)}-${two(t.day)}',
    };
  }

  static String dateTime(DateTime d) {
    final t = d.toLocal();
    return '${date(t)}  ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  /// For showing only. Never put this into a field that is read back as a number.
  static String money(num value) {
    final plain = value.toStringAsFixed(2);
    if (!commas) return plain;
    final dot = plain.indexOf('.');
    return plain.substring(0, dot).replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',') + plain.substring(dot);
  }
}
