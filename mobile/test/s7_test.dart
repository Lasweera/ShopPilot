import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'screens_test.dart' show fonts;
import 'package:shoppilot/core/api/api_client.dart';
import 'package:shoppilot/core/models/item.dart';
import 'package:shoppilot/core/offline/connectivity_provider.dart';
import 'package:shoppilot/core/offline/sync_service.dart';
import 'package:shoppilot/core/printer.dart';
import 'package:shoppilot/core/theme/app_theme.dart';
import 'package:shoppilot/features/auth/auth_provider.dart';
import 'package:shoppilot/features/home/destinations.dart';
import 'package:shoppilot/features/items/product_form.dart';
import 'package:shoppilot/features/pos/pos_provider.dart';
import 'package:shoppilot/features/purchases/receive_screen.dart';
import 'package:shoppilot/features/suppliers/suppliers_provider.dart';
import 'package:shoppilot/features/widgets/item_picker.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await fonts();
  });

  test('stock staff see only stock places', () {
    final seen = Destination.values.where((d) => d.allows(stockRole)).toList();
    expect(seen, [Destination.products, Destination.inventory, Destination.purchases, Destination.sync, Destination.settings]);
    expect(Destination.values.where((d) => d.allows('CASHIER')), isNot(contains(Destination.purchases)));
    expect(Destination.pos.allows('OWNER'), isTrue);
  });

  test('custom unit sold in parts', () {
    final cloth = Item.fromJson({'id': '1', 'name': 'Cloth', 'basePrice': 5, 'unit': 'yard', 'fractional': true, 'packName': 'roll', 'packSize': 50});
    expect([cloth.isFractional, cloth.packSize], [true, 50]);
  });

  test('printer picture: one dark and one light pixel row', () {
    final rgba = Uint8List.fromList([for (var x = 0; x < 9; x++) ...[0, 0, 0, 255], for (var x = 0; x < 9; x++) ...[255, 255, 255, 255]]);
    expect(rasterDots(rgba, 9, 2), [0x1D, 0x76, 0x30, 0x00, 2, 0, 2, 0, 0xFF, 0x80, 0, 0]);
  });
}
