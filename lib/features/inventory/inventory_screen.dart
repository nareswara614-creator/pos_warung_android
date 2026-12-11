import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';
import '../vision/ai_vision_service.dart';
import '../vision/vision_scan_screen.dart';

class InventoryScreen extends StatefulWidget {
  final AppDatabase db;
  final String storeId;
  final AiVisionService? visionService;

  const InventoryScreen({
    super.key,
    required this.db,
    required this.storeId,
    this.visionService,
  });

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _rupiah = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  List<Product> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await (widget.db.select(widget.db.products)
          ..where((p) => p.storeId.equals(widget.storeId))
          ..orderBy([(p) => OrderingTerm.asc(p.name)]))
        .get();
    if (mounted) setState(() => _items = rows);
  }

  Future<void> _deleteProduct(Product product) async {
    final linkedItems = await (widget.db.select(widget.db.transactionItems)
          ..where((item) => item.productId.equals(product.id)))
        .get();

    if (!mounted) return;
    if (linkedItems.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Barang tidak dapat dihapus'),
          content: Text(
            '${product.name} sudah tercatat dalam riwayat transaksi. '
            'Barang tidak dihapus agar riwayat penjualan tetap aman.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Mengerti'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus barang?'),
        content: Text('Barang "${product.name}" akan dihapus permanen. Lanjutkan?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await (widget.db.delete(widget.db.products)
          ..where((p) => p.id.equals(product.id)))
        .go();
    await _load();
  }

  Future<void> _adjustStock(Product product) async {
    final quantityCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String direction = 'Tambah';
    String reason = 'Barang masuk';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Penyesuaian stok • ${product.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: direction,
                  decoration: const InputDecoration(labelText: 'Arah perubahan'),
                  items: const [
                    DropdownMenuItem(value: 'Tambah', child: Text('Tambah stok')),
                    DropdownMenuItem(value: 'Kurangi', child: Text('Kurangi stok')),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => direction = value);
                  },
                ),
                DropdownButtonFormField<String>(
                  value: reason,
                  decoration: const InputDecoration(labelText: 'Alasan'),
                  items: const [
                    DropdownMenuItem(value: 'Barang masuk', child: Text('Barang masuk')),
                    DropdownMenuItem(value: 'Barang rusak/hilang', child: Text('Barang rusak/hilang')),
                    DropdownMenuItem(value: 'Koreksi stok', child: Text('Koreksi stok')),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => reason = value);
                  },
                ),
                TextField(
                  controller: quantityCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Jumlah unit'),
                ),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
                ),
                const SizedBox(height: 8),
                Text('Stok saat ini: ${product.stock}'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );

    final quantity = int.tryParse(quantityCtrl.text) ?? 0;
    final note = noteCtrl.text.trim();
    quantityCtrl.dispose();
    noteCtrl.dispose();
    if (confirmed != true) return;
    if (quantity <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Jumlah harus lebih dari nol.')),
      );
      return;
    }

    final delta = direction == 'Tambah' ? quantity : -quantity;
    try {
      await widget.db.transaction(() async {
        final current = await (widget.db.select(widget.db.products)
              ..where((p) => p.id.equals(product.id)))
            .getSingleOrNull();
        if (current == null) throw StateError('Barang tidak ditemukan.');
        final nextStock = current.stock + delta;
        if (nextStock < 0) throw StateError('Stok tidak boleh menjadi minus.');
        await (widget.db.update(widget.db.products)
              ..where((p) => p.id.equals(product.id)))
            .write(ProductsCompanion(
          stock: Value(nextStock),
          updatedAt: Value(DateTime.now()),
        ));
        await widget.db.into(widget.db.stockMovements).insert(
          StockMovementsCompanion.insert(
            storeId: Value(widget.storeId),
            productId: product.id,
            quantityChange: delta,
            reason: reason,
            note: Value(note.isEmpty ? null : note),
          ),
        );
      });
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Stok ${product.name} diperbarui.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Penyesuaian stok gagal: $error')),
        );
      }
    }
  }

  Future<void> _showStockHistory(Product product) async {
    final rows = await (widget.db.select(widget.db.stockMovements)
          ..where((m) => m.productId.equals(product.id))
          ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
          ..limit(20))
        .get();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Riwayat stok • ${product.name}'),
        content: SizedBox(
          width: double.maxFinite,
          child: rows.isEmpty
              ? const Text('Belum ada riwayat penyesuaian stok.')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final movement = rows[index];
                    final amount = movement.quantityChange;
                    return ListTile(
                      dense: true,
                      title: Text('${amount > 0 ? '+' : ''}$amount unit • ${movement.reason}'),
                      subtitle: Text('${DateFormat('dd/MM/yy HH:mm').format(movement.createdAt)}${movement.note == null ? '' : ' • ${movement.note}'}'),
                    );
                  },
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup'))],
      ),
    );
  }

  Future<void> _openForm({Product? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final barcodeCtrl = TextEditingController(text: existing?.barcode ?? '');
    final priceCtrl = TextEditingController(text: (existing?.sellPrice ?? 0).toString());
    final costPriceCtrl = TextEditingController(text: (existing?.costPrice ?? 0).toString());
    final stockCtrl = TextEditingController(text: (existing?.stock ?? 0).toString());
    String? photoPath = existing?.photoPath;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Tambah Barang' : 'Edit Barang'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Barang'),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: barcodeCtrl,
                        decoration: const InputDecoration(labelText: 'Barcode'),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.qr_code_scanner),
                      onPressed: () async {
                        final res = await Navigator.of(ctx).push<ScanResult>(
                          MaterialPageRoute(
                            builder: (_) => const VisionScanScreen(allowPhotoCapture: false, mode: VisionScanMode.barcode),
                          ),
                        );
                        if (res?.barcode != null) {
                          setDialogState(() => barcodeCtrl.text = res!.barcode!);
                        }
                      },
                    ),
                  ],
                ),
                TextField(
                  controller: priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Harga Jual (Rp)'),
                ),
                TextField(
                  controller: costPriceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Harga Modal (Rp)'),
                ),
                TextField(
                  controller: stockCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Stok'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.camera_alt),
                      label: Text(photoPath == null ? 'Foto AI' : 'Ganti Foto'),
                      onPressed: () async {
                        final res = await Navigator.of(ctx).push<ScanResult>(
                          MaterialPageRoute(
                            builder: (_) => const VisionScanScreen(allowPhotoCapture: true, mode: VisionScanMode.productPhoto),
                          ),
                        );
                        if (res?.photoPath != null) {
                          setDialogState(() => photoPath = res!.photoPath);
                        }
                      },
                    ),
                    const SizedBox(width: 8),
                    if (photoPath != null)
                      const Icon(Icons.check_circle, color: Colors.green, size: 20),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final price = int.tryParse(priceCtrl.text) ?? 0;
                final costPrice = int.tryParse(costPriceCtrl.text) ?? 0;
                final stock = int.tryParse(stockCtrl.text) ?? 0;
                if (price < 0 || costPrice < 0 || stock < 0) return;
                final code = barcodeCtrl.text.trim().isEmpty ? null : barcodeCtrl.text.trim();

                if (existing == null) {
                  await widget.db.into(widget.db.products).insert(
                        ProductsCompanion.insert(
                          storeId: Value(widget.storeId),
                          name: name,
                          barcode: Value(code),
                          photoPath: Value(photoPath),
                          sellPrice: Value(price),
                          costPrice: Value(costPrice),
                          stock: Value(stock),
                        ),
                      );
                } else {
                  await (widget.db.update(widget.db.products)
                        ..where((p) => p.id.equals(existing.id)))
                      .write(
                    ProductsCompanion(
                      name: Value(name),
                      barcode: Value(code),
                      photoPath: Value(photoPath),
                      sellPrice: Value(price),
                      costPrice: Value(costPrice),
                      stock: Value(stock),
                      updatedAt: Value(DateTime.now()),
                    ),
                  );
                }
                if (ctx.mounted) Navigator.pop(ctx);
                await _load();
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView.separated(
          itemCount: _items.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, idx) {
            final p = _items[idx];
            final hasPhoto = p.photoPath != null && File(p.photoPath!).existsSync();
            return ListTile(
              leading: hasPhoto
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(File(p.photoPath!), width: 44, height: 44, fit: BoxFit.cover),
                    )
                  : const Icon(Icons.inventory_2_outlined),
              title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('Stok: ${p.stock} • Modal: ${_rupiah.format(p.costPrice)}${p.barcode != null ? ' • ${p.barcode}' : ''}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _rupiah.format(p.sellPrice),
                    style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
                  ),
                  IconButton(
                    tooltip: 'Penyesuaian stok',
                    icon: const Icon(Icons.tune),
                    onPressed: () => _adjustStock(p),
                  ),
                  IconButton(
                    tooltip: 'Hapus barang',
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => _deleteProduct(p),
                  ),
                ],
              ),
              onTap: () => _openForm(existing: p),
              onLongPress: () => _showStockHistory(p),
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Barang'),
      ),
    );
  }
}
