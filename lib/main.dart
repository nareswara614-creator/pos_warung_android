import 'package:flutter/material.dart';
import 'db/app_database.dart';
import 'db/sample_warung_seeder.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/inventory/inventory_screen.dart';
import 'features/pos/pos_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/reports/lan_history_screen.dart';
import 'features/finance/finance_screen.dart';
import 'features/finance/lan_finance_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/settings/lan_pos_client.dart';
import 'features/vision/ai_vision_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PosWarungBootstrap());
}

class PosWarungBootstrap extends StatefulWidget {
  const PosWarungBootstrap({super.key});

  @override
  State<PosWarungBootstrap> createState() => _PosWarungBootstrapState();
}

class _PosWarungBootstrapState extends State<PosWarungBootstrap> {
  Object? _startupError;
  bool _loading = true;
  AppDatabase? _db;
  bool? _lanClientMode;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _startupError = null;
      });
    }
    try {
      final db = _db ??= AppDatabase();
      // Do not let secure-storage initialization hold Android on the native
      // splash screen indefinitely. A timeout shows a recoverable startup
      // screen without silently switching a configured cashier to local mode.
      final lanClientConfig = await LanPosClient()
          .loadConfig()
          .timeout(const Duration(seconds: 12));
      if (lanClientConfig == null) {
        await SampleWarungSeeder.seedIfEmpty(db, storeId: 'store_01')
            .timeout(const Duration(seconds: 20));
      }
      if (!mounted) return;
      setState(() {
        _lanClientMode = lanClientConfig != null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _startupError = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'POS Warung Lite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: _db != null && _lanClientMode != null
          ? HomeShell(db: _db!, lanClientMode: _lanClientMode!)
          : Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: _loading
                  ? const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Menyiapkan POS Warung...'),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 48),
                        const SizedBox(height: 12),
                        const Text(
                          'Aplikasi belum berhasil dimulai',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Pemeriksaan konfigurasi atau database melewati batas waktu atau mengalami kendala. Data tidak dihapus dan mode kasir tidak diubah.',
                          textAlign: TextAlign.center,
                        ),
                        if (_startupError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _startupError.toString(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _initialize,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Coba lagi'),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class PosWarungApp extends StatelessWidget {
  final AppDatabase db;
  final bool lanClientMode;

  const PosWarungApp({super.key, required this.db, required this.lanClientMode});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'POS Warung Lite',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: HomeShell(db: db, lanClientMode: lanClientMode),
    );
  }
}

class HomeShell extends StatefulWidget {
  final AppDatabase db;
  final bool lanClientMode;

  const HomeShell({super.key, required this.db, required this.lanClientMode});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final String _activeStoreId = 'store_01';
  String _activeStoreName = 'Warung POS';
  late final AiVisionService _visionService;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _visionService = AiVisionService(db: widget.db);
    _loadStoreProfile();
  }

  Future<void> _loadStoreProfile() async {
    try {
      if (widget.lanClientMode) {
        final remote = await LanPosClient().fetchStoreProfile();
        final name = (remote['storeName'] ?? 'Warung POS').toString();
        await widget.db.into(widget.db.storeProfiles).insertOnConflictUpdate(
          StoreProfilesCompanion.insert(
            storeId: _activeStoreId,
            storeName: Value(name),
            address: Value((remote['address'] ?? '').toString().trim().isEmpty
                ? null
                : (remote['address'] ?? '').toString()),
            phone: Value((remote['phone'] ?? '').toString().trim().isEmpty
                ? null
                : (remote['phone'] ?? '').toString()),
          ),
        );
        if (mounted) setState(() => _activeStoreName = name);
        return;
      }
      final profile = await (widget.db.select(widget.db.storeProfiles)
            ..where((p) => p.storeId.equals(_activeStoreId)))
          .getSingleOrNull();
      if (mounted && profile != null) setState(() => _activeStoreName = profile.storeName);
    } catch (_) {
      // Keep the local fallback name if the main phone is temporarily offline.
    }
  }

  @override
  Widget build(BuildContext context) {
    final cashierScreen = PosScreen(
      db: widget.db,
      storeId: _activeStoreId,
      storeName: _activeStoreName,
      visionService: _visionService,
    );
    final screens = widget.lanClientMode
        ? <Widget>[cashierScreen, LanHistoryScreen(db: widget.db, storeId: _activeStoreId), const LanFinanceScreen(), SettingsScreen(db: widget.db, lanClientMode: widget.lanClientMode)]
        : <Widget>[
            DashboardScreen(db: widget.db, storeId: _activeStoreId),
            cashierScreen,
            InventoryScreen(db: widget.db, storeId: _activeStoreId, visionService: _visionService),
            ReportsScreen(db: widget.db, storeId: _activeStoreId),
            FinanceScreen(db: widget.db, storeId: _activeStoreId),
            SettingsScreen(db: widget.db),
          ];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.lanClientMode ? 'Kasir Jaringan' : _activeStoreName, style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: screens,
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: const NavigationBarThemeData(
          height: 68,
          labelTextStyle: WidgetStatePropertyAll(
            TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
          ),
          iconTheme: WidgetStatePropertyAll(IconThemeData(size: 22)),
        ),
        child: NavigationBar(
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: _selectedIndex.clamp(0, screens.length - 1),
          onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
          destinations: widget.lanClientMode
              ? const [
                  NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Kasir'),
                  NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Riwayat'),
                  NavigationDestination(icon: Icon(Icons.account_balance_outlined), label: 'Dana'),
                  NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Setelan'),
                ]
              : const [
                  NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Beranda'),
                  NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Kasir'),
                  NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Barang'),
                  NavigationDestination(icon: Icon(Icons.receipt_long), label: 'Riwayat'),
                  NavigationDestination(icon: Icon(Icons.account_balance), label: 'Dana'),
                  NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Setelan'),
                ],
        ),
      ),
    );
  }
}
