import 'numbers.dart';
import '../i18n.dart';

class SaleLineItem {
  final String name;
  final double quantity;
  final double unitPrice;
  final double total; // after the line discount
  final double discount;

  final List<String> serials;

  SaleLineItem({required this.name, required this.quantity, required this.unitPrice, required this.total, this.discount = 0, this.serials = const []});

  factory SaleLineItem.fromJson(Map<String, dynamic> json) => SaleLineItem(
        name: json['item']?['name'] ?? json['name'] ?? tr('Item'),
        quantity: toNum(json['quantity']),
        serials: [for (final s in (json['serials'] as List?) ?? []) s as String],
        unitPrice: double.parse(json['unitPrice'].toString()),
        total: double.parse(json['total'].toString()),
        discount: double.parse((json['discount'] ?? 0).toString()),
      );
}

class SalePayment {
  final String method;
  final String? label; // the shop's own name for it
  final double amount;

  SalePayment({required this.method, required this.amount, this.label});

  factory SalePayment.fromJson(Map<String, dynamic> json) => SalePayment(
        method: json['method'],
        label: json['label'],
        amount: double.parse(json['amount'].toString()),
      );
}

class Sale {
  final String id;
  final String? orderId; // null until the sale has reached the server
  final double subtotal;
  final double discount;
  final double total;
  final double paidAmount;
  final double balance;
  final DateTime createdAt;
  final String orderType;
  final String? tableLabel;
  final List<SaleLineItem> items;
  final List<SalePayment> payments;
  final bool isPending; // true if this sale was created offline and hasn't synced yet
  final String? cashierName;
  final String? customerName;
  final double tax;
  final double rounding;
  final bool taxInclusive;
  final String? invoiceNumber; // given by the server

  Sale({
    required this.id,
    this.orderId,
    required this.subtotal,
    required this.discount,
    required this.total,
    required this.paidAmount,
    required this.balance,
    required this.createdAt,
    required this.orderType,
    this.tableLabel,
    required this.items,
    required this.payments,
    this.isPending = false,
    this.cashierName,
    this.customerName,
    this.tax = 0,
    this.rounding = 0,
    this.taxInclusive = true,
    this.invoiceNumber,
  });

  // Matches what POST /orders/:id/checkout returns: a Sale with a
  // nested `order` object carrying items/orderType/tableLabel.
  factory Sale.fromJson(Map<String, dynamic> json) {
    final order = json['order'] as Map<String, dynamic>?;
    return Sale(
      id: json['id'],
      orderId: json['orderId'],
      subtotal: double.parse(json['subtotal'].toString()),
      discount: double.parse(json['discount'].toString()),
      total: double.parse(json['total'].toString()),
      paidAmount: double.parse(json['paidAmount'].toString()),
      balance: double.parse(json['balance'].toString()),
      createdAt: json['createdAt'] != null ? DateTime.parse(json['createdAt']) : DateTime.now(),
      orderType: order?['orderType'] ?? 'DINE_IN',
      tableLabel: order?['tableLabel'],
      cashierName: order?['staff']?['name'],
      customerName: order?['customer']?['name'],
      tax: toNum(json['tax']),
      rounding: toNum(json['rounding']),
      taxInclusive: json['taxInclusive'] ?? true,
      invoiceNumber: json['invoiceNumber'],
      items: ((order?['items'] as List?) ?? []).map((e) => SaleLineItem.fromJson(e)).toList(),
      payments: ((json['payments'] as List?) ?? []).map((e) => SalePayment.fromJson(e)).toList(),
    );
  }

  // Built entirely on-device when checkout happens with no connection -
  // see PosProvider's offline checkout path.
  factory Sale.fromLocalSale({
    required String id,
    required double subtotal,
    required double discount,
    required double total,
    required double paidAmount,
    required String orderType,
    String? tableLabel,
    required List<SaleLineItem> items,
    required List<SalePayment> payments,
    DateTime? createdAt,
    String? cashierName,
    String? customerName,
    double tax = 0,
    double rounding = 0,
    bool taxInclusive = true,
  }) {
    return Sale(
      id: id,
      subtotal: subtotal,
      discount: discount,
      total: total,
      paidAmount: paidAmount,
      balance: paidAmount - total,
      createdAt: createdAt ?? DateTime.now(),
      cashierName: cashierName,
      customerName: customerName,
      tax: tax,
      rounding: rounding,
      taxInclusive: taxInclusive,
      orderType: orderType,
      tableLabel: tableLabel,
      items: items,
      payments: payments,
      isPending: true,
    );
  }
}
