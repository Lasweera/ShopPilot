import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/i18n.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../pos/pos_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/search_field.dart';

/// What to do about one product, from the shelf count and the stock the system holds.
({String kind, double amount})? shelfAdvice(Item item, double shelf, double stock) {
  if (shelf > stock + 0.0005) return (kind: 'more', amount: shelf - stock);
  // Below the warning level and more is in storage: bring enough to reach it, but never more than there is.
  if (shelf <= item.minStock && stock > shelf) {
    final want = (item.minStock * 2 - shelf).clamp(1, stock - shelf).toDouble();
    return (kind: 'bring', amount: want);
  }
  if (shelf <= 0 && stock <= 0) return (kind: 'out', amount: 0);
  return null;
}

/// A quick walk along the shelves: type what you can see, and it says what to bring out from storage
/// and where the shelf shows something the system does not expect. Nothing is changed or saved.
class ShelfGapPage extends StatefulWidget {
  const ShelfGapPage({super.key});

  @override
  State<ShelfGapPage> createState() => _ShelfGapPageState();
}

class _ShelfGapPageState extends State<ShelfGapPage> {
  final Map<String, double> _onShelf = {};
  String _query = '';
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<PosProvider>().loadItems());
  }

  @override
  Widget build(BuildContext context) {
    final pos = context.watch<PosProvider>();
    final q = _query.toLowerCase();
    final items = pos.sellable.where((i) => !i.isBundle && (q.isEmpty || i.name.toLowerCase().contains(q))).toList();
    final counted = {for (final e in _onShelf.entries) e.key: e.value};

    if (_showing) {
      final rows = <(Item, ({String kind, double amount}))>[];
      for (final i in pos.sellable) {
        final c = counted[i.id];
        if (c == null) continue;
        final a = shelfAdvice(i, c, pos.stock[i.id] ?? 0);
        if (a != null) rows.add((i, a));
      }
      return Scaffold(
        appBar: AppBar(title: Text(tr('Shelf gaps')), leading: IconButton(icon: const Icon(LucideIcons.arrowLeft), onPressed: () => setState(() => _showing = false))),
        body: rows.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(AppSpace.xl), child: Text(tr('The shelves you counted look fine.'), style: const TextStyle(color: AppColors.muted))))
            : ListView(padding: const EdgeInsets.all(AppSpace.lg), children: [
                Text(tr('{0} of {1} counted need attention', [rows.length, counted.length]), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: AppSpace.sm),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    for (final (i, a) in rows)
                      ListTile(
                        leading: Icon(a.kind == 'bring' ? LucideIcons.packageOpen : a.kind == 'more' ? LucideIcons.circleHelp : LucideIcons.packageX, color: a.kind == 'bring' ? AppColors.accent : AppColors.warning),
                        title: Text(i.name),
                        subtitle: Text(switch (a.kind) {
                          'bring' => tr('On the shelf {0}, in stock {1}. Bring {2} from storage.', [fmtQty(counted[i.id]!), fmtQty(pos.stock[i.id] ?? 0), fmtQty(a.amount)]),
                          'more' => tr('The shelf has {0} but the system says {1}. Check the stock.', [fmtQty(counted[i.id]!), fmtQty(pos.stock[i.id] ?? 0)]),
                          _ => tr('None on the shelf and none in stock. Order more.'),
                        }),
                      ),
                  ]),
                ),
              ]),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr('Shelf gap finder'))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: ElevatedButton(onPressed: counted.isEmpty ? null : () => setState(() => _showing = true), child: Text(counted.isEmpty ? tr('Type what is on the shelf') : tr('Show gaps for {0} products', [counted.length]))),
        ),
      ),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.sm), child: SearchField(hint: tr('Search products'), onChanged: (v) => setState(() => _query = v))),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (_, n) {
              final i = items[n];
              return ListTile(
                title: Text(i.name),
                subtitle: Text(tr('In stock {0}', [fmtQty(pos.stock[i.id] ?? 0)])),
                trailing: SizedBox(
                  width: 90,
                  child: TextField(
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    textAlign: TextAlign.right,
                    decoration: InputDecoration(hintText: tr('On shelf'), isDense: true),
                    onChanged: (v) => setState(() {
                      final x = double.tryParse(v);
                      x == null || x < 0 ? _onShelf.remove(i.id) : _onShelf[i.id] = x;
                    }),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
