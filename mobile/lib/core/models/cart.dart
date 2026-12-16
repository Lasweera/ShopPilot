import 'dart:math' as math;
import 'item.dart';
import 'numbers.dart';

/// Money is shown, compared and sent to 2 decimals.
double roundMoney(double value) => (value * 100).round() / 100;

/// A percentage or fixed amount off a line or a whole bill.
class Discount {
  final bool isPercent;
  final double value;

  const Discount({required this.isPercent, required this.value});

  double amountOn(double base) => roundMoney(math.max(0, math.min(base, isPercent ? base * value / 100 : value)));

  String get label => isPercent ? '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2)}%' : value.toStringAsFixed(2);

  Map<String, dynamic> toJson() => {'isPercent': isPercent, 'value': value};

  static Discount? fromJson(Object? json) =>
      json is Map ? Discount(isPercent: json['isPercent'] as bool, value: (json['value'] as num).toDouble()) : null;
}

/// Who a sale is for, and what that changes about the price.
class SaleCustomer {
  final String id;
  final String name;
  final int discountPercent;
  final bool wholesale;
  final int points;

  /// How much more they may owe; null when there is no limit.
  final double? creditLeft;

  /// What the shop owes them, to spend on account.
  final double storeCredit;

  const SaleCustomer({required this.id, required this.name, this.discountPercent = 0, this.wholesale = false, this.points = 0, this.creditLeft, this.storeCredit = 0});

  /// The same sum the server does.
  double priceOf(Item item) {
    final base = wholesale && item.wholesalePrice != null && item.wholesalePrice! > 0 ? item.wholesalePrice! : item.basePrice;
    return roundMoney(base * (1 - discountPercent / 100));
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'discountPercent': discountPercent, 'wholesale': wholesale, 'points': points, 'creditLeft': creditLeft, 'storeCredit': storeCredit};

  factory SaleCustomer.fromJson(Map<String, dynamic> j) => SaleCustomer(id: j['id'], name: j['name'] ?? '', discountPercent: j['discountPercent'] ?? 0, wholesale: j['wholesale'] ?? false, points: j['points'] ?? 0, creditLeft: (j['creditLeft'] as num?)?.toDouble(), storeCredit: (j['storeCredit'] as num?)?.toDouble() ?? 0);
}

class CartLine {
  Item item;
  /// Set when sold by the box or another unit; quantity and price are then per that unit.
  ItemUnit? unit;
  double quantity;
  Discount? discount;

  /// One per unit, for items tracked by serial number.
  List<String> serials;

  /// A price typed in at the till.
  double? override;

  /// What this customer normally pays, when that isn't the list price.
  double? usual;

  CartLine({required this.item, this.unit, this.quantity = 1, this.discount, List<String>? serials, this.override}) : serials = serials ?? [];

  double get factor => unit?.factor ?? 1;

  /// The list price of one of this line's unit.
  double get listPrice => unit == null ? item.basePrice : roundMoney(unit!.price ?? item.basePrice * unit!.factor);

  /// Name with its unit, as on a receipt.
  String get label => unit == null ? item.name : '${item.name} (${unit!.name})';

  double get unitPrice => override ?? usual ?? listPrice;
  double get gross => roundMoney(unitPrice * quantity);
  double get discountAmount => discount?.amountOn(gross) ?? 0;
  double get total => roundMoney(gross - discountAmount);

  /// What these units cost the shop, when the cost is known.
  double? get costTotal => item.costPrice == null || item.costPrice! <= 0 ? null : roundMoney(item.costPrice! * quantity * factor);
  bool get belowCost => costTotal != null && total < costTotal!;
}

/// A cart set aside to be finished later. Kept on this device only.
class HeldSale {
  final String id;
  final DateTime createdAt;
  final String orderType;
  final String tableLabel;
  final Discount? billDiscount;
  final List<Map<String, dynamic>> lines;
  final String? customerId;
  final String? customerName;
  final Map<String, dynamic>? customer;

  HeldSale({required this.id, required this.createdAt, required this.orderType, required this.tableLabel, this.billDiscount, required this.lines, this.customerId, this.customerName, this.customer});

  /// A weighed line counts as one thing.
  int get itemCount => lines.fold(0, (sum, l) {
        final q = (l['quantity'] as num).toDouble();
        return sum + (q == q.roundToDouble() ? q.round() : 1);
      });

  double get total {
    final subtotal = lines.fold<double>(0, (sum, l) {
      final gross = (l['price'] as num).toDouble() * toNum(l['quantity']);
      return sum + gross - (Discount.fromJson(l['discount'])?.amountOn(gross) ?? 0);
    });
    return roundMoney(subtotal - (billDiscount?.amountOn(subtotal) ?? 0));
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt.toIso8601String(),
        'orderType': orderType,
        'tableLabel': tableLabel,
        'billDiscount': billDiscount?.toJson(),
        'lines': lines,
        'customerId': customerId,
        'customerName': customerName,
        'customer': customer,
      };

  factory HeldSale.fromJson(Map<String, dynamic> json) => HeldSale(
        id: json['id'],
        createdAt: DateTime.parse(json['createdAt']),
        orderType: json['orderType'],
        tableLabel: json['tableLabel'],
        billDiscount: Discount.fromJson(json['billDiscount']),
        lines: (json['lines'] as List).map((e) => Map<String, dynamic>.from(e)).toList(),
        customerId: json['customerId'],
        customerName: json['customerName'],
        customer: json['customer'] == null ? null : Map<String, dynamic>.from(json['customer']),
      );
}
