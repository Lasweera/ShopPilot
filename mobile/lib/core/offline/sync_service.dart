import 'offline_shift.dart';
import 'package:uuid/uuid.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../api/api_client.dart';
import '../api/api_exception.dart';
import 'local_database.dart';
import '../i18n.dart';

/// Drains the outbox built up while offline, replaying each queued
/// action against the real backend in the order it happened. An action the
/// server refuses is marked 'failed' and surfaced on the Sync Status screen
/// for manual review, without blocking the rest of the queue. If the server
/// can't be reached, the run stops and everything left stays 'pending'.
class SyncService extends ChangeNotifier {
  final ApiClient api;
  SyncService(this.api);

  bool isSyncing = false;
  Timer? _resume;

  @override
  void dispose() {
    _resume?.cancel();
    super.dispose();
  }
  int pendingCount = 0;
  int failedCount = 0;

  Future<void> refreshCounts() async {
    pendingCount = await LocalDatabase.countByStatus('pending');
    failedCount = await LocalDatabase.countByStatus('failed');
    notifyListeners();
  }

  Future<void> syncNow() async {
    if (isSyncing) return;
    _resume?.cancel();
    isSyncing = true;
    notifyListeners();

    try {
      final pending = await LocalDatabase.readOutbox(status: 'pending');
      var reached = true;
      for (final row in pending) {
        final id = row['id'] as String;
        final type = row['type'] as String;
        final payload = Map<String, dynamic>.from(jsonDecode(row['payload'] as String));

        try {
          await _replay(id, type, payload);
          await LocalDatabase.markOutboxDone(id);
        } catch (e) {
          if (_shouldRetryLater(e)) {
            // Told to slow down: nothing is wrong, so the rest goes by itself in a minute.
            if (e is ApiException && e.statusCode == 429) _resume = Timer(const Duration(seconds: 65), syncNow);
            reached = false;
            break;
          }
          await LocalDatabase.markOutboxFailed(id, e.toString());
        }
      }
      if (reached && pending.isNotEmpty) {
        await LocalDatabase.setCache('lastSync', DateTime.now().toIso8601String());
        OfflineShift.refreshSoon(api);
      }
    } finally {
      isSyncing = false;
      await refreshCounts();
      onSyncFinished?.call();
    }
  }

  /// Wired by main.dart to refresh every screen's data provider once a
  /// sync run completes.
  void Function()? onSyncFinished;

  bool _shouldRetryLater(Object e) {
    if (e is ApiException) return e.isRetryable && e.statusCode != 500;
    return e is SocketException || e is TimeoutException || e is http.ClientException;
  }

  /// Sends a request now. With no connection it is kept on this device and sent later, in order.
  /// True when it was sent, false when it was kept. The body must carry a `clientRef`, so
  /// a repeat is never applied twice.
  Future<bool> sendOrQueue(String summary, String path, Map<String, dynamic> body, {Map<String, dynamic>? meta}) async {
    try {
      await api.post(path, body: body);
      return true;
    } catch (e) {
      if (!_shouldRetryLater(e)) rethrow;
      await LocalDatabase.enqueue(id: const Uuid().v4(), type: 'API_CALL', payload: {'summary': summary, 'path': path, 'body': body, if (meta != null) 'meta': meta});
      await refreshCounts();
      return false;
    }
  }

  /// Changes a saved record now. With no connection the change is kept on this device and sent later, in
  /// order. Returns what the server answered, or null when it was kept. A change sets values rather than
  /// adding to them, so sending it twice does no harm; the last change sent is the one that stands.
  Future<dynamic> patchOrQueue(String summary, String path, Map<String, dynamic> body) async {
    try {
      return await api.patch(path, body: body) ?? <String, dynamic>{};
    } catch (e) {
      if (!_shouldRetryLater(e)) rethrow;
      await LocalDatabase.enqueue(id: const Uuid().v4(), type: 'API_CALL', payload: {'summary': summary, 'path': path, 'body': body, 'method': 'PATCH'});
      await refreshCounts();
      return null;
    }
  }

  Future<void> retry(String outboxId) async {
    await LocalDatabase.retryOutbox(outboxId);
    await refreshCounts();
  }

  /// Sends a refused product change again as it was made, replacing what the other device saved.
  Future<void> sendAnyway(String outboxId) async {
    final payload = await LocalDatabase.readOutboxPayload(outboxId);
    if (payload == null) return;
    (payload['body'] as Map?)?.remove('base');
    await LocalDatabase.amendOutbox(outboxId, payload);
    await retry(outboxId);
  }

  Future<void> discard(String outboxId) async {
    await LocalDatabase.discardOutbox(outboxId);
    await refreshCounts();
  }

  Future<void> _replay(String outboxId, String type, Map<String, dynamic> queued) async {
    final payload = Map<String, dynamic>.from(await LocalDatabase.resolveIds(queued));
    if (LocalDatabase.hasLocalIds(payload)) {
      throw Exception(tr('Uses a new item or supplier that has not synced. Sync that first, then retry.'));
    }

    switch (type) {
      case 'CREATE_SALE':
        // The clientRef lets the server recognise a sale it already has.
        // Sales queued by older builds don't carry one, so use the outbox id.
        final orderBody = <String, dynamic>{'clientRef': outboxId, ...Map<String, dynamic>.from(payload['order'])};
        final order = await api.post('/orders', body: orderBody);
        // Marked offline, so the shop's oversell policy decides what happens if stock ran short meanwhile.
        await api.post('/orders/${order['id']}/checkout', body: {...Map<String, dynamic>.from(payload['checkout']), 'offline': true});
        break;
      case 'CREATE_ITEM':
        final item = await api.post('/items', body: payload);
        await LocalDatabase.saveServerId(outboxId, item['id'] as String);
        break;
      case 'CREATE_SUPPLIER':
        final supplier = await api.post('/suppliers', body: payload);
        await LocalDatabase.saveServerId(outboxId, supplier['id'] as String);
        break;
      case 'CREATE_INVENTORY':
        await api.post('/inventory', body: payload);
        break;
      case 'CREATE_PURCHASE':
        await api.post('/purchases', body: payload);
        break;
      case 'CREATE_CUSTOMER':
        // The outbox id travels as the reference, so a repeat is the same customer.
        final customer = await api.post('/customers', body: {...payload, 'clientRef': outboxId});
        await LocalDatabase.saveServerId(outboxId, customer['id'] as String);
        break;
      case 'API_CALL':
        // A customer made offline has a made-up id until it syncs; the real one goes in the address too.
        var path = payload['path'] as String;
        for (final m in RegExp(r'local-[0-9a-f-]{8,}').allMatches(path).toList().reversed) {
          final real = await LocalDatabase.getCache('idmap:${m.group(0)}');
          if (real == null) throw Exception(tr('Uses a new customer that has not synced. Sync that first, then retry.'));
          path = path.replaceRange(m.start, m.end, real);
        }
        final sendBody = Map<String, dynamic>.from(payload['body']);
        if (payload['method'] == 'PATCH') {
          await api.patch(path, body: sendBody);
        } else {
          await api.post(path, body: sendBody);
        }
        break;
      default:
        throw Exception(tr('Unknown outbox type: {0}', [type]));
    }
  }
}
