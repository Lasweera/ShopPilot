import 'numbers.dart';
import '../i18n.dart';

class InventoryBatch {
  final String id;
  final String itemId;
  final String itemName;
  final String batchNumber;
  final double purchasePrice;
  final double salesPrice;
  final double stock;
  final DateTime? expireDate;
  /// Where it is kept, when the owner has said.
  final String? locationId;
  final String? locationName;

  InventoryBatch({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.batchNumber,
    required this.purchasePrice,
    required this.salesPrice,
    required this.stock,
    this.expireDate,
    this.locationId,
    this.locationName,
  });

  factory InventoryBatch.fromJson(Map<String, dynamic> json) => InventoryBatch(
        // The low-stock report sends one row per item, without batch details.
        id: json['id'] ?? json['itemId'],
        itemId: json['itemId'],
        itemName: json['item']?['name'] ?? json['itemName'] ?? tr('Unknown item'),
        batchNumber: json['batchNumber'] ?? '',
        purchasePrice: toNum(json['purchasePrice']),
        salesPrice: toNum(json['salesPrice']),
        stock: toNum(json['stock']),
        expireDate: json['expireDate'] != null ? DateTime.tryParse(json['expireDate']) : null,
        locationId: json['location']?['id'],
        locationName: json['location']?['name'],
      );

  bool get isLowStock => stock <= 10;
  bool get isExpiringSoon => expireDate != null && expireDate!.difference(DateTime.now()).inDays <= 7 && expireDate!.isAfter(DateTime.now());
}
