import 'core/offline/offline_shift.dart';
import 'core/license/license_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'core/api/api_client.dart';
import 'core/i18n.dart';
import 'core/theme/app_theme.dart';
import 'core/session_reset.dart';
import 'core/offline/connectivity_provider.dart';
import 'core/offline/desktop_database.dart';
import 'core/offline/sync_service.dart';
import 'features/auth/auth_provider.dart';
import 'features/auth/login_screen.dart';
import 'features/pos/pos_provider.dart';
import 'features/home/home_shell.dart';
import 'features/inventory/inventory_provider.dart';
import 'features/suppliers/suppliers_provider.dart';
import 'features/purchases/purchases_provider.dart';
import 'features/staff/staff_provider.dart';
import 'features/orders/order_history_provider.dart';
import 'features/business/business_provider.dart';
import 'features/dashboard/dashboard_provider.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  // Inter's licence has to travel with the font.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Inter'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  WidgetsFlutterBinding.ensureInitialized();
  await setUpDesktopDatabase();
  loadLanguage().whenComplete(() => runApp(const ShopPilotApp()));
}

class ShopPilotApp extends StatelessWidget {
  const ShopPilotApp({super.key});

  @override
  Widget build(BuildContext context) {
    final apiClient = ApiClient();
    final connectivity = ConnectivityProvider();
    final syncService = SyncService(apiClient);

    return MultiProvider(
      providers: [
        Provider<ApiClient>.value(value: apiClient),
        ChangeNotifierProvider.value(value: connectivity),
        ChangeNotifierProvider.value(value: syncService),
        ChangeNotifierProvider(create: (_) => AuthProvider(apiClient, connectivity)),
        ChangeNotifierProvider(create: (_) => PosProvider(apiClient, connectivity)),
        ChangeNotifierProvider(create: (_) => InventoryProvider(apiClient, connectivity)),
        ChangeNotifierProvider(create: (_) => SuppliersProvider(apiClient, connectivity)),
        ChangeNotifierProvider(create: (_) => PurchasesProvider(apiClient, connectivity)),
        ChangeNotifierProvider(create: (_) => StaffProvider(apiClient)),
        ChangeNotifierProvider(create: (_) => OrderHistoryProvider(apiClient, connectivity)),
        ChangeNotifierProvider(create: (_) => BusinessProvider(apiClient)),
        ChangeNotifierProvider(create: (_) => LicenseProvider(apiClient)),
        ChangeNotifierProvider(create: (_) => DashboardProvider(apiClient)),
      ],
      child: Builder(
        builder: (context) {
          apiClient.onUnauthorized = () {
            resetSessionAndData(context).then((_) {
              navigatorKey.currentState?.pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (route) => false);
            });
          };

          apiClient.onLicenseBlocked = () => context.read<LicenseProvider>().refresh();
          apiClient.onCashChanged = () => OfflineShift.refreshSoon(apiClient);

          syncService.onSyncFinished = () {
            context.read<PosProvider>().loadItems();
            context.read<InventoryProvider>().loadAll();
            context.read<OrderHistoryProvider>().loadCompleted();
          };
          connectivity.onReconnected = () => syncService.syncNow();

          return MaterialApp(
            navigatorKey: navigatorKey,
            builder: (context, child) => _Redraw(child: child!),
            title: 'ShopPilot',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light,
            home: const _StartupGate(),
          );
        },
      ),
    );
  }
}

class _StartupGate extends StatefulWidget {
  const _StartupGate();

  @override
  State<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<_StartupGate> {
  bool? _hasSession;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    // Wait for the real connectivity check to finish before showing any
    // screen - otherwise the login/POS screen can briefly (or, on a slow
    // physical device, not-so-briefly) show the optimistic default
    // instead of the device's actual connection state.
    await context.read<ConnectivityProvider>().start();
    await context.read<SyncService>().refreshCounts();
    final hasSession = await context.read<AuthProvider>().tryRestoreSession();
    if (!mounted) return;
    setState(() => _hasSession = hasSession);
    // Work left over from last time goes now; otherwise it would wait for the connection to drop and come back.
    final sync = context.read<SyncService>();
    if (hasSession && context.read<ConnectivityProvider>().isOnline && sync.pendingCount > 0) sync.syncNow();
  }

  @override
  Widget build(BuildContext context) {
    if (_hasSession == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return _hasSession! ? const HomeShell() : const LoginScreen();
  }
}

/// Draws everything again when the language is changed.
class _Redraw extends StatefulWidget {
  final Widget child;
  const _Redraw({required this.child});

  @override
  State<_Redraw> createState() => _RedrawState();
}

class _RedrawState extends State<_Redraw> {
  @override
  void initState() {
    super.initState();
    appLanguage.addListener(_redraw);
  }

  @override
  void dispose() {
    appLanguage.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() => redrawAll(context);

  @override
  Widget build(BuildContext context) => widget.child;
}
