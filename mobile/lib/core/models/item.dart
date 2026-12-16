import 'numbers.dart';

/// Another way to sell a product: a box, a dozen, a metre. One holds [factor] of the base unit.
class ItemUnit {
  final String id;
  final String name;
  final double factor;
  final double? price; // null: the base price times the factor

  const ItemUnit({required this.id, required this.name, required this.factor, this.price});

  factory ItemUnit.fromJson(Map<String, dynamic> j) => ItemUnit(id: '${j['id']}', name: '${j['name']}', factor: toNum(j['factor']), price: j['price'] == null ? null : toNum(j['price']));

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'factor': factor, 'price': price};
}

class Item {
  final String id;
  final String name;
  final String? category;
  final double basePrice;
  final String? sku;
  final String? barcode;
  final List<String> extraBarcodes;
  final Map<String, String> attributes; // the shop's own details, such as material
  final String? brand;
  final String? description;
  final String unit;
  final String? imageBase64;
  final double? costPrice;
  final double? wholesalePrice;
  final String? parentId;
  final String? variantName;
  final double minStock;
  final double? taxRate; // null = the business rate
  final bool trackSerial;
  final int? warrantyMonths;
  final bool fractional; // a unit of the shop's own that can be sold in part
  final String? packName;
  final double? packSize; // units in one pack it is bought in
  final bool isBundle; // a kit: sold as one, its parts leave stock
  final List<({String itemId, double quantity})> components;
  final List<ItemUnit> units;

  Item({
    required this.id,
    required this.name,
    this.category,
    required this.basePrice,
    this.sku,
    this.barcode,
    this.extraBarcodes = const [],
    this.attributes = const {},
    this.brand,
    this.description,
    this.unit = 'pc',
    this.imageBase64,
    this.costPrice,
    this.wholesalePrice,
    this.parentId,
    this.variantName,
    this.minStock = 10,
    this.taxRate,
    this.trackSerial = false,
    this.warrantyMonths,
    this.fractional = false,
    this.packName,
    this.packSize,
    this.isBundle = false,
    this.components = const [],
    this.units = const [],
  });

  /// A one-off line that has no product record.
  bool get isCustom => id.startsWith('custom-');

  /// Sold by weight or measure, so part of a unit can be sold.
  bool get isFractional => fractional || fractionalUnits.contains(unit);

  bool matchesCode(String code) => barcode?.toLowerCase() == code || extraBarcodes.any((c) => c.toLowerCase() == code);

  factory Item.fromJson(Map<String, dynamic> json) => Item(
        id: json['id'],
        name: json['name'],
        category: json['category'],
        basePrice: toNum(json['basePrice']),
        sku: json['sku'],
        barcode: json['barcode'],
        attributes: {for (final e in ((json['attributes'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'},
        extraBarcodes: [for (final c in (json['extraBarcodes'] as List?) ?? []) c as String],
        brand: json['brand'],
        description: json['description'],
        unit: json['unit'] ?? 'pc',
        imageBase64: json['imageBase64'],
        costPrice: json['costPrice'] == null ? null : toNum(json['costPrice']),
        wholesalePrice: json['wholesalePrice'] == null ? null : toNum(json['wholesalePrice']),
        parentId: json['parentId'],
        variantName: json['variantName'],
        minStock: toNum(json['minStock'], 10),
        taxRate: json['taxRate'] == null ? null : toNum(json['taxRate']),
        trackSerial: json['trackSerial'] ?? false,
        warrantyMonths: json['warrantyMonths'],
        fractional: json['fractional'] ?? false,
        packName: json['packName'],
        packSize: json['packSize'] == null ? null : toNum(json['packSize']),
        isBundle: json['isBundle'] ?? false,
        units: [for (final u in (json['units'] as List?) ?? []) ItemUnit.fromJson(Map<String, dynamic>.from(u))],
        components: [for (final c in (json['components'] as List?) ?? []) (itemId: c['itemId'] as String, quantity: toNum(c['quantity']))],
      );

  // Value equality by id - without this, dropdowns built from this list
  // (Inventory's Add Stock, Purchases' line items) can crash if the
  // items list is ever reloaded into new object instances while a form
  // referencing an old instance is still open.
  @override
  bool operator ==(Object other) => other is Item && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
