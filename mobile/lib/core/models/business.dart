import 'numbers.dart';
import '../i18n.dart';

class Business {
  final String id;
  final String name;
  final String? logoBase64;
  final String? address;
  final String? phone;
  final String? receiptFooter;
  final int cashierMaxDiscountPercent;
  final bool cashierCanAddCustomItem;
  final bool cashierCanRefund;
  final bool cashierCanSellOnCredit;
  final bool cashierCanOverridePrice;
  final bool loyaltyEnabled;
  final bool advancedMode;
  final bool allowNegativeStock;
  final int activeDevices;
  final String? shopCategory;
  final String timezone;
  final String locale;
  final String oversellPolicy; // BLOCK or ALLOW_OFFLINE
  final bool aiFeatures;
  final double pointsPerAmount;
  final double pointValue;
  final String currencySymbol;
  final String taxName;
  final double taxRate;
  final bool taxInclusive;
  final double cashRounding;
  final String invoicePrefix;
  final int invoiceDigits;
  final int nextInvoiceNumber;
  final bool publicReceipts;
  final String? receiptHeader;
  final bool receiptShowLogo;
  final bool receiptShowCashier;
  final List<String> paymentTypes;
  final List<String> features;
  final double? nextTaxRate;
  final DateTime? nextTaxFrom;
  final String dateFormat;
  final String numberFormat;

  /// Whether an extra is shown: all of them in Advanced mode, the chosen ones in Simple mode.
  bool has(String feature) => advancedMode || features.contains(feature);

  /// The shop's rate today: a scheduled rate takes over from its start date.
  double get currentTaxRate => nextTaxRate != null && nextTaxFrom != null && !nextTaxFrom!.isAfter(DateTime.now()) ? nextTaxRate! : taxRate;

  Business({
    required this.id,
    required this.name,
    this.logoBase64,
    this.address,
    this.phone,
    this.receiptFooter,
    this.cashierMaxDiscountPercent = 0,
    this.cashierCanAddCustomItem = false,
    this.cashierCanRefund = false,
    this.cashierCanSellOnCredit = false,
    this.cashierCanOverridePrice = false,
    this.loyaltyEnabled = false,
    this.advancedMode = false,
    this.allowNegativeStock = false,
    this.activeDevices = 1,
    this.shopCategory,
    this.timezone = 'Asia/Colombo',
    this.locale = 'en',
    this.oversellPolicy = 'ALLOW_OFFLINE',
    this.aiFeatures = false,
    this.pointsPerAmount = 100,
    this.pointValue = 1,
    this.currencySymbol = '',
    this.taxName = 'Tax',
    this.taxRate = 0,
    this.taxInclusive = true,
    this.cashRounding = 0,
    this.invoicePrefix = '',
    this.invoiceDigits = 6,
    this.nextInvoiceNumber = 1,
    this.publicReceipts = false,
    this.receiptHeader,
    this.receiptShowLogo = true,
    this.receiptShowCashier = true,
    this.paymentTypes = const [],
    this.features = const [],
    this.nextTaxRate,
    this.nextTaxFrom,
    this.dateFormat = 'YMD',
    this.numberFormat = 'PLAIN',
  });

  factory Business.fromJson(Map<String, dynamic> json) => Business(
        id: json['id'],
        name: json['name'],
        logoBase64: json['logoBase64'],
        address: json['address'],
        phone: json['phone'],
        receiptFooter: json['receiptFooter'],
        cashierMaxDiscountPercent: json['cashierMaxDiscountPercent'] ?? 0,
        cashierCanAddCustomItem: json['cashierCanAddCustomItem'] ?? false,
        cashierCanRefund: json['cashierCanRefund'] ?? false,
        cashierCanSellOnCredit: json['cashierCanSellOnCredit'] ?? false,
        cashierCanOverridePrice: json['cashierCanOverridePrice'] ?? false,
        loyaltyEnabled: json['loyaltyEnabled'] ?? false,
        advancedMode: json['advancedMode'] ?? false,
        allowNegativeStock: json['allowNegativeStock'] ?? false,
        activeDevices: (json['activeDevices'] as num?)?.toInt() ?? 1,
        shopCategory: json['shopCategory'],
        timezone: json['timezone'] ?? 'Asia/Colombo',
        locale: json['locale'] ?? 'en',
        oversellPolicy: json['oversellPolicy'] ?? 'ALLOW_OFFLINE',
        aiFeatures: json['aiFeatures'] ?? false,
        pointsPerAmount: toNum(json['pointsPerAmount'] ?? 100),
        pointValue: toNum(json['pointValue'] ?? 1),
        currencySymbol: json['currencySymbol'] ?? '',
        taxName: json['taxName'] ?? tr('Tax'),
        taxRate: toNum(json['taxRate']),
        taxInclusive: json['taxInclusive'] ?? true,
        cashRounding: toNum(json['cashRounding']),
        invoicePrefix: json['invoicePrefix'] ?? '',
        invoiceDigits: json['invoiceDigits'] ?? 6,
        nextInvoiceNumber: json['nextInvoiceNumber'] ?? 1,
        publicReceipts: json['publicReceipts'] ?? false,
        receiptHeader: json['receiptHeader'],
        receiptShowLogo: json['receiptShowLogo'] ?? true,
        receiptShowCashier: json['receiptShowCashier'] ?? true,
        paymentTypes: [for (final p in (json['paymentTypes'] as List?) ?? []) p as String],
        features: [for (final f in (json['features'] as List?) ?? []) f as String],
        nextTaxRate: json['nextTaxRate'] == null ? null : toNum(json['nextTaxRate']),
        nextTaxFrom: json['nextTaxFrom'] == null ? null : DateTime.tryParse(json['nextTaxFrom']),
        dateFormat: json['dateFormat'] ?? 'YMD',
        numberFormat: json['numberFormat'] ?? 'PLAIN',
      );
}
