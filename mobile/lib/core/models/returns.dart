import 'numbers.dart';
import '../i18n.dart';
// What the server says about returns on a sale, and lines of the stock ledger.

double _money(Object? v) => double.parse((v ?? 0).toString());
double roundMoney(double v) => (v * 100).round() / 100;

class ReturnableLine {
  final String orderItemId;
  final String name;
  final double quantity; // sold
  final double returned;
  final double refundableAmount; // what the customer paid for the whole line
  final bool stocked; // false for a custom item

  ReturnableLine({required this.orderItemId, required this.name, required this.quantity, required this.returned, required this.refundableAmount, this.stocked = true});

  double get left => quantity - returned;

  /// Money back for [units] more of this line.
  double refundFor(double units) => roundMoney(roundMoney(refundableAmount * (returned + units) / quantity) - roundMoney(refundableAmount * returned / quantity));

  factory ReturnableLine.fromJson(Map<String, dynamic> j) => ReturnableLine(
        orderItemId: j['orderItemId'],
        name: j['name'] ?? tr('Item'),
        quantity: toNum(j['quantity']),
        returned: toNum(j['returned']),
        refundableAmount: _money(j['refundableAmount']),
        stocked: j['stocked'] ?? true,
      );
}

class PastReturn {
  final double total;
  final String reason;
  final String refundMethod;
  final String? userName;
  final DateTime createdAt;

  PastReturn({required this.total, required this.reason, required this.refundMethod, this.userName, required this.createdAt});

  factory PastReturn.fromJson(Map<String, dynamic> j) => PastReturn(
        total: _money(j['total']),
        reason: j['reason'],
        refundMethod: j['refundMethod'],
        userName: j['userName'],
        createdAt: DateTime.parse(j['createdAt']),
      );
}

class ReturnableSale {
  final double total;
  final double refunded;
  final List<ReturnableLine> lines;
  final List<PastReturn> returns;
  final double onAccount; // still owed for this sale
  final bool hasCustomer; // only they can hold store credit

  ReturnableSale({required this.total, required this.refunded, required this.lines, required this.returns, this.onAccount = 0, this.hasCustomer = false});

  /// The refund for the chosen units. Returning everything left gives back
  /// exactly what is left of the bill, as the server does.
  double refundFor(Map<String, double> chosen) {
    if (lines.every((l) => (chosen[l.orderItemId] ?? 0) == l.left)) return roundMoney(total - refunded);
    return roundMoney(lines.fold(0, (sum, l) => sum + l.refundFor(chosen[l.orderItemId] ?? 0)));
  }

  factory ReturnableSale.fromJson(Map<String, dynamic> j) => ReturnableSale(
        total: _money(j['total']),
        refunded: _money(j['refunded']),
        onAccount: _money(j['onAccount']),
        hasCustomer: j['hasCustomer'] ?? false,
        lines: [for (final l in j['lines'] as List) ReturnableLine.fromJson(Map<String, dynamic>.from(l))],
        returns: [for (final r in j['returns'] as List) PastReturn.fromJson(Map<String, dynamic>.from(r))],
      );
}

const movementLabels = {
  'SALE': 'Sale',
  'RETURN': 'Return',
  'PURCHASE': 'Purchase',
  'OPENING': 'Stock added',
  'ADJUSTMENT': 'Correction',
  'COUNT': 'Stock count',
  'DAMAGE': 'Damaged',
  'LOSS': 'Lost',
  'WASTAGE': 'Wasted',
};

class StockMovement {
  final String itemName;
  final String batchNumber;
  final String type;
  final double quantity;
  final String? reason;
  final String? userName;
  final String? deviceName;
  final DateTime createdAt;

  StockMovement({required this.itemName, required this.batchNumber, required this.type, required this.quantity, this.reason, this.userName, this.deviceName, required this.createdAt});

  String get change => quantity > 0 ? '+${fmtQty(quantity)}' : fmtQty(quantity);
  String get label => tr(movementLabels[type] ?? type);

  factory StockMovement.fromJson(Map<String, dynamic> j) => StockMovement(
        itemName: j['itemName'] ?? tr('Item'),
        batchNumber: j['batchNumber'] ?? '',
        type: j['type'],
        quantity: toNum(j['quantity']),
        reason: j['reason'],
        userName: j['userName'], deviceName: j['deviceName'],
        createdAt: DateTime.parse(j['createdAt']),
      );
}
