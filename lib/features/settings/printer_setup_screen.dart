import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:unified_esc_pos_printer/unified_esc_pos_printer.dart';

import '../../db/app_database.dart';

class PrinterSetupScreen extends StatefulWidget {
  final AppDatabase db;
  final bool isClient;
  final String storeId;

  const PrinterSetupScreen({
    super.key,
    required this.db,
    required this.isClient,
    this.storeId = 'store_01',
  });

  @override
  State<PrinterSetupScreen> createState() => _PrinterSetupScreenState();
}

class _PrinterSetupScreenState extends State<PrinterSetupScreen> {
  final PrinterManager _manager = PrinterManager();
  final List<PrinterDevice> _devices = [];
  StreamSubscription<PrinterConnectionState>? _stateSubscription;
  StreamSubscription<List<PrinterDevice>>? _scanSubscription;
  PrinterConnectionState _state = PrinterConnectionState.disconnected;
  bool _scanning = false;
  bool _working = false;
  int _paperWidth = 58;
  final _storeName = TextEditingController();
  final _storeAddress = TextEditingController();
  String get _deviceId => widget.isClient ? 'cashier' : 'main';

  @override
  void initState() {
    super.initState();
    _stateSubscription = _manager.stateStream.listen((state) {
      if (mounted) setState(() => _state = state);
    });
    _loadSaved();
  }

  Future<void> _loadSaved() async {
    final profile = await (widget.db.select(widget.db.storeProfiles)
          ..where((p) => p.storeId.equals(widget.storeId)))
        .getSingleOrNull();
    final printer = await (widget.db.select(widget.db.printerSettings)
          ..where((p) => p.deviceId.equals(_deviceId)))
        .getSingleOrNull();
    if (!mounted) return;
    setState(() {
      _storeName.text = profile?.storeName ?? 'Warung POS';
      _storeAddress.text = profile?.address ?? '';
      _paperWidth = printer?.paperWidth ?? 58;
    });
  }

  Future<void> _saveStoreProfile() async {
    if (_storeName.text.trim().isEmpty) {
      _message('Nama toko tidak boleh kosong.');
      return;
    }
    final existing = await (widget.db.select(widget.db.storeProfiles)
          ..where((p) => p.storeId.equals(widget.storeId)))
        .getSingleOrNull();
    final address = _storeAddress.text.trim().isEmpty ? null : _storeAddress.text.trim();
    if (existing == null) {
      await widget.db.into(widget.db.storeProfiles).insert(
        StoreProfilesCompanion.insert(
          storeId: widget.storeId,
          storeName: Value(_storeName.text.trim()),
          address: Value(address),
        ),
      );
    } else {
      // Update only editable fields so a future phone/logo field is preserved.
      await (widget.db.update(widget.db.storeProfiles)
            ..where((p) => p.id.equals(existing.id)))
          .write(StoreProfilesCompanion(
        storeName: Value(_storeName.text.trim()),
        address: Value(address),
        updatedAt: Value(DateTime.now()),
      ));
    }
    _message('Identitas toko tersimpan.');
  }

  Future<void> _savePaperWidth(int width) async {
    final existing = await (widget.db.select(widget.db.printerSettings)
          ..where((p) => p.deviceId.equals(_deviceId)))
        .getSingleOrNull();
    if (existing == null) {
      await widget.db.into(widget.db.printerSettings).insert(
        PrinterSettingsCompanion.insert(
          deviceId: _deviceId,
          paperWidth: Value(width),
        ),
      );
    } else {
      // Do not use insertOnConflictUpdate with a partial companion here:
      // omitted insert defaults could erase the saved printer connection.
      await (widget.db.update(widget.db.printerSettings)
            ..where((p) => p.id.equals(existing.id)))
          .write(PrinterSettingsCompanion(
        paperWidth: Value(width),
        updatedAt: Value(DateTime.now()),
      ));
    }
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _devices.clear();
    });
    await _scanSubscription?.cancel();
    _scanSubscription = _manager.scanAll(timeout: const Duration(seconds: 7)).listen(
      (devices) {
        if (mounted) setState(() {
          _devices
            ..clear()
            ..addAll(devices);
        });
      },
      onError: (error) {
        if (mounted) {
          setState(() => _scanning = false);
          _message('Pencarian printer gagal: $error');
        }
      },
      onDone: () {
        if (mounted) setState(() => _scanning = false);
      },
    );
  }

  String _addressOf(PrinterDevice device) => switch (device) {
    NetworkPrinterDevice(host: final host) => host,
    BluetoothPrinterDevice(address: final address) => address,
    BlePrinterDevice(deviceId: final id) => id,
    UsbPrinterDevice(identifier: final id) => id,
    _ => '',
  };

  int? _portOf(PrinterDevice device) => switch (device) {
    NetworkPrinterDevice(port: final port) => port,
    _ => null,
  };

  IconData _iconOf(PrinterDevice device) => switch (device) {
    NetworkPrinterDevice() => Icons.wifi,
    BluetoothPrinterDevice() => Icons.bluetooth_audio,
    BlePrinterDevice() => Icons.bluetooth,
    UsbPrinterDevice() => Icons.usb,
    _ => Icons.print,
  };

  Future<void> _connect(PrinterDevice device) async {
    setState(() => _working = true);
    try {
      await _manager.connect(device);
      await widget.db.into(widget.db.printerSettings).insertOnConflictUpdate(
        PrinterSettingsCompanion.insert(
          deviceId: _deviceId,
          printerType: Value(device.connectionType.name),
          printerName: Value(device.name),
          address: Value(_addressOf(device)),
          port: Value(_portOf(device)),
          paperWidth: Value(_paperWidth),
        ),
      );
      _message('Printer tersambung dan pengaturan disimpan di HP ini.');
    } catch (error) {
      _message('Tidak dapat menghubungkan printer: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _testPrint() async {
    if (_state != PrinterConnectionState.connected) {
      _message('Hubungkan printer terlebih dahulu.');
      return;
    }
    setState(() => _working = true);
    try {
      final ticket = await Ticket.create(_paperWidth == 58 ? PaperSize.mm58 : PaperSize.mm80);
      ticket.text(_storeName.text.trim().isEmpty ? 'POS WARUNG' : _storeName.text.trim());
      if (_storeAddress.text.trim().isNotEmpty) {
        await ticket.textRaster(_storeAddress.text.trim(), align: PrintAlign.center);
      }
      ticket.separator();
      ticket.text('TES CETAK BERHASIL');
      ticket.text(DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()));
      ticket.separator();
      ticket.text('Terima kasih');
      ticket.emptyLines();
      ticket.emptyLines();
      ticket.emptyLines();
      ticket.cut();
      await _manager.printTicket(ticket);
      _message('Tes cetak berhasil.');
    } catch (error) {
      _message('Tes cetak gagal: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _disconnect() async {
    await _manager.disconnect();
    _message('Printer diputus.');
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _stateSubscription?.cancel();
    _manager.dispose();
    _storeName.dispose();
    _storeAddress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = _state == PrinterConnectionState.connected;
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan Printer & Struk')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (!widget.isClient) ...[
          const Text('Identitas Toko', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          TextField(controller: _storeName, decoration: const InputDecoration(labelText: 'Nama toko')),
          TextField(controller: _storeAddress, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat toko')),
          const SizedBox(height: 8),
          FilledButton(onPressed: _saveStoreProfile, child: const Text('Simpan identitas toko')),
          const Divider(height: 28),
        ],
        const Text('Printer untuk HP ini', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        Text(widget.isClient ? 'Pengaturan printer khusus HP kasir.' : 'Pengaturan printer khusus HP utama.'),
        DropdownButtonFormField<int>(
          value: _paperWidth,
          decoration: const InputDecoration(labelText: 'Lebar kertas'),
          items: const [
            DropdownMenuItem(value: 58, child: Text('58 mm')),
            DropdownMenuItem(value: 80, child: Text('80 mm')),
          ],
          onChanged: (value) {
            final width = value ?? 58;
            setState(() => _paperWidth = width);
            _savePaperWidth(width);
          },
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: FilledButton.icon(
            onPressed: _scanning || _working ? null : _scan,
            icon: _scanning ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search),
            label: Text(_scanning ? 'Mencari...' : 'Cari Printer'),
          )),
          const SizedBox(width: 8),
          if (connected) OutlinedButton(onPressed: _working ? null : _disconnect, child: const Text('Putuskan')),
        ]),
        const SizedBox(height: 8),
        Text('Status: ${connected ? 'Terhubung' : _state.name}', style: TextStyle(
          color: connected ? Colors.green : Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        )),
        if (_devices.isEmpty && !_scanning)
          const Padding(padding: EdgeInsets.all(16), child: Text('Belum ada printer ditemukan. Bluetooth, Wi-Fi, atau USB OTG dapat dicari setelah printer dinyalakan dan siap digunakan.')),
        ..._devices.map((device) => Card(
          child: ListTile(
            leading: Icon(_iconOf(device)),
            title: Text(device.name),
            subtitle: Text('${device.connectionType.name.toUpperCase()} • ${_addressOf(device)}'),
            trailing: TextButton(onPressed: _working ? null : () => _connect(device), child: const Text('Hubungkan')),
          ),
        )),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _working || !connected ? null : _testPrint,
          icon: const Icon(Icons.receipt_long),
          label: Text(_working ? 'Memproses...' : 'Tes Cetak'),
        ),
        const SizedBox(height: 8),
        const Text('Jenis yang disiapkan: Bluetooth klasik/BLE, Wi-Fi/LAN (TCP), dan USB OTG. Untuk USB diperlukan HP yang mendukung USB host/OTG dan kabel yang sesuai.'),
      ]),
    );
  }
}
