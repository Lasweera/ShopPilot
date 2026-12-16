import 'numbers.dart';
import '../i18n.dart';

const orderStatusLabels = {
  'DRAFT': 'Draft',
  'ORDERED': 'Ordered',
  'PARTIALLY_RECEIVED': 'Partially received',
  'RECEIVED': 'Received',
  'CANCELLED': 'Cancelled',
};

class OrderLine {
  final String itemId;
  final String name;
  final String unit;
  final bool trackSerial;
  final double quantity;
  final double received;
  final double unitCost;

  OrderLine({required this.itemId, required this.name, this.unit = 'pc', this.trackSerial = false, required this.quantity, this.received = 0, required this.unitCost});

  double get outstanding => roundQty(quantity - received > 0 ? quantity - received : 0);

  factory OrderLine.fromJson(Map<String, dynamic> j) => OrderLine(
        itemId: j['itemId'],
        name: j['item']?['name'] ?? tr('Item'),
        unit: j['item']?['unit'] ?? 'pc',
        trackSerial: j['item']?['trackSerial'] ?? false,
        quantity: toNum(j['quantity']),
        received: toNum(j['received']),
        unitCost: toNum(j['unitCost']),
      );
}

class PurchaseOrder {
  final String id;
  final int number;
  final String supplierId;
  final String supplierName;
  final String status;
  final String? note;
  final List<OrderLine> lines;
  final DateTime createdAt;

  PurchaseOrder({required this.id, required this.number, required this.supplierId, required this.supplierName, required this.status, this.note, required this.lines, required this.createdAt});

  double get total => lines.fold(0, (n, l) => n + l.quantity * l.unitCost);
  bool get awaitingGoods => status == 'ORDERED' || status == 'PARTIALLY_RECEIVED';

  factory PurchaseOrder.fromJson(Map<String, dynamic> j) => PurchaseOrder(
        id: j['id'],
        number: j['number'],
        supplierId: j['supplierId'],
        supplierName: j['supplier']?['name'] ?? tr('Supplier'),
        status: j['status'],
        note: j['note'],
        lines: [for (final l in j['lines'] as List) OrderLine.fromJson(Map<String, dynamic>.from(l))],
        createdAt: DateTime.parse(j['createdAt']),
      );
}
