import '../../core/offline/sync_service.dart';
import '../widgets/item_picker.dart';
import '../widgets/form_sheet.dart';
import '../home/destinations.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/item.dart';
import '../../core/models/numbers.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import '../business/business_provider.dart';
import '../pos/barcode_scan_screen.dart';
import '../pos/pos_provider.dart';
import '../widgets/app_card.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/search_field.dart';
import 'cost_history_screen.dart';
import '../../core/i18n.dart';

/// Adds a product, or edits [item]. With [parent] it adds a variant of it.
class ProductForm extends StatefulWidget {
  final Item? item;
  final Item? parent;
  const ProductForm({super.key, this.item, this.parent});

  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  final _formKey = GlobalKey<FormState>();
  Item? get _item => widget.item;
  late final _source = _item ?? widget.parent;

  late final _name = TextEditingController(text: _item?.name ?? (widget.parent == null ? '' : '${widget.parent!.name} - '));
  late final _variant = TextEditingController(text: _item?.variantName);
  late final _category = TextEditingController(text: _source?.category);
  late final _brand = TextEditingController(text: _source?.brand);
  late final _description = TextEditingController(text: _item?.description);
  late final _price = TextEditingController(text: _source?.basePrice.toStringAsFixed(2));
  late final _cost = TextEditingController(text: _source?.costPrice?.toStringAsFixed(2));
  late final _wholesale = TextEditingController(text: _source?.wholesalePrice?.toStringAsFixed(2));
  late final _sku = TextEditingController(text: _item?.sku);
  late final _barcode = TextEditingController(text: _item?.barcode);
  late final _extra = TextEditingController(text: _item?.extraBarcodes.join(', '));
  late final _minStock = TextEditingController(text: fmtQty(_source?.minStock ?? 10));
  late final _taxRate = TextEditingController(text: _source?.taxRate == null ? '' : fmtQty(_source!.taxRate!));
  static const _ownUnit = '+own';
  late String _unit = _source == null || units.contains(_source.unit) ? _source?.unit ?? 'pc' : _ownUnit;
  late final _unitName = TextEditingController(text: _source == null || units.contains(_source.unit) ? '' : _source.unit);
  late bool _fractional = _source?.fractional ?? false;
  late final _packName = TextEditingController(text: _source?.packName ?? '');
  late final _packSize = TextEditingController(text: _source?.packSize == null ? '' : fmtQty(_source!.packSize!));
  String get _unitText => _unit == _ownUnit ? _unitName.text.trim() : _unit;
  // A new electronics product starts with serial numbers and a year's warranty, as nearly all of them need.
  late final bool _electronics = _source == null && context.read<BusinessProvider>().business?.shopCategory == 'ELECTRONICS';
  late bool _serial = _source?.trackSerial ?? _electronics;
  late final _warranty = TextEditingController(text: _source?.warrantyMonths?.toString() ?? (_electronics ? '12' : ''));
  late String? _image = _item?.imageBase64;
  late final List<({TextEditingController name, TextEditingController value})> _attrs = [
    for (final e in (_source?.attributes ?? <String, String>{}).entries) (name: TextEditingController(text: e.key), value: TextEditingController(text: e.value)),
  ];

  // Details that kind of shop often records.
  static const _attrIdeas = {
    'CLOTHING': ['Material', 'Fit'],
    'COSMETICS': ['Shade', 'Skin type'],
    'HARDWARE': ['Material', 'Size'],
    'ELECTRONICS': ['Model', 'Colour'],
    'STATIONERY': ['Colour', 'Size'],
  };

  void _addAttr([String name = '']) => setState(() => _attrs.add((name: TextEditingController(text: name), value: TextEditingController())));

  Widget _attrSection(String? category) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.lg),
        child: AppCard(
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              maintainState: true,
              initiallyExpanded: _attrs.isNotEmpty,
              title: Text(tr('Other details'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              subtitle: Text(tr('Anything else worth recording, such as material or shade'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
              children: [
                for (var i = 0; i < _attrs.length; i++)
                  Padding(
                    key: ObjectKey(_attrs[i].name),
                    padding: const EdgeInsets.only(bottom: AppSpace.sm),
                    child: Row(children: [
                      Expanded(flex: 2, child: TextFormField(controller: _attrs[i].name, decoration: InputDecoration(labelText: tr('Detail')))),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(flex: 3, child: TextFormField(controller: _attrs[i].value, decoration: InputDecoration(labelText: tr('Value')))),
                      IconButton(tooltip: tr('Remove'), icon: const Icon(LucideIcons.x, size: 18), onPressed: () => setState(() => _attrs.removeAt(i))),
                    ]),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(spacing: AppSpace.sm, children: [
                    for (final idea in _attrIdeas[category] ?? const <String>[])
                      if (!_attrs.any((a) => a.name.text == tr(idea))) ActionChip(label: Text(tr(idea)), onPressed: () => _addAttr(tr(idea))),
                    TextButton.icon(onPressed: _addAttr, icon: const Icon(LucideIcons.plus, size: 18), label: Text(tr('Add a detail'))),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );
  bool _saving = false;
  late bool _bundle = _item?.isBundle ?? false;
  // What a bundle is made of: the product and how many of it go in.
  final List<({Item item, TextEditingController quantity})> _parts = [];
  // Other units this product is sold in, such as a box of 12.
  final List<({TextEditingController name, TextEditingController factor, TextEditingController price})> _units = [];

  @override
  void initState() {
    super.initState();
    for (final u in _item?.units ?? <ItemUnit>[]) {
      _units.add((name: TextEditingController(text: u.name), factor: TextEditingController(text: fmtQty(u.factor)), price: TextEditingController(text: u.price?.toStringAsFixed(2) ?? '')));
    }
    final known = context.read<PosProvider>().items;
    for (final c in _item?.components ?? <({String itemId, double quantity})>[]) {
      final part = known.where((i) => i.id == c.itemId).firstOrNull;
      if (part != null) _parts.add((item: part, quantity: TextEditingController(text: fmtQty(c.quantity))));
    }
  }

  @override
  void dispose() {
    for (final p in _parts) {
      p.quantity.dispose();
    }
    for (final u in _units) {
      u.name.dispose();
      u.factor.dispose();
      u.price.dispose();
    }
    for (final c in [_name, _variant, _category, _brand, _description, _price, _cost, _wholesale, _sku, _barcode, _extra, _minStock, _taxRate, _warranty, _unitName, _packName, _packSize]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
  double? _number(TextEditingController c) => double.tryParse(c.text.trim());

  String? _money(String? v, {bool required = false}) {
    if ((v ?? '').trim().isEmpty) return required ? tr('Enter a price') : null;
    final n = double.tryParse(v!.trim());
    return n == null || n < (required ? 0.01 : 0) ? tr('Enter a valid amount') : null;
  }

  void _say(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 320, maxHeight: 320, imageQuality: 70);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => _image = base64Encode(bytes));
  }

  /// Someone else changed the same fields while this form was open: the person decides.
  Future<bool> _keepMine(String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Changed on another device')),
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Keep theirs'))),
            ElevatedButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Save mine'))),
          ],
        ),
      ) ??
      false;

  Future<void> _save({bool overwrite = false}) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final pos = context.read<PosProvider>();
    final more = <String, dynamic>{
      'brand': _text(_brand),
      'description': _text(_description),
      'unit': _unitText,
      'fractional': _unit == _ownUnit && _fractional,
      'packName': (_number(_packSize) ?? 0) > 0 ? _packName.text.trim() : '',
      'packSize': (_number(_packSize) ?? 0) > 0 ? _number(_packSize) : null,
      'imageBase64': _image,
      'costPrice': _number(_cost),
      'wholesalePrice': _number(_wholesale),
      'extraBarcodes': _extra.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
      'minStock': _number(_minStock) ?? 10,
      'taxRate': _number(_taxRate),
      'trackSerial': _serial,
      if (int.tryParse(_warranty.text.trim()) != null || _item?.warrantyMonths != null) 'warrantyMonths': int.tryParse(_warranty.text.trim()) ?? 0,
      'variantName': _text(_variant),
      if (_attrs.isNotEmpty || (_item?.attributes.isNotEmpty ?? false)) 'attributes': {for (final a in _attrs) if (a.name.text.trim().isNotEmpty && a.value.text.trim().isNotEmpty) a.name.text.trim(): a.value.text.trim()},
      if (widget.parent != null) 'parentId': widget.parent!.id,
      if (_units.isNotEmpty || (_item?.units.isNotEmpty ?? false)) 'units': [for (final u in _units) {'name': u.name.text.trim(), 'factor': double.parse(u.factor.text), if (double.tryParse(u.price.text) != null) 'price': double.parse(u.price.text)}],
      if (_bundle || (_item?.isBundle ?? false)) 'isBundle': _bundle,
      if (_bundle) 'components': [for (final p in _parts) {'itemId': p.item.id, 'quantity': jsonQty(double.parse(p.quantity.text))}],
    };
    if (_bundle && _parts.isEmpty) {
      setState(() => _saving = false);
      _say(tr('Add at least one product to this bundle'));
      return;
    }
    try {
      if (_item == null) {
        await pos.createItem(name: _name.text.trim(), category: _text(_category), basePrice: _number(_price)!, sku: _text(_sku), barcode: _text(_barcode), more: more);
      } else {
        final sent = await pos.updateItem(_item!, name: _name.text.trim(), category: _text(_category), basePrice: _number(_price)!, sku: _text(_sku), barcode: _text(_barcode), more: more, overwrite: overwrite);
        if (!sent && mounted) {
          await context.read<SyncService>().refreshCounts();
          if (!mounted) return;
          _say(tr('Saved on this device. It will be sent when you are online.'));
          Navigator.of(context).pop();
          return;
        }
      }
      if (!mounted) return;
      _say(_item == null ? tr('Product added') : tr('Product saved'));
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (e is ApiException && e.code == 'EDIT_CONFLICT') {
        final mine = await _keepMine(e.message);
        if (!mounted) return;
        if (mine) return _save(overwrite: true);
        await pos.loadItems();
        if (mounted) Navigator.of(context).pop();
        return;
      }
      _say(e is ApiException ? e.message : tr('Could not save product'));
    }
  }

  /// Duplicate, archive and delete all need the server.
  Future<void> _serverAction(Future<dynamic> Function(ApiClient api) action, String done) async {
    final pos = context.read<PosProvider>();
    try {
      await action(context.read<ApiClient>());
      await pos.loadItems();
      if (!mounted) return;
      _say(done);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) _say(e is ApiException ? e.message : tr('Connect to the internet and try again.'));
    }
  }

  Future<void> _menu(String action) async {
    final item = _item!;
    switch (action) {
      case 'costs':
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CostHistoryScreen(itemId: item.id, itemName: item.name)));
      case 'variant':
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ProductForm(parent: item)));
      case 'grid':
        await _sizeGrid(item);
      case 'duplicate':
        await _serverAction((api) => api.post('/items/${item.id}/duplicate'), tr('Copy created'));
      case 'archive':
        if (await confirmDestructive(context, title: tr('Archive {0}?', [item.name]), message: tr('It leaves the product list and the till. Its sales and stock history stay, and you can restore it.'), action: tr('Archive')) && mounted) {
          await _serverAction((api) => api.post('/items/${item.id}/archive'), tr('Archived'));
        }
    }
  }

  /// Every size and colour of this product at once, each with its own stock.
  Future<void> _sizeGrid(Item item) async {
    final api = context.read<ApiClient>();
    final pos = context.read<PosProvider>();
    final sizes = TextEditingController();
    final colours = TextEditingController();
    final stock = TextEditingController();
    List<String> words(TextEditingController c) => c.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    String? result;
    final done = await showFormSheet(
      context,
      (_) => FormSheet(
        title: tr('Add sizes and colours'),
        subtitle: tr('Makes one product for each size and colour of {0}. Ones that already exist are left alone.', [item.name]),
        action: tr('Create'),
        onSave: () async {
          if (words(sizes).isEmpty && words(colours).isEmpty) throw ApiException(400, tr('Give at least one size or colour'));
          final r = await api.post('/items/${item.id}/variants', body: {
            'sizes': words(sizes),
            'colours': words(colours),
            if ((double.tryParse(stock.text) ?? 0) > 0) 'stock': double.parse(stock.text),
          }) as Map;
          result = tr('{0} added, {1} already there', [r['created'], r['skipped']]);
        },
        children: [
          TextFormField(controller: sizes, decoration: InputDecoration(labelText: tr('Sizes, separated by commas'), hintText: 'S, M, L, XL')),
          TextFormField(controller: colours, decoration: InputDecoration(labelText: tr('Colours, separated by commas'), hintText: 'Red, Blue')),
          TextFormField(controller: stock, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Opening stock of each (optional)'))),
        ],
      ),
    );
    sizes.dispose();
    colours.dispose();
    stock.dispose();
    if (!done || !mounted) return;
    await pos.loadItems();
    if (!mounted) return;
    _say(result ?? tr('Done'));
    Navigator.of(context).pop();
  }

  Widget _unitsSection() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr('Sell it by the box, dozen, metre or another unit as well. Stock is still counted in {0}.', [_unitText.isEmpty ? tr('pieces') : _unitText]), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        const SizedBox(height: AppSpace.sm),
        for (final u in _units)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.sm),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: TextFormField(controller: u.name, maxLength: 20, decoration: InputDecoration(labelText: tr('Unit, e.g. box'), counterText: ''), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null)),
              const SizedBox(width: AppSpace.sm),
              Expanded(flex: 2, child: TextFormField(controller: u.factor, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Holds')), validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? tr('Required') : null)),
              const SizedBox(width: AppSpace.sm),
              Expanded(flex: 3, child: TextFormField(controller: u.price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('Price (optional)')))),
              IconButton(tooltip: tr('Remove'), icon: const Icon(LucideIcons.x, size: 18), onPressed: () => setState(() => _units.remove(u))),
            ]),
          ),
        if (_units.length < 6)
          OutlinedButton.icon(
            onPressed: () => setState(() => _units.add((name: TextEditingController(), factor: TextEditingController(), price: TextEditingController()))),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: Text(tr('Add a unit')),
          ),
      ]);

  Widget _bundleSection() {
    final cost = _parts.fold<double>(0, (n, p) => n + (p.item.costPrice ?? 0) * (double.tryParse(p.quantity.text) ?? 0));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final p in _parts)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: Row(children: [
            Expanded(child: Text(p.item.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: AppSpace.sm),
            SizedBox(
              width: 80,
              child: TextFormField(
                controller: p.quantity,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.right,
                decoration: InputDecoration(labelText: tr('Quantity')),
                validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0 ? tr('Required') : null,
                onChanged: (_) => setState(() {}),
              ),
            ),
            IconButton(tooltip: tr('Remove {0}', [p.item.name]), icon: const Icon(LucideIcons.x, size: 18), onPressed: () => setState(() => _parts.remove(p))),
          ]),
        ),
      OutlinedButton.icon(
        onPressed: () async {
          final picked = await pickItem(context);
          if (picked == null || !mounted) return;
          if (picked.isBundle || picked.trackSerial || picked.id == _item?.id || _parts.any((p) => p.item.id == picked.id)) {
            _say(picked.isBundle ? tr('A bundle cannot contain another bundle') : picked.trackSerial ? tr('Products with serial numbers cannot go in a bundle') : tr('That product is already in this bundle'));
            return;
          }
          setState(() => _parts.add((item: picked, quantity: TextEditingController(text: '1'))));
        },
        icon: const Icon(LucideIcons.plus, size: 18),
        label: Text(tr('Add a product')),
      ),
      if (cost > 0) Padding(padding: const EdgeInsets.only(top: AppSpace.sm), child: Text(tr('Its parts cost {0}', [cost.toStringAsFixed(2)]), style: const TextStyle(color: AppColors.muted, fontSize: 13))),
    ]);
  }

  Widget _margin() {
    final price = double.tryParse(_price.text), cost = double.tryParse(_cost.text);
    if (price == null || cost == null || price <= 0 || cost <= 0) return const SizedBox.shrink();
    final margin = price - cost;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xs),
      child: Text(
        margin < 0 ? tr('Selling below cost: {0} lost on each', [(-margin).toStringAsFixed(2)]) : tr('Margin {0} ({1}%)', [margin.toStringAsFixed(2), (margin / price * 100).toStringAsFixed(0)]),
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: margin < 0 ? AppColors.warning : AppColors.muted),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final business = context.watch<BusinessProvider>().business;
    final advanced = business?.advancedMode ?? false;
    final wholesaleTax = business?.has('wholesaleTax') ?? false;
    final categories = context.watch<PosProvider>().categories;
    final canEdit = isManager(context.watch<AuthProvider>().role);
    const gap = SizedBox(height: AppSpace.md);
    const decimal = TextInputType.numberWithOptions(decimal: true);

    Widget section(String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.lg),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              gap,
              ...children,
            ]),
          ),
        );

    final brandF = TextFormField(controller: _brand, decoration: InputDecoration(labelText: tr('Brand (optional)')));
    final descF = TextFormField(controller: _description, maxLines: 2, maxLength: 1000, decoration: InputDecoration(labelText: tr('Description (optional)'), counterText: ''));
    final skuF = TextFormField(controller: _sku, maxLength: 64, decoration: InputDecoration(labelText: tr('SKU (optional)'), counterText: ''));
    final extraF = TextFormField(controller: _extra, decoration: InputDecoration(labelText: tr('Other barcodes (optional)'), helperText: tr('Separate with commas')));
    final packNameF = TextFormField(controller: _packName, maxLength: 12, decoration: InputDecoration(labelText: tr('Bought in, e.g. box (optional)'), counterText: ''));
    final packSizeF = TextFormField(controller: _packSize, keyboardType: decimal, decoration: InputDecoration(labelText: tr('How many in one of those')), validator: (v) => (v ?? '').trim().isEmpty || (double.tryParse(v!.trim()) ?? 0) > 0 ? null : tr('More than zero'));
    final serialF = SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Track serial numbers')), subtitle: Text(tr('For electronics and appliances')), value: _serial, onChanged: (v) => setState(() => _serial = v));
    final warrantyF = TextFormField(controller: _warranty, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('Warranty in months (optional)')), validator: (v) => (v ?? '').trim().isEmpty || (int.tryParse(v!.trim()) ?? -1) >= 0 ? null : tr('A whole number'));
    // Simple mode keeps these optional fields behind one expander. They stay
    // built, so saved values are kept and validated, and it opens when the
    // product already has any of them.
    final hasExtras = _brand.text.isNotEmpty || _description.text.isNotEmpty || _sku.text.isNotEmpty || _extra.text.isNotEmpty || _packName.text.isNotEmpty || _packSize.text.isNotEmpty || _serial || _warranty.text.isNotEmpty;
    final moreOptions = Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: AppCard(
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            maintainState: true,
            initiallyExpanded: hasExtras,
            title: Text(tr('More options'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            subtitle: Text(tr('Brand, description, SKU, other barcodes, how it is bought, serial numbers and warranty'), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            children: [
              brandF, gap, descF, gap, skuF, gap, extraF, gap, packNameF, packSizeF, serialF, warrantyF,
            ],
          ),
        ),
      ),
    );

    final title = _item != null ? tr('Edit product') : widget.parent != null ? tr('Add variant') : tr('Add product');

    return Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        if (_item != null && canEdit)
          PopupMenuButton<String>(
            tooltip: tr('Product actions'),
            onSelected: _menu,
            itemBuilder: (_) => [
              if (_item!.parentId == null) PopupMenuItem(value: 'variant', child: Text(tr('Add variant'))),
              if (_item!.parentId == null && !_item!.isBundle) PopupMenuItem(value: 'grid', child: Text(tr('Add sizes and colours'))),
              PopupMenuItem(value: 'costs', child: Text(tr('Cost history'))),
              PopupMenuItem(value: 'duplicate', child: Text(tr('Duplicate'))),
              PopupMenuItem(value: 'archive', child: Text(tr('Archive'))),
            ],
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: ElevatedButton(onPressed: _saving ? null : () => _save(), child: Text(_saving ? tr('Saving…') : _item == null ? title : tr('Save'))),
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Form(
            key: _formKey,
            // Every field stays built, so validation covers the ones off screen.
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(children: [
                section(tr('Basic information'), [
                  TextFormField(controller: _name, decoration: InputDecoration(labelText: tr('Item name')), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
                  if (widget.parent != null || _item?.parentId != null) ...[gap, TextFormField(controller: _variant, decoration: InputDecoration(labelText: tr('Variant (size, colour…)')))],
                  gap,
                  TextFormField(controller: _category, decoration: InputDecoration(labelText: tr('Category (optional)'))),
                  if (categories.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.sm),
                      child: FilterChips<String>(options: {for (final c in categories.take(8)) c: c}, selected: _category.text, onSelected: (v) => setState(() => _category.text = v)),
                    ),
                  if (advanced) ...[gap, brandF, gap, descF],
                  gap,
                  DropdownButtonFormField<String>(
                    initialValue: _unit,
                    decoration: InputDecoration(labelText: tr('Sold by')),
                    items: [for (final u in units) DropdownMenuItem(value: u, child: Text(u == 'pc' ? tr('Piece') : u)), DropdownMenuItem(value: _ownUnit, child: Text(tr('Other…')))],
                    onChanged: (v) => setState(() => _unit = v!),
                  ),
                  gap,
                  Wrap(spacing: AppSpace.md, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (_image != null) Image.memory(base64Decode(_image!), height: 56, width: 56, fit: BoxFit.cover),
                    OutlinedButton.icon(onPressed: _pickImage, icon: const Icon(LucideIcons.image, size: 18), label: Text(_image == null ? tr('Add picture') : tr('Change'))),
                    if (_image != null) TextButton(onPressed: () => setState(() => _image = null), child: Text(tr('Remove'))),
                  ]),
                ]),
                section(tr('Prices and tax'), [
                  TextFormField(controller: _price, keyboardType: decimal, decoration: InputDecoration(labelText: _unitText == 'pc' || _unitText.isEmpty ? tr('Selling price') : tr('Selling price per {0}', [_unitText])), validator: (v) => _money(v, required: true)),
                  gap,
                  TextFormField(controller: _cost, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Cost price (optional)')), validator: _money),
                  ListenableBuilder(listenable: Listenable.merge([_price, _cost]), builder: (_, __) => _margin()),
                  if (wholesaleTax) ...[
                  gap,
                  TextFormField(controller: _wholesale, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Wholesale price (optional)')), validator: _money),
                  gap,
                  TextFormField(
                    controller: _taxRate,
                    keyboardType: decimal,
                    decoration: InputDecoration(labelText: tr('{0} % (optional)', [business?.taxName ?? tr('Tax')]), helperText: tr('Empty uses the business rate of {0}%', [fmtQty(business?.taxRate ?? 0)])),
                    validator: (v) => (v ?? '').trim().isNotEmpty && (double.tryParse(v!) == null || double.parse(v) < 0 || double.parse(v) > 100) ? tr('0 to 100') : null,
                  ),
                  ],
                ]),
                section(tr('Codes'), [
                  if (advanced) ...[skuF, gap],
                  TextFormField(
                    controller: _barcode,
                    maxLength: 64,
                    decoration: InputDecoration(
                      labelText: tr('Barcode (optional)'),
                      counterText: '',
                      suffixIcon: canScanWithCamera
                          ? IconButton(
                              tooltip: tr('Scan barcode'),
                              icon: const Icon(LucideIcons.scanBarcode),
                              onPressed: () async {
                                final code = await scanBarcode(context);
                                if (code != null) _barcode.text = code;
                              },
                            )
                          : null,
                    ),
                  ),
                  if (advanced) ...[gap, extraF],
                ]),
                if (widget.parent == null && _item?.parentId == null && ((business?.has('variantsBundles') ?? false) || _bundle))
                  section(tr('Bundle'), [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('This is a bundle')),
                      subtitle: Text(tr('A kit sold as one product. Selling it takes its parts out of stock.')),
                      value: _bundle,
                      onChanged: _item != null && !_item!.isBundle ? null : (v) => setState(() => _bundle = v),
                    ),
                    if (_bundle) _bundleSection(),
                  ]),
                if ((business?.has('units') ?? false) && !_bundle && !_serial && widget.parent == null) section(tr('Other units'), [_unitsSection()]),
                if (!_bundle) section(tr('Stock'), [
                  if (_unit == _ownUnit) ...[
                    TextFormField(controller: _unitName, maxLength: 12, decoration: InputDecoration(labelText: tr('Unit name, e.g. yard'), counterText: ''), onChanged: (_) => setState(() {}), validator: (v) => (v ?? '').trim().isEmpty ? tr('Required') : null),
                    SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Can be sold in parts')), subtitle: Text(tr('Such as 1.5')), value: _fractional, onChanged: (v) => setState(() => _fractional = v)),
                  ],
                  if (advanced) ...[packNameF, packSizeF],
                  TextFormField(controller: _minStock, keyboardType: decimal, decoration: InputDecoration(labelText: tr('Warn when stock is at or below')), validator: (v) => (double.tryParse(v ?? '') ?? -1) < 0 ? tr('Enter 0 or more') : null),
                  if (advanced) ...[serialF, warrantyF],
                ]),
                if (!advanced && !_bundle) moreOptions,
                if (!_bundle) _attrSection(business?.shopCategory),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
