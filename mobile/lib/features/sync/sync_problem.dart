import 'dart:convert';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/widgets.dart';
import '../../core/i18n.dart';

/// What a refused change means in plain words, and what the owner can do about it.
class SyncProblem {
  final String what;
  final String advice;
  /// False when trying again cannot help until something else is fixed.
  final bool retryHelps;
  const SyncProblem(this.what, this.advice, {this.retryHelps = true});
}

/// Turns the server's refusal (or our own note about a dependency) into something a shop owner can act on.
SyncProblem explainSyncError(String? raw) {
  final text = (raw ?? '').trim();
  final t = text.toLowerCase();
  if (t.contains('changed on another device')) {
    return SyncProblem(text, tr('Send yours anyway to replace their change, or discard yours to keep theirs.'), retryHelps: false);
  }
  if (t.contains('has not synced')) {
    return SyncProblem(tr('It depends on something made offline that has not reached the server yet.'), tr('Send the waiting items first, then try this one again.'));
  }
  if (t.contains('not enough') || t.contains('out of stock') || t.contains('not in stock')) {
    return SyncProblem(tr('There was not enough stock when this reached the server. Another till may have sold it first.'), tr('Check the real stock. If you do have it, add the stock and try again. If the goods were not handed over, discard this.'));
  }
  if (t.contains('licen') || t.contains('suspend')) {
    return SyncProblem(tr('The licence does not allow this right now.'), tr('Contact ShopPilot support. Your waiting items are kept on this device.'), retryHelps: false);
  }
  if (t.contains('shift')) {
    return SyncProblem(tr('There was no open shift for this when it was sent.'), tr('Open a shift, then try again.'));
  }
  if (t.contains('permission') || t.contains('not allowed') || t.contains('forbidden') || t.contains('role')) {
    return SyncProblem(tr('The person who made this is not allowed to do it.'), tr('Ask the owner to check the role, then try again, or discard it.'), retryHelps: false);
  }
  if (t.contains('already')) {
    return SyncProblem(tr('The server already has this, or something that clashes with it.'), tr('Look for it in the lists. If it is there, discard this copy.'), retryHelps: false);
  }
  return SyncProblem(text.isEmpty ? tr('The server did not accept this.') : text, tr('Try again. If it keeps failing, note the details and discard it.'));
}

/// One line saying what a queued change is.
String describeQueued(String type, Map<String, dynamic> payload) {
  String? named(String key) => payload[key]?.toString().trim().isEmpty ?? true ? null : payload[key].toString();
  switch (type) {
    case 'CREATE_SALE': return tr('Sale');
    case 'CREATE_ITEM': return named('name') == null ? tr('New item') : tr('New item: {0}', [named('name')!]);
    case 'CREATE_SUPPLIER': return named('name') == null ? tr('New supplier') : tr('New supplier: {0}', [named('name')!]);
    case 'CREATE_INVENTORY': return tr('Stock restock');
    case 'CREATE_PURCHASE': return tr('Purchase');
    case 'CREATE_CUSTOMER': return named('name') == null ? tr('New customer') : tr('New customer: {0}', [named('name')!]);
    case 'API_CALL': return '${payload['summary'] ?? tr('Change')}';
    default: return type;
  }
}

IconData queuedIcon(String type) {
  switch (type) {
    case 'CREATE_SALE': return LucideIcons.store;
    case 'CREATE_ITEM': return LucideIcons.package;
    case 'CREATE_SUPPLIER': return LucideIcons.truck;
    case 'CREATE_INVENTORY': return LucideIcons.boxes;
    case 'CREATE_PURCHASE': return LucideIcons.clipboardList;
    case 'CREATE_CUSTOMER': return LucideIcons.user;
    default: return LucideIcons.refreshCw;
  }
}

Map<String, dynamic> queuedPayload(Map<String, dynamic> entry) {
  try {
    return Map<String, dynamic>.from(jsonDecode(entry['payload'] as String) as Map);
  } catch (_) {
    return {};
  }
}

String shortDateTime(String? iso) {
  final t = DateTime.tryParse(iso ?? '');
  if (t == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}';
}
