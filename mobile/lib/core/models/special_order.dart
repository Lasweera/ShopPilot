import 'numbers.dart';

/// Goods a customer asked the shop to get or keep for them.
class SpecialOrder {
  final String id;
  final int number;
  final String status; // OPEN, ORDERED, READY, COLLECTED or CANCELLED
  final String customerName;
  final String? customerPhone;
  final DateTime? expectedAt;
  final String? note;
  final List<({String name, double quantity, double unitPrice})> lines;
  final double total;
  final double deposit;
  final double due;

  SpecialOrder({required this.id, required this.number, required this.status, required this.customerName, this.customerPhone, this.expectedAt, this.note, this.lines = const [], this.total = 0, this.deposit = 0, this.due = 0});

  bool get active => status != 'COLLECTED' && status != 'CANCELLED';

  factory SpecialOrder.fromJson(Map<String, dynamic> j) => SpecialOrder(
        id: j['id'],
        number: j['number'],
        status: j['status'],
        customerName: j['customerName'] ?? '',
        customerPhone: j['customerPhone'],
        expectedAt: j['expectedAt'] == null ? null : DateTime.parse(j['expectedAt']),
        note: j['note'],
        lines: [for (final l in j['lines'] as List) (name: '${l['name']}', quantity: toNum(l['quantity']), unitPrice: toNum(l['unitPrice']))],
        total: toNum(j['total']),
        deposit: toNum(j['deposit']),
        due: toNum(j['due']),
      );
}
