// Quantities can be parts of a unit (1.25 kg), kept to 3 decimals.

double toNum(Object? v, [double otherwise = 0]) => v == null ? otherwise : double.tryParse(v.toString()) ?? otherwise;

double roundQty(double v) => (v * 1000).round() / 1000;

/// 3 rather than 3.0, and 1.25 as it is.
String fmtQty(num v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');

/// Whole quantities are sent as whole numbers.
num jsonQty(double v) => v == v.roundToDouble() ? v.round() : roundQty(v);

const fractionalUnits = ['kg', 'g', 'l', 'ml', 'm'];
const units = ['pc', 'pack', 'box', 'dozen', 'pair', 'set', ...fractionalUnits];
