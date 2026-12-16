import 'package:flutter_test/flutter_test.dart';
import 'package:shoppilot/core/models/business.dart';
import 'package:shoppilot/features/home/destinations.dart';

void main() {
  test('Simple mode hides advanced places but keeps the helpers', () {
    final simple = Business(id: 'b', name: 'Shop');
    final advanced = Business(id: 'b', name: 'Shop', advancedMode: true);
    expect(Destination.specialOrders.shownIn(simple), isFalse);
    expect(Destination.specialOrders.shownIn(advanced), isTrue);
    // The helpers are not AI: they are always there.
    expect(Destination.assistant.shownIn(simple), isTrue);
    expect(Destination.pos.shownIn(simple), isTrue);
    expect(Destination.pos.shownIn(null), isTrue);
  });
}
