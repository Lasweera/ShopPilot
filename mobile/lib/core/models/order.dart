import 'item.dart';

// A line in the cart, before the order is created on the server.
class CartLine {
  final Item item;
  double quantity;
  CartLine({required this.item, this.quantity = 1});

  double get total => item.basePrice * quantity;
}

class OrderResult {
  final String id;
  final double subtotal;
  final double total;

  OrderResult({required this.id, required this.subtotal, required this.total});

  factory OrderResult.fromJson(Map<String, dynamic> json) => OrderResult(
        id: json['id'],
        subtotal: double.parse(json['subtotal'].toString()),
        total: double.parse(json['total'].toString()),
      );
}

// A row in the Transactions list (a completed Order, before drilling
// into its full receipt).
class OrderSummary {
  final String id;
  final double total;
  final DateTime createdAt;
  final String? tableLabel;
  final int itemCount;
  final double refunded;
  /// Everything worth searching a past sale by.
  final String words;

  OrderSummary({required this.id, required this.total, required this.createdAt, this.tableLabel, required this.itemCount, this.refunded = 0, this.words = ''});

  factory OrderSummary.fromJson(Map<String, dynamic> json) => OrderSummary(
        id: json['id'],
        total: double.parse(json['total'].toString()),
        createdAt: DateTime.parse(json['createdAt']),
        tableLabel: json['tableLabel'],
        itemCount: (json['items'] as List?)?.length ?? 0,
        words: [
          json['sale']?['invoiceNumber'],
          json['customer']?['name'],
          json['staff']?['name'],
          for (final i in (json['items'] as List?) ?? []) i['item']?['name'] ?? i['name'],
        ].whereType<String>().join(' '),
        refunded: ((json['sale']?['returns'] as List?) ?? []).fold(0.0, (sum, r) => sum + double.parse(r['total'].toString())),
      );
}
