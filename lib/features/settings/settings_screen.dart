import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../db/app_database.dart';
import 'database_backup_service.dart';

class SettingsScreen extends StatefulWidget {
  final AppDatabase db;

  const SettingsScreen({super.key, required this.db});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _loading = true;
  bool _working = false;
  int _databaseBytes = 0;
  int _photoBytes = 0;
  int _backupBytes = 0;
  int _availableBytes = 0;

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<void> _loadStorage() async {
    if (mounted) setState(() => _loading = true);
    final documents = await getApplicationDocumentsDirectory();
    final databaseFile = File(p.join(documents.path, 'pos_warung_lite.sqlite'));
    final photoDirectory = Directory(p.join(documents.path, 'product_photos'));
    final backupDirectory = Directory(p.join(documents.path, 'backups'));

    var databaseBytes = 0;
    if (await databaseFile.exists()) databaseBytes = await databaseFile.length();
    final photoBytes = await DatabaseBackupService.directorySize(photoDirectory);
    final backupBytes = await DatabaseBackupService.directorySize(backupDirectory);
    final availableBytes = await DatabaseBackupService.availableBytes();

    if (!mounted) return;
    setState(() {
      _databaseBytes = databaseBytes;
      _photoBytes = photoBytes;
      _backupBytes = backupBytes;
      _availableBytes = availableBytes;
      _loading = false;
    });
  }

  Future<void> _createAndShareBackup() async {
    setState(() => _working = true);
    try {
      final file = await DatabaseBackupService.createBackup(widget.db);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Cadangan database POS Warung',
      );
      await _loadStorage();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup gagal: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _restoreBackup() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['sqlite', 'db'],
      withData: false,
    );
    if (picked == null || picked.files.single.path == null || !mounted) return;

    final file = File(picked.files.single.path!);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pulihkan database?'),
        content: const Text(
          'Data saat ini akan diganti dengan isi file backup. POS Warung akan ditutup dan perlu dibuka kembali. Backup kondisi saat ini akan dibuat terlebih dahulu.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Pulihkan'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _working = true);
    try {
      await DatabaseBackupService.restoreBackup(widget.db, file);
    } catch (error) {
      if (mounted) {
        setState(() => _working = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pemulihan gagal: $error')),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _loadStorage();
  }

  @override
  Widget build(BuildContext context) {
    final lowStorage = _availableBytes > 0 && _availableBytes < 1024 * 1024 * 1024;
    return RefreshIndicator(
      onRefresh: _loadStorage,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Penyimpanan & Backup',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _storageRow('Database POS', _size(_databaseBytes), Icons.storage),
                    const Divider(),
                    _storageRow('Foto produk', _size(_photoBytes), Icons.image_outlined),
                    const Divider(),
                    _storageRow('Backup lokal', _size(_backupBytes), Icons.backup_outlined),
                    const Divider(),
                    _storageRow(
                      'Ruang kosong internal',
                      _availableBytes == 0 ? 'Tidak tersedia' : _size(_availableBytes),
                      Icons.phone_android,
                    ),
                  ],
                ),
              ),
            ),
            if (lowStorage)
              const Card(
                color: Color(0xFFFFF3E0),
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Peringatan: ruang kosong internal kurang dari 1 GB. Hapus file pribadi yang tidak diperlukan atau pindahkan backup ke penyimpanan lain.',
                  ),
                ),
              ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _working ? null : _createAndShareBackup,
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const Text('Backup / Simpan ke Google Drive'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _working ? null : _restoreBackup,
            icon: const Icon(Icons.settings_backup_restore),
            label: const Text('Pulihkan dari file backup'),
          ),
          if (_working)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          const SizedBox(height: 12),
          Text(
            'Backup dibuat dari database aktif. Saat tombol backup ditekan, pilih Google Drive pada menu berbagi Android untuk menyimpan salinannya.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          ),
        ],
      ),
    );
  }

  Widget _storageRow(String title, String value, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: Colors.teal),
        const SizedBox(width: 12),
        Expanded(child: Text(title)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    );
  }
}
