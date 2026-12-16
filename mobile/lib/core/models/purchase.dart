import '../i18n.dart';

class Purchase {
  final String id;
  final String supplierName;
  final double totalAmount;
  final DateTime createdAt;
  final int itemCount;

  Purchase({
    required this.id,
    required this.supplierName,
    required this.totalAmount,
    required this.createdAt,
    required this.itemCount,
  });

  factory Purchase.fromJson(Map<String, dynamic> json) => Purchase(
        id: json['id'],
        supplierName: json['supplier']?['name'] ?? tr('Unknown supplier'),
        totalAmount: double.parse(json['totalAmount'].toString()),
        createdAt: DateTime.parse(json['createdAt']),
        itemCount: (json['items'] as List?)?.length ?? 0,
      );
}
