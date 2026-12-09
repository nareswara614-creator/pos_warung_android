import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../db/app_database.dart';
import 'backup_file_service.dart';

class BackupScreen extends StatefulWidget {
  final AppDatabase db;
  final String activeStoreId;
  final String activeStoreName;
  final UserRole viewerRole;

  const BackupScreen({
    super.key,
    required this.db,
    required this.activeStoreId,
    required this.activeStoreName,
    required this.viewerRole,
  });

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  late final BackupFileService _backupService;
  bool _busy = false;
  String? _lastStatus;
  File? _lastExportedFile;

  @override
  void initState() {
    super.initState();
    _backupService = BackupFileService(widget.db);
  }

  Future<void> _export({required bool allStores}) async {
    setState(() => _busy = true);
    try {
      final file = await _backupService.exportAndShareBackup(
        storeId: allStores ? null : widget.activeStoreId,
      );
      if (!mounted) return;
      setState(() {
        _lastExportedFile = file;
        _lastStatus = 'Backup dibuat: ${file.path.split('/').last}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _lastStatus = 'Gagal ekspor backup: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      final path = picked?.files.single.path;
      if (path == null) {
        setState(() => _busy = false);
        return;
      }

      final res = await _backupService.importFromFile(File(path));
      if (!mounted) return;
      setState(() {
        _lastStatus =
            'Impor berhasil (${res.totalRecords} data: ${res.importedTransactions} trx, ${res.importedProducts} produk, ${res.importedCustomers} pelanggan).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _lastStatus = 'Gagal impor backup: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = widget.viewerRole == UserRole.owner;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Ekspor & Kirim Data Antar Perangkat (Offline)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Hasilkan file backup (.json) lalu kirim langsung via Bluetooth, WhatsApp, atau salin ke HP/Tablet/Laptop lain tanpa internet.',
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.bluetooth_audio),
                    label: Text('Ekspor & Kirim (${widget.activeStoreName})'),
                    onPressed: _busy ? null : () => _export(allStores: false),
                  ),
                ),
                if (isOwner) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.folder_copy),
                      label: const Text('Ekspor Semua Cabang (.json)'),
                      onPressed: _busy ? null : () => _export(allStores: true),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Impor File Backup ke Perangkat Ini',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Pilih file backup (.json) yang diterima lewat Bluetooth atau penyimpanan lokal untuk menggabungkan data transaksi, stok, kasbon, dan shift.',
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.file_open),
                    label: const Text('Pilih & Impor File Backup (.json)'),
                    onPressed: _busy ? null : _import,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 16),
          const Center(child: CircularProgressIndicator()),
        ],
        if (_lastStatus != null) ...[
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(_lastStatus!),
              subtitle:
                  _lastExportedFile != null ? Text(_lastExportedFile!.path) : null,
            ),
          ),
        ],
      ],
    );
  }
}
