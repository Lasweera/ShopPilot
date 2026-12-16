import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/models/item.dart';
import '../../core/theme/app_theme.dart';
import '../../core/voice.dart';
import '../auth/auth_provider.dart';
import '../home/destinations.dart';
import '../insights/insights_screen.dart';
import '../pos/pos_provider.dart';
import '../pos/pos_dialogs.dart' show addItemToCart;
import 'voice_command.dart';
import '../../core/i18n.dart';

/// Say a screen's name, a product, or a question.
class VoiceButton extends StatelessWidget {
  const VoiceButton({super.key});

  Future<void> _listen(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final String? heard;
    try {
      heard = await listen(switch (appLanguage.value) { 'si' => 'si-LK', 'ta' => 'ta-LK', _ => 'en-US' });
    } on PlatformException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message ?? tr('Voice is not available on this phone.'))));
      return;
    }
    if (heard != null && context.mounted) await runVoiceCommand(context, heard);
  }

  @override
  Widget build(BuildContext context) => IconButton(tooltip: tr('Speak'), icon: const Icon(LucideIcons.mic), onPressed: () => _listen(context));
}

Future<void> runVoiceCommand(BuildContext context, String heard) async {
  final role = context.read<AuthProvider>().role;
  switch (parseCommand(heard, role, names: {for (final d in Destination.values) ...{tr(d.label): d, tr(d.shortLabel): d}})) {
    case OpenPlace(:final place):
      goTo.value = place;
    case AskQuestion(:final question):
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => InsightsScreen(question: question)));
    case FindProduct(:final words):
      final pos = context.read<PosProvider>();
      await pos.loadItems();
      if (!context.mounted) return;
      await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => VoiceResults(words: words, canSell: Destination.pos.allows(role)));
  }
}

/// The products that match, each added to the sale only after a yes.
class VoiceResults extends StatelessWidget {
  final String words;
  final bool canSell;
  const VoiceResults({super.key, required this.words, required this.canSell});

  Future<void> _add(BuildContext context, Item item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Add to the sale?')),
        content: Text('${item.name} · ${item.basePrice.toStringAsFixed(2)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('No'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Add'))),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    // Serial numbers and weights are still asked for, as at the till.
    addItemToCart(context, item);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    goTo.value = Destination.pos;
    messenger.hideCurrentSnackBar();
  }

  @override
  Widget build(BuildContext context) {
    final pos = context.watch<PosProvider>();
    final found = words.isEmpty ? <Item>[] : pos.search(words).take(20).toList();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(AppSpace.lg), children: [
          Text(tr('Heard: "{0}"', [words]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          if (found.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: AppSpace.md), child: Text(tr('No product matches. Try another name.'))),
          for (final i in found)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(i.name),
              subtitle: i.category == null ? null : Text(i.category!),
              trailing: Text(i.basePrice.toStringAsFixed(2)),
              onTap: canSell ? () => _add(context, i) : null,
            ),
        ]),
      ),
    );
  }
}
