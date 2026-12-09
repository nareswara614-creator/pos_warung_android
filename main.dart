import 'package:flutter/material.dart';
import 'db/app_database.dart';
import 'db/sample_warung_seeder.dart';
import 'features/backup/backup_screen.dart';
import 'features/crm/crm_screen.dart';
import 'features/hardware/thermal_printer_service.dart';
import 'features/inventory/inventory_screen.dart';
import 'features/pos/pos_screen.dart';
import 'features/reports/reports_screen.dart';
import 'features/shift/shift_screen.dart';
import 'features/vision/ai_vision_service.dart';
import 'features/vision/vision_scan_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PosWarungApp());
}

class PosWarungApp extends StatelessWidget {
  const PosWarungApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'POS Warung Full Offline',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const PosShellPage(),
    );
  }
}

class PosShellPage extends StatefulWidget {
  const PosShellPage({super.key});

  @override
  State<PosShellPage> createState() => _PosShellPageState();
}

class _PosShellPageState extends State<PosShellPage> {
  final AppDatabase _db = AppDatabase();
  final ThermalPrinterService _printerService = ThermalPrinterService();
  final List<StoreOption> _stores = const [
    StoreOption(id: 'STORE_1', name: 'Warung Pusat'),
    StoreOption(id: 'STORE_2', name: 'Warung Cabang 2'),
  ];

  late final AiVisionService _visionService;

  String _activeStoreId = 'STORE_1';
  UserRole _viewerRole = UserRole.owner;
  Shift? _activeShift;
  int _navIndex = 0;

  final String _actorId = 'USR_01';
  final String _actorName = 'Admin / Kasir Utama';

  @override
  void initState() {
    super.initState();
    _visionService = AiVisionService(
      db: _db,
      visionEndpoint: Uri.parse('https://api.contoh-pos-warung.local/v1/vision'),
      authTokenProvider: () => 'LOCAL_DEVICE_SESSION',
    );
    SampleWarungSeeder(_db).seedIfEmpty(storeId: _activeStoreId).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _printerService.dispose();
    _db.close();
    super.dispose();
  }

  String get _activeStoreName => _stores
      .firstWhere((s) => s.id == _activeStoreId, orElse: () => _stores.first)
      .name;

  @override
  Widget build(BuildContext context) {
    final isTablet = MediaQuery.of(context).size.width >= 800;

    final pages = [
      PosScreen(
        db: _db,
        storeId: _activeStoreId,
        storeName: _activeStoreName,
        shiftId: _activeShift?.id ?? 'SHIFT_STANDBY',
        cashierId: _actorId,
        cashierName: _actorName,
        printerService: _printerService,
      ),
      ShiftScreen(
        db: _db,
        storeId: _activeStoreId,
        storeName: _activeStoreName,
        actorId: _actorId,
        actorName: _actorName,
        activeShift: _activeShift,
        onShiftChanged: (s) => setState(() => _activeShift = s),
      ),
      CrmScreen(
        db: _db,
        storeId: _activeStoreId,
        storeName: _activeStoreName,
        actorId: _actorId,
        actorName: _actorName,
      ),
      ReportsScreen(
        db: _db,
        storeId: _activeStoreId,
        storeName: _activeStoreName,
        viewerRole: _viewerRole,
      ),
      InventoryScreen(
        db: _db,
        stores: _stores,
        activeStoreId: _activeStoreId,
        viewerRole: _viewerRole,
        onStoreChanged: (id) => setState(() {
          _activeStoreId = id;
          _activeShift = null;
        }),
        onRoleChanged: (role) => setState(() => _viewerRole = role),
      ),
      BackupScreen(
        db: _db,
        activeStoreId: _activeStoreId,
        activeStoreName: _activeStoreName,
        viewerRole: _viewerRole,
      ),
    ];

    const destinations = [
      NavigationDestination(icon: Icon(Icons.point_of_sale), label: 'Kasir'),
      NavigationDestination(icon: Icon(Icons.schedule), label: 'Shift'),
      NavigationDestination(icon: Icon(Icons.people_alt), label: 'CRM/Bon'),
      NavigationDestination(icon: Icon(Icons.assessment), label: 'Laporan'),
      NavigationDestination(icon: Icon(Icons.storefront), label: 'Toko/Stok'),
      NavigationDestination(icon: Icon(Icons.bluetooth_audio), label: 'Backup'),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text('$_activeStoreName • ${_viewerRole.name.toUpperCase()}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.document_scanner),
            tooltip: 'AI Vision Scan',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => VisionScanScreen(
                    visionService: _visionService,
                    db: _db,
                    storeId: _activeStoreId,
                    actorId: _actorId,
                    actorName: _actorName,
                    role: _viewerRole,
                  ),
                ),
              ).then((_) => setState(() {}));
            },
          ),
          IconButton(
            icon: const Icon(Icons.bluetooth_audio),
            tooltip: 'Backup & Kirim File (Bluetooth)',
            onPressed: () => setState(() => _navIndex = 5),
          ),
        ],
      ),
      body: isTablet
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _navIndex,
                  labelType: NavigationRailLabelType.all,
                  onDestinationSelected: (i) => setState(() => _navIndex = i),
                  destinations: destinations
                      .map((d) => NavigationRailDestination(
                            icon: d.icon,
                            label: Text(d.label),
                          ))
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: pages[_navIndex]),
              ],
            )
          : pages[_navIndex],
      bottomNavigationBar: isTablet
          ? null
          : NavigationBar(
              selectedIndex: _navIndex,
              labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
              onDestinationSelected: (i) => setState(() => _navIndex = i),
              destinations: destinations,
            ),
    );
  }
}
