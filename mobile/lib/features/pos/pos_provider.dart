import '../../core/offline/device_share.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/cart.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/models/tax.dart';
import '../../core/models/business.dart';
import '../../core/models/sale.dart';
import '../../core/offline/connectivity_provider.dart';
import '../../core/offline/local_database.dart';
import '../../core/i18n.dart';

const _uuid = Uuid();

class PosProvider extends ChangeNotifier {
  final ApiClient _api;
  final ConnectivityProvider _connectivity;
  PosProvider(this._api, this._connectivity);

  List<Item> items = [];
  bool isLoadingItems = false;

  String orderType = 'DINE_IN';
  String tableLabel = '';

  /// Who the sale is for, if anyone.
  SaleCustomer? customer;

  /// The sale whose returned goods the next one replaces.
  String? exchangeOfId;

  void setCustomer(SaleCustomer? value) {
    customer = value;
    for (final line in _cart) {
      line.usual = _usual(line.item);
    }
    notifyListeners();
  }

  double? _usual(Item item) => customer == null || item.isCustom ? null : customer!.priceOf(item);

  void setPrice(CartLine line, double? price) {
    line.override = price == null || price == (line.usual ?? line.item.basePrice) ? null : roundMoney(price);
    notifyListeners();
  }

  void startExchange(String orderId) {
    exchangeOfId = orderId;
    notifyListeners();
  }

  final List<CartLine> _cart = [];
  Discount? billDiscount;

  /// Units on hand per item id.
  Map<String, double> stock = {};
  List<HeldSale> heldSales = [];

  List<CartLine> get cartLines => List.unmodifiable(_cart);
  /// Units in the cart; a weighed line counts as one.
  int get cartCount => _cart.fold(0, (sum, l) => sum + (l.item.isFractional ? 1 : l.quantity.round()));

  /// Before any discount.
  double get grossTotal => roundMoney(_cart.fold(0, (sum, l) => sum + l.gross));

  /// After line discounts, before the bill discount.
  double get subtotal => roundMoney(_cart.fold(0, (sum, l) => sum + l.total));
  double get billDiscountAmount => billDiscount?.amountOn(subtotal) ?? 0;
  Pricing _pricing = const Pricing();
  Pricing get pricing => _pricing;

  /// Tax and rounding come from the business settings.
  set pricing(Pricing value) {
    _pricing = value;
    notifyListeners();
  }

  double _rateFor(Item item) => item.taxRate ?? _pricing.taxRate;

  Bill get bill => priceBill([for (final l in _cart) (total: l.total, taxRate: _rateFor(l.item))], billDiscountAmount, _pricing);
  double get total => bill.total;

  /// True when the whole bill, bill discount included, brings in less than the goods cost.
  bool get billBelowCost {
    final known = cartLines.where((l) => l.costTotal != null);
    final cost = known.fold(0.0, (n, l) => n + l.costTotal!);
    final taken = known.fold(0.0, (n, l) => n + l.total);
    final share = subtotal <= 0 ? 1.0 : (subtotal - billDiscountAmount) / subtotal;
    return cost > 0 && roundMoney(taken * share) < roundMoney(cost);
  }
  double get totalDiscount => roundMoney(grossTotal - subtotal + billDiscountAmount);

  /// Products that are not only a heading over their variants.
  List<Item> get sellable {
    final parents = {for (final i in items) if (i.parentId != null) i.parentId};
    return parents.isEmpty ? items : items.where((i) => !parents.contains(i.id)).toList();
  }

  void setOrderType(String type) {
    orderType = type;
    notifyListeners();
  }

  void setTableLabel(String label) {
    tableLabel = label;
    notifyListeners();
  }

  List<String> get categories {
    final names = {for (final i in items) if (i.category != null && i.category!.isNotEmpty) i.category!}.toList()..sort();
    return names;
  }

  /// Items matching a name, SKU, barcode or category.
  List<Item> search(String query, {String? category}) {
    final q = query.trim().toLowerCase();
    return sellable.where((i) {
      if (category != null && i.category != category) return false;
      if (q.isEmpty) return true;
      return [i.name, i.sku, i.barcode, i.category, i.brand, ...i.extraBarcodes].any((v) => v != null && v.toLowerCase().contains(q));
    }).toList();
  }

  /// The item a scanned or typed code belongs to, if any.
  Item? findByCode(String code) {
    final q = code.trim().toLowerCase();
    if (q.isEmpty) return null;
    for (final i in items) {
      if (i.matchesCode(q)) return i;
    }
    for (final i in items) {
      if (i.sku?.toLowerCase() == q) return i;
    }
    return null;
  }

  // Cache-first: show whatever's cached instantly (no spinner) while a
  // background refresh happens if online. This is what makes screens
  // feel fast regardless of connection quality - the UI never blocks on
  // the network for a read.
  Future<void> loadItems() async {
    final cachedRows = await LocalDatabase.readCachedItems();
    if (cachedRows.isNotEmpty) {
      items = cachedRows.map(Item.fromJson).toList();
      await _readCachedStock();
      notifyListeners();
    } else {
      isLoadingItems = true;
      notifyListeners();
    }

    if (_connectivity.isOnline) {
      try {
        final result = await _api.get('/items') as List;
        items = result.map((e) => Item.fromJson(e)).toList();
        await LocalDatabase.replaceCachedItems(result.cast<Map<String, dynamic>>());
        await _keepUnsyncedItems();
        await _refreshCart();
      } catch (_) {
        // keep showing whatever cache we already rendered
      }
      await loadStock();
    }
    isLoadingItems = false;
    notifyListeners();
  }

  /// The tax settings last seen from the server, for use before (or without) a connection.
  Future<void> loadPricing() async {
    try {
      final cached = await LocalDatabase.getCache('business');
      if (cached != null) pricing = Pricing.of(Business.fromJson(Map<String, dynamic>.from(jsonDecode(cached))));
    } catch (_) {
      // nothing saved yet: the server's settings arrive with the business
    }
  }

  Future<void> loadStock() async {
    if (_connectivity.isOnline) {
      try {
        final result = await _api.get('/inventory') as List;
        await LocalDatabase.replaceCachedInventory(result.cast<Map<String, dynamic>>());
      } catch (_) {
        // keep the cached figures
      }
    }
    await _readCachedStock();
    if (_connectivity.isOnline) await DeviceShare.remember(stock);
    notifyListeners();
  }

  /// What a cart takes out of stock, in base units, bundles counted by their parts.
  Map<String, double> _stockNeeds() {
    final need = <String, double>{};
    void add(String id, double q) => need[id] = roundQty((need[id] ?? 0) + q);
    for (final l in _cart) {
      if (l.item.isCustom) continue;
      if (l.item.isBundle) {
        for (final part in l.item.components) {
          add(part.itemId, part.quantity * l.quantity);
        }
      } else {
        add(l.item.id, l.quantity * l.factor);
      }
    }
    return need;
  }

  Future<void> _readCachedStock() async {
    final totals = <String, double>{};
    for (final row in await LocalDatabase.readCachedInventory()) {
      final id = row['itemId'] as String;
      totals[id] = roundQty((totals[id] ?? 0) + toNum(row['stock']));
    }
    // A bundle has no stock of its own: as many as its scarcest part allows.
    for (final bundle in items.where((i) => i.isBundle && i.components.isNotEmpty)) {
      var most = double.infinity;
      for (final part in bundle.components) {
        final can = ((totals[part.itemId] ?? 0) / part.quantity).floorToDouble();
        if (can < most) most = can;
      }
      totals[bundle.id] = most.isFinite && most > 0 ? most : 0;
    }
    stock = totals;
  }

  // The server list doesn't include items still waiting to sync; keep them
  // visible (and sellable) until they do.
  Future<void> _keepUnsyncedItems() async {
    for (final row in await LocalDatabase.readOutbox()) {
      if (row['type'] != 'CREATE_ITEM') continue;
      final body = Map<String, dynamic>.from(jsonDecode(row['payload'] as String));
      final item = {'id': row['id'], ...body};
      items = [Item.fromJson(item), ...items];
      await LocalDatabase.addCachedItem(item);
    }
  }

  // Picks up new prices and names, moves cart lines from offline ids to
  // server ids once items have synced, and drops items that no longer exist.
  Future<void> _refreshCart() async {
    final known = {for (final i in items) i.id: i};
    for (final line in _cart.toList()) {
      if (line.item.isCustom) continue;
      final id = await LocalDatabase.resolveIds(line.item.id) as String;
      final current = known[id];
      if (current == null) {
        _cart.remove(line);
      } else {
        line.item = current;
      }
    }
  }

  Future<void> createItem({required String name, String? category, required double basePrice, String? sku, String? barcode, Map<String, dynamic> more = const {}}) async {
    final body = <String, dynamic>{
      ...more,
      'name': name,
      if (category != null) 'category': category,
      'basePrice': basePrice,
      if (sku != null) 'sku': sku,
      if (barcode != null) 'barcode': barcode,
    };

    if (_connectivity.isOnline) {
      try {
        final result = await _api.post('/items', body: body);
        items = [Item.fromJson(result), ...items];
        await LocalDatabase.addCachedItem(result);
        notifyListeners();
        return;
      } catch (e) {
        if (e is ApiException && !e.isRetryable) rethrow;
      }
    }

    if (items.any((i) => (sku != null && i.sku == sku) || (barcode != null && i.barcode == barcode))) {
      throw ApiException(409, tr('Another item already uses that SKU or barcode'));
    }
    final localId = 'local-${DateTime.now().microsecondsSinceEpoch}';
    await LocalDatabase.enqueue(id: localId, type: 'CREATE_ITEM', payload: body);
    final item = <String, dynamic>{'id': localId, ...body};
    items = [Item.fromJson(item), ...items];
    await LocalDatabase.addCachedItem(item);
    notifyListeners();
  }

  /// A missing category, SKU or barcode clears it. With no connection the change is kept on this device and sent
  /// later (the item list shows it at once). True when the server has it; false when it is waiting to be sent.
  /// [overwrite] saves every field as given, even where another device changed it meanwhile.
  Future<bool> updateItem(Item item, {required String name, String? category, required double basePrice, String? sku, String? barcode, Map<String, dynamic> more = const {}, bool overwrite = false}) async {
    final body = <String, dynamic>{
      ...more,
      'name': name,
      'category': category ?? '',
      'basePrice': basePrice,
      'sku': sku ?? '',
      'barcode': barcode ?? '',
    };
    final local = LocalDatabase.isLocalId(item.id);
    if (!local && !overwrite) {
      body['base'] = {
        'name': item.name, 'category': item.category, 'basePrice': item.basePrice, 'costPrice': item.costPrice,
        'wholesalePrice': item.wholesalePrice, 'taxRate': item.taxRate, 'minStock': item.minStock, 'sku': item.sku,
        'barcode': item.barcode, 'brand': item.brand, 'description': item.description, 'variantName': item.variantName,
      };
    }
    if (local) {
      // Not sent yet, so the waiting copy is simply changed.
      final waiting = await LocalDatabase.readOutboxPayload(item.id);
      if (waiting == null) throw ApiException(0, tr('Let this item sync before editing it.'));
      final merged = {...waiting, ...body};
      for (final k in ['category', 'sku', 'barcode']) {
        if ('${merged[k]}'.isEmpty) merged.remove(k);
      }
      await LocalDatabase.amendOutbox(item.id, merged);
      await _showEdited(item.id, merged);
      return false;
    }
    if (_connectivity.isOnline) {
      try {
        final result = Map<String, dynamic>.from(await _api.patch('/items/${item.id}', body: body));
        final updated = Item.fromJson(result);
        items = [for (final i in items) i.id == updated.id ? updated : i];
        await LocalDatabase.addCachedItem(result);
        await _refreshCart();
        notifyListeners();
        return true;
      } catch (e) {
        final offlineError = e is SocketException || e is TimeoutException || e is http.ClientException || (e is ApiException && e.isRetryable && e.statusCode != 500);
        if (!offlineError) rethrow;
      }
    }
    await LocalDatabase.enqueue(id: const Uuid().v4(), type: 'API_CALL', payload: {'summary': tr('Edit product: {0}', [name]), 'path': '/items/${item.id}', 'body': body, 'method': 'PATCH'});
    await _showEdited(item.id, {...body}..remove('base'));
    return false;
  }

  /// Shows an edit that has not reached the server yet, in the list and in the copy kept on this device.
  Future<void> _showEdited(String id, Map<String, dynamic> change) async {
    final rows = await LocalDatabase.readCachedItems();
    final row = rows.where((r) => r['id'] == id).firstOrNull;
    if (row == null) return;
    // Units, bundle parts and the picture are shown once the change has been sent.
    final shown = {...row, ...change}..removeWhere((k, _) => const ['units', 'components', 'imageBase64'].contains(k) && !row.containsKey(k));
    for (final k in ['category', 'sku', 'barcode']) {
      if ('${shown[k]}'.isEmpty) shown[k] = null;
    }
    await LocalDatabase.addCachedItem(shown);
    items = [for (final i in items) i.id == id ? Item.fromJson(shown) : i];
    await _refreshCart();
    notifyListeners();
  }

  // ---- Cart ----

  CartLine? _lineFor(Item item, [ItemUnit? unit]) {
    for (final line in _cart) {
      if (line.item.id == item.id && line.unit?.id == unit?.id) return line;
    }
    return null;
  }

  CartLine? lineFor(Item item, [ItemUnit? unit]) => _lineFor(item, unit);

  void addToCart(Item item, {double quantity = 1, String? serial, ItemUnit? unit}) {
    var line = _lineFor(item, unit);
    if (line == null) {
      // A box has its own price: the customer's discount does not apply to it.
      line = CartLine(item: item, unit: unit, quantity: 0)..usual = unit == null ? _usual(item) : null;
      _cart.add(line);
    }
    line.quantity = roundQty(line.quantity + quantity);
    if (serial != null) line.serials.add(serial);
    notifyListeners();
  }

  void setQuantity(CartLine line, double quantity) {
    if (quantity <= 0) return removeLine(line);
    line.quantity = roundQty(quantity);
    notifyListeners();
  }

  void addCustomItem({required String name, required double price, double quantity = 1}) {
    _cart.add(CartLine(item: Item(id: 'custom-${_uuid.v4()}', name: name, basePrice: roundMoney(price)), quantity: quantity));
    notifyListeners();
  }

  void decrementCart(Item item, [ItemUnit? unit]) {
    final line = _lineFor(item, unit);
    if (line == null) return;
    if (line.quantity > 1) {
      line.quantity = roundQty(line.quantity - 1);
      if (line.serials.isNotEmpty) line.serials.removeLast();
      notifyListeners();
    } else {
      removeLine(line);
    }
  }

  void removeLine(CartLine line) {
    _cart.remove(line);
    if (_cart.isEmpty) billDiscount = null;
    notifyListeners();
  }

  void setLineDiscount(CartLine line, Discount? discount) {
    line.discount = discount;
    notifyListeners();
  }

  void setBillDiscount(Discount? discount) {
    billDiscount = discount;
    notifyListeners();
  }

  void clearCart() {
    _cart.clear();
    billDiscount = null;
    tableLabel = '';
    customer = null;
    exchangeOfId = null;
    notifyListeners();
  }

  // ---- Held sales ----

  Future<String> _heldKey() async => 'held:${(await _api.readUser())?['businessId']}';

  Future<void> loadHeldSales() async {
    final raw = await LocalDatabase.getCache(await _heldKey());
    heldSales = raw == null ? [] : (jsonDecode(raw) as List).map((e) => HeldSale.fromJson(Map<String, dynamic>.from(e))).toList();
    notifyListeners();
  }

  Future<void> _saveHeldSales() async {
    await LocalDatabase.setCache(await _heldKey(), jsonEncode(heldSales.map((h) => h.toJson()).toList()));
    notifyListeners();
  }

  Future<void> holdSale() async {
    if (_cart.isEmpty) return;
    final held = HeldSale(
      id: _uuid.v4(),
      createdAt: DateTime.now(),
      orderType: orderType,
      tableLabel: tableLabel,
      billDiscount: billDiscount,
      customerId: customer?.id,
      customerName: customer?.name,
      customer: customer?.toJson(),
      lines: [
        for (final l in _cart)
          {'itemId': l.item.id, 'name': l.item.name, 'price': l.item.basePrice, 'quantity': jsonQty(l.quantity), 'serials': l.serials, 'discount': l.discount?.toJson(), 'override': l.override, 'unit': l.unit?.toJson()}
      ],
    );
    await loadHeldSales();
    heldSales = [held, ...heldSales];
    await _saveHeldSales();
    clearCart();
  }

  /// Puts a held sale back in the cart, holding the current one first.
  /// Returns how many lines were left out because their item is gone.
  Future<int> resumeSale(HeldSale held) async {
    await holdSale();
    final known = {for (final i in items) i.id: i};
    var missing = 0;
    for (final l in held.lines) {
      var item = Item(id: l['itemId'], name: l['name'], basePrice: (l['price'] as num).toDouble());
      if (!item.isCustom) {
        final current = known[await LocalDatabase.resolveIds(item.id)];
        if (current == null) {
          missing++;
          continue;
        }
        item = current;
      }
      final savedUnit = l['unit'] == null ? null : ItemUnit.fromJson(Map<String, dynamic>.from(l['unit']));
      // Only if the product still has that unit.
      final unit = savedUnit == null ? null : item.units.where((u) => u.id == savedUnit.id).firstOrNull;
      if (savedUnit != null && unit == null) {
        missing++;
        continue;
      }
      _cart.add(CartLine(unit: unit, override: (l['override'] as num?)?.toDouble(), item: item, quantity: toNum(l['quantity']), serials: [for (final s in (l['serials'] as List?) ?? []) s as String], discount: Discount.fromJson(l['discount'])));
    }
    orderType = held.orderType;
    tableLabel = held.tableLabel;
    billDiscount = held.billDiscount;
    setCustomer(held.customer != null ? SaleCustomer.fromJson(held.customer!) : held.customerId == null ? null : SaleCustomer(id: held.customerId!, name: held.customerName ?? ''));
    await discardHeldSale(held);
    return missing;
  }

  Future<void> discardHeldSale(HeldSale held) async {
    heldSales = heldSales.where((h) => h.id != held.id).toList();
    await _saveHeldSales();
  }

  // ---- Checkout ----

  Future<Sale> checkout({required List<Map<String, dynamic>> payments, String? staffId, String? cashierName, List<String> approvalIds = const []}) async {
    final orderBody = <String, dynamic>{
      // Same ref on every attempt, so a retry can't record the sale twice.
      'clientRef': _uuid.v4(),
      'orderType': orderType,
      if (tableLabel.isNotEmpty) 'tableLabel': tableLabel,
      if (staffId != null) 'staffId': staffId,
      if (customer != null) 'customerId': customer!.id,
      if (approvalIds.isNotEmpty) 'approvalIds': approvalIds,
      if (exchangeOfId != null) 'exchangeOfId': exchangeOfId,
      'items': [
        for (final l in _cart)
          <String, dynamic>{
            if (l.item.isCustom) ...{'name': l.item.name, 'unitPrice': l.item.basePrice} else 'itemId': l.item.id,
            if (l.unit != null) 'unitId': l.unit!.id,
            if (!l.item.isCustom && l.override != null) 'unitPrice': l.override,
            'quantity': jsonQty(l.quantity),
            if (l.serials.isNotEmpty) 'serials': l.serials,
            if (l.discountAmount > 0) 'discount': l.discountAmount,
          }
      ],
    };
    final checkoutBody = <String, dynamic>{'discount': billDiscountAmount, 'payments': payments, if (approvalIds.isNotEmpty) 'approvalIds': approvalIds};

    // A sale of an item that hasn't synced yet has to queue behind it.
    final onlineBody = Map<String, dynamic>.from(await LocalDatabase.resolveIds(orderBody));
    if (_connectivity.isOnline && !LocalDatabase.hasLocalIds(onlineBody)) {
      String? orderId;
      try {
        final order = await _api.post('/orders', body: onlineBody);
        orderId = order['id'] as String;
        final saleJson = await _api.post('/orders/$orderId/checkout', body: checkoutBody);
        clearCart();
        unawaited(loadStock());
        return Sale.fromJson(Map<String, dynamic>.from(saleJson));
      } catch (e) {
        // The server refused the sale (e.g. not enough stock): show why
        // and keep the cart, rather than pretending it went through.
        if (e is ApiException && !e.isRetryable) {
          if (orderId != null) await _cancelQuietly(orderId);
          rethrow;
        }
        // Couldn't reach the server - fall through to offline path
      }
    }

    // What someone owes is only ever recorded by the server.
    if (payments.any((p) => p['method'] == 'CREDIT' || p['method'] == 'POINTS') || approvalIds.isNotEmpty) {
      throw ApiException(0, tr('Could not confirm the sale. Check your connection, then look in Transactions before trying again.'));
    }

    return _checkoutOffline(orderBody, checkoutBody, payments, cashierName);
  }

  Future<void> _cancelQuietly(String orderId) async {
    try {
      await _api.patch('/orders/$orderId/cancel');
    } catch (_) {
      // an abandoned OPEN order moves no stock or money
    }
  }

  Future<Sale> _checkoutOffline(
    Map<String, dynamic> orderBody,
    Map<String, dynamic> checkoutBody,
    List<Map<String, dynamic>> payments,
    String? cashierName,
  ) async {
    // Under "reserve per device" this till may only sell its own share while it cannot reach the others.
    final needs = _stockNeeds();
    for (final e in needs.entries) {
      final left = await DeviceShare.left(e.key);
      if (left != null && e.value > left) {
        final name = items.where((i) => i.id == e.key).firstOrNull?.name ?? tr('this item');
        throw ApiException(0, tr('Offline, this till can sell only {0} more of {1}: the rest of the stock is kept for the other tills.', [fmtQty(left), name]));
      }
    }
    final lines = _cart
        .map((l) => SaleLineItem(name: l.label, quantity: l.quantity, unitPrice: l.unitPrice, total: l.total, discount: l.discountAmount, serials: [...l.serials]))
        .toList();
    final subtotalValue = subtotal;
    final discount = billDiscountAmount;
    final totals = bill;
    final totalValue = totals.total;
    final inclusive = _pricing.inclusive;
    final paid = roundMoney(payments.fold<double>(0, (s, p) => s + (p['amount'] as num).toDouble()));
    final table = tableLabel.isEmpty ? null : tableLabel;

    final outboxId = 'local-${DateTime.now().microsecondsSinceEpoch}';
    await LocalDatabase.enqueue(id: outboxId, type: 'CREATE_SALE', payload: {'order': orderBody, 'checkout': checkoutBody});
    await DeviceShare.record(needs);

    for (final line in _cart) {
      if (line.item.isCustom) continue;
      if (line.item.isBundle) {
        // The parts leave the shelf, not the bundle.
        for (final part in line.item.components) {
          await LocalDatabase.deductCachedStockFifo(part.itemId, part.quantity * line.quantity);
        }
      } else {
        await LocalDatabase.deductCachedStockFifo(line.item.id, roundQty(line.quantity * line.factor));
      }
    }

    final salePayload = {
      'id': outboxId,
      'subtotal': subtotalValue,
      'discount': discount,
      'total': totalValue,
      'tax': totals.tax,
      'rounding': totals.rounding,
      'taxInclusive': inclusive,
      'paidAmount': paid,
      'balance': roundMoney(paid - totalValue),
      'createdAt': DateTime.now().toIso8601String(),
      'orderType': orderType,
      'tableLabel': table,
      'cashierName': cashierName,
      'customerName': customer?.name,
      'items': lines.map((l) => {'name': l.name, 'quantity': l.quantity, 'unitPrice': l.unitPrice, 'total': l.total, 'discount': l.discount}).toList(),
      'payments': payments,
    };
    await LocalDatabase.saveLocalSale(id: outboxId, outboxId: outboxId, payload: salePayload);

    final sale = Sale.fromLocalSale(
      id: outboxId,
      subtotal: subtotalValue,
      discount: discount,
      total: totalValue,
      tax: totals.tax,
      rounding: totals.rounding,
      taxInclusive: inclusive,
      paidAmount: paid,
      orderType: orderType,
      tableLabel: table,
      cashierName: cashierName,
      customerName: customer?.name,
      items: lines,
      payments: payments.map((p) => SalePayment(method: p['method'], label: p['label'] as String?, amount: (p['amount'] as num).toDouble())).toList(),
    );

    await _readCachedStock();
    clearCart();
    return sale;
  }

  void reset() {
    items = [];
    stock = {};
    heldSales = [];
    orderType = 'DINE_IN';
    tableLabel = '';
    customer = null;
    exchangeOfId = null;
    _cart.clear();
    billDiscount = null;
    notifyListeners();
  }
}
