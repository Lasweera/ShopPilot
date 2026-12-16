import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/models/cart.dart';
import 'package:shoppilot/core/models/item.dart';

void main() {
  test('below cost counts the line discount and needs a known cost', () {
    final item = Item(id: 'i', name: 'Soap', basePrice: 100, costPrice: 80);
    expect(CartLine(item: item, quantity: 2).belowCost, isFalse);
    expect(CartLine(item: item, quantity: 2, discount: const Discount(isPercent: true, value: 25)).belowCost, isTrue);
    expect(CartLine(item: Item(id: 'j', name: 'Bag', basePrice: 1), discount: const Discount(isPercent: true, value: 90)).belowCost, isFalse);
  });
}
