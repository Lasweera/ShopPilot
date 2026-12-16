import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import '../api/api_config.dart';

/// Tracks whether the device genuinely has working internet - not just
/// "a wifi/cellular radio is connected" (a phone can show a connected
/// wifi icon while that network has no real internet uplink, e.g. a
/// captive portal or a router with no upstream connection).
///
/// Three layers, because relying on any one alone has real gaps seen on
/// physical devices:
///  1. connectivity_plus - fast, tells us the moment a radio goes up/down.
///     If NO radio is up at all, we can trust "offline" immediately with
///     no further check needed.
///  2. A real DNS reachability probe - if a radio IS up, we still verify
///     actual internet by resolving a well-known host. This is what
///     catches "wifi connected, no real internet".
///  3. App-resume + periodic re-checks - some Android OEM skins don't
///     reliably deliver connectivity-changed broadcasts while backgrounded
///     (aggressive battery optimization). Re-verifying on resume and on a
///     timer catches a state change the OS broadcast silently missed.
class ConnectivityProvider extends ChangeNotifier with WidgetsBindingObserver {
  bool isOnline = true;
  StreamSubscription? _sub;
  Timer? _periodicTimer;
  void Function()? onReconnected;
  bool _started = false;

  /// Awaited by the startup screen before it shows Login/POS, so the
  /// very first screen already reflects real connectivity instead of
  /// the optimistic default.
  Future<void> start() async {
    if (_started) return;
    _started = true;

    WidgetsBinding.instance.addObserver(this);

    await _checkAndUpdate();

    _sub = Connectivity().onConnectivityChanged.listen((_) => _checkAndUpdate());

    // Safety net for missed OS broadcasts - cheap enough to run every 15s.
    _periodicTimer = Timer.periodic(const Duration(seconds: 15), (_) => _checkAndUpdate());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAndUpdate();
    }
  }

  Future<void> _checkAndUpdate() async {
    final wasOffline = !isOnline;
    final hasRadio = _resolve(await Connectivity().checkConnectivity());

    // No radio at all -> definitely offline, no need to probe further.
    final reallyOnline = hasRadio ? await _canReachInternet() : false;

    if (reallyOnline != isOnline) {
      isOnline = reallyOnline;
      notifyListeners();
      if (wasOffline && isOnline) {
        onReconnected?.call();
      }
    }
  }

  /// A real DNS lookup, not just "is a radio up". Short timeout so a
  /// dead/slow connection resolves to "offline" quickly rather than
  /// hanging the connectivity check itself.
  Future<bool> _canReachInternet() async {
    try {
      // A browser can't look up names; what matters there is whether our server answers.
      if (kIsWeb) return (await http.get(Uri.parse('${ApiConfig.baseUrl}/health')).timeout(const Duration(seconds: 5))).statusCode == 200;
      final result = await InternetAddress.lookup('one.one.one.one').timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  bool _resolve(List<ConnectivityResult> results) => results.any((r) => r != ConnectivityResult.none);

  @override
  void dispose() {
    _sub?.cancel();
    _periodicTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
