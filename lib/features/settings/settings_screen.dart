import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../db/app_database.dart';
import 'database_backup_service.dart';
import 'lan_pos_server.dart';
import 'lan_pos_client.dart';
import 'printer_setup_screen.dart';

class SettingsScreen extends StatefulWidget {
  final AppDatabase db;
  final bool lanClientMode;

  const SettingsScreen({super.key, required this.db, this.lanClientMode = false});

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
  late final LanPosServer _lanServer;
  bool _serverRunning = false;
  bool _serverBusy = false;
  List<String> _serverAddresses = [];
  String? _serverToken;
  final _clientUrlCtrl = TextEditingController();
  final _clientTokenCtrl = TextEditingController();
  bool _clientConfigured = false;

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
    final lanPhotoDirectory = Directory(p.join(documents.path, 'lan_product_photos'));
    final backupDirectory = Directory(p.join(documents.path, 'backups'));

    var databaseBytes = 0;
    if (await databaseFile.exists()) databaseBytes = await databaseFile.length();
    final photoBytes = await DatabaseBackupService.directorySize(photoDirectory) +
        await DatabaseBackupService.directorySize(lanPhotoDirectory);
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

  Future<void> _createBackup() async {
    setState(() => _working = true);
    try {
      final file = await DatabaseBackupService.createBackup(widget.db);
      await _loadStorage();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup tersimpan lokal: ${p.basename(file.path)}')),
        );
      }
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

  Future<void> _manageOldBackups() async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, 'backups'));
    final backups = <File>[];
    if (await directory.exists()) {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.sqlite')) backups.add(entity);
      }
    }
    backups.sort((a, b) => b.path.compareTo(a.path));
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) {
          return AlertDialog(
            title: const Text('Kelola backup lokal'),
            content: SizedBox(
              width: double.maxFinite,
              child: backups.isEmpty
                  ? const Text('Belum ada backup lokal. Buat backup terlebih dahulu.')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        Text(
                          backups.length == 1
                              ? 'Tersisa 1 backup lokal. Backup terbaru dipertahankan sebagai cadangan dan tidak dapat dihapus.'
                              : 'Tersimpan ${backups.length} backup lokal. Backup terbaru dilindungi dan tidak dapat dihapus.',
                        ),
                        const SizedBox(height: 8),
                        ...backups.asMap().entries.map((entry) {
                          final index = entry.key;
                          final backup = entry.value;
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(p.basename(backup.path)),
                            subtitle: FutureBuilder<int>(
                              future: backup.length(),
                              builder: (context, snapshot) => Text(
                                snapshot.hasData ? _size(snapshot.data!) : 'Memeriksa ukuran...',
                              ),
                            ),
                            trailing: index == 0
                                ? const Icon(Icons.lock_outline, color: Colors.grey)
                                : IconButton(
                                    tooltip: 'Hapus backup lama',
                                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                                    onPressed: () async {
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (confirmContext) => AlertDialog(
                                          title: const Text('Hapus backup ini?'),
                                          content: Text('File ${p.basename(backup.path)} akan dihapus permanen.'),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(confirmContext, false),
                                              child: const Text('Batal'),
                                            ),
                                            FilledButton(
                                              onPressed: () => Navigator.pop(confirmContext, true),
                                              child: const Text('Hapus'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirmed != true) return;
                                      try {
                                        await backup.delete();
                                        backups.removeAt(index);
                                        refreshDialog(() {});
                                        await _loadStorage();
                                      } catch (error) {
                                        if (mounted) {
                                          ScaffoldMessenger.of(this.context).showSnackBar(
                                            SnackBar(content: Text('Gagal menghapus backup: $error')),
                                          );
                                        }
                                      }
                                    },
                                  ),
                          );
                        }),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Tutup'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _restoreBackup() async {
    final documents = await getApplicationDocumentsDirectory();
    final backupDirectory = Directory(p.join(documents.path, 'backups'));
    final backups = <File>[];
    if (await backupDirectory.exists()) {
      await for (final entity in backupDirectory.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.sqlite')) backups.add(entity);
      }
    }
    backups.sort((a, b) => b.path.compareTo(a.path));
    if (!mounted) return;
    if (backups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum ada backup lokal. Buat backup terlebih dahulu.')),
      );
      return;
    }
    final file = await showDialog<File>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pilih backup lokal'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: backups.map((backup) => ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: Text(p.basename(backup.path)),
              subtitle: FutureBuilder<int>(
                future: backup.length(),
                builder: (context, snapshot) => Text(
                  snapshot.hasData ? _size(snapshot.data!) : 'Memeriksa ukuran...',
                ),
              ),
              onTap: () => Navigator.pop(ctx, backup),
            )).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
        ],
      ),
    );
    if (file == null || !mounted) return;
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

  Future<void> _loadLanClientConfig() async {
    final config = await LanPosClient().loadConfig();
    if (!mounted || config == null) return;
    setState(() {
      _clientUrlCtrl.text = config['url'] ?? '';
      _clientTokenCtrl.text = config['token'] ?? '';
      _clientConfigured = true;
    });
  }

  Future<void> _connectCashierClient() async {
    setState(() => _serverBusy = true);
    try {
      final client = LanPosClient();
      await client.testConnection(_clientUrlCtrl.text, _clientTokenCtrl.text);
      await client.saveConfig(_clientUrlCtrl.text, _clientTokenCtrl.text);
      if (mounted) {
        setState(() => _clientConfigured = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Koneksi tersimpan. Tutup lalu buka ulang aplikasi agar menu berubah ke mode kasir jaringan.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Koneksi gagal: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _serverBusy = false);
    }
  }

  Future<void> _disconnectCashierClient() async {
    await LanPosClient().clearConfig();
    if (mounted) {
      setState(() {
        _clientConfigured = false;
        _clientTokenCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengaturan koneksi dihapus. Tutup lalu buka ulang aplikasi untuk kembali ke mode lokal.')),
      );
    }
  }

  Future<void> _startLanServer() async {
    setState(() => _serverBusy = true);
    try {
      final addresses = await _lanServer.start();
      final token = await _lanServer.ensureToken();
      if (!mounted) return;
      setState(() {
        _serverRunning = true;
        _serverAddresses = addresses;
        _serverToken = token;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Server lokal gagal dinyalakan: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _serverBusy = false);
    }
  }

  Future<void> _stopLanServer() async {
    setState(() => _serverBusy = true);
    try {
      await _lanServer.stop();
      if (mounted) {
        setState(() {
          _serverRunning = false;
          _serverAddresses = [];
          _serverToken = null;
        });
      }
    } finally {
      if (mounted) setState(() => _serverBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _lanServer = LanPosServer(widget.db);
    if (!widget.lanClientMode) _loadStorage();
    _loadLanClientConfig();
  }

  @override
  void dispose() {
    _lanServer.stop();
    _clientUrlCtrl.dispose();
    _clientTokenCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lowStorage = _availableBytes > 0 && _availableBytes < 1024 * 1024 * 1024;
    return RefreshIndicator(
      onRefresh: widget.lanClientMode ? _loadLanClientConfig : _loadStorage,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.lanClientMode) ...[
            const Text('Perangkat Kasir Jaringan', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('HP ini terhubung sebagai kasir. Data barang, stok, dan transaksi tersimpan di HP utama. Backup dan pengelolaan barang dilakukan dari HP utama.'),
              ),
            ),
          ] else ...[
            const Text('Penyimpanan & Backup', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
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
                      _storageRow('Ruang kosong internal', _availableBytes == 0 ? 'Tidak tersedia' : _size(_availableBytes), Icons.phone_android),
                    ],
                  ),
                ),
              ),
              if (lowStorage)
                const Card(
                  color: Color(0xFFFFF3E0),
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Peringatan: ruang kosong internal kurang dari 1 GB. Hapus file pribadi yang tidak diperlukan atau pindahkan backup ke penyimpanan lain.'),
                  ),
                ),
            ],
            const SizedBox(height: 20),
            const Text('Server Lokal Multi-HP', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.wifi, color: _serverRunning ? Colors.green : Colors.grey),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_serverRunning ? 'Server aktif' : 'Server tidak aktif', style: const TextStyle(fontWeight: FontWeight.bold))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text('Nyalakan hanya saat HP kasir lain akan terhubung. Semua HP harus memakai Wi-Fi atau hotspot yang sama.', style: TextStyle(fontSize: 12)),
                    const SizedBox(height: 10),
                    if (_serverRunning) ...[
                      if (_serverAddresses.isEmpty)
                        const Text('Alamat jaringan belum terdeteksi. Pastikan Wi-Fi/hotspot aktif lalu coba mulai ulang server.')
                      else
                        ..._serverAddresses.map((ip) => SelectableText('Alamat server: http://$ip:8765')),
                      const SizedBox(height: 8),
                      const Text('Kode akses perangkat kasir:', style: TextStyle(fontWeight: FontWeight.w600)),
                      SelectableText(_serverToken ?? '', style: const TextStyle(fontSize: 12)),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _serverToken == null ? null : () => Clipboard.setData(ClipboardData(text: _serverToken!)),
                          icon: const Icon(Icons.copy),
                          label: const Text('Salin kode akses'),
                        ),
                      ),
                      const Text('Jangan bagikan kode ini ke orang di luar jaringan warung. Matikan server setelah selesai dipakai.', style: TextStyle(fontSize: 11, color: Colors.deepOrange)),
                    ],
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: _serverBusy ? null : (_serverRunning ? _stopLanServer : _startLanServer),
                      icon: Icon(_serverRunning ? Icons.stop_circle_outlined : Icons.play_circle_outline),
                      label: Text(_serverBusy ? 'Memproses...' : (_serverRunning ? 'Matikan server' : 'Nyalakan server')),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text('Hubungkan HP Kasir', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_clientConfigured ? 'Mode kasir jaringan aktif' : 'Mode kasir jaringan belum diatur', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text('Isi alamat dan kode akses dari HP utama. Saat terhubung, katalog dan transaksi kasir memakai database HP utama.', style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _clientUrlCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(labelText: 'Alamat server (contoh http://192.168.1.2:8765)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _clientTokenCtrl,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Kode akses dari HP utama', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _serverBusy ? null : _connectCashierClient,
                    icon: const Icon(Icons.link),
                    label: Text(_serverBusy ? 'Menguji koneksi...' : 'Simpan & uji koneksi'),
                  ),
                  if (_clientConfigured)
                    OutlinedButton.icon(
                      onPressed: _serverBusy ? null : _disconnectCashierClient,
                      icon: const Icon(Icons.link_off),
                      label: const Text('Putuskan dari HP utama'),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PrinterSetupScreen(db: widget.db, isClient: widget.lanClientMode),
            )),
            icon: const Icon(Icons.print),
            label: const Text('Pengaturan Printer & Struk'),
          ),
          if (!widget.lanClientMode) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _working ? null : _createBackup,
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Buat Backup Lokal'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _working ? null : _manageOldBackups,
              icon: const Icon(Icons.delete_sweep_outlined),
              label: const Text('Kelola / Hapus Backup Lama'),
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
              'Backup disimpan di penyimpanan internal aplikasi. Gunakan Pulihkan dari Backup Lokal untuk menguji pemulihan tanpa membagikan file ke aplikasi lain.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
          ],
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
