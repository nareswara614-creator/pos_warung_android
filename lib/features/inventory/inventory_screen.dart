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

  Future<void> _deletePhotoIfUnused(String? photoPath) async {
    if (photoPath == null || photoPath.isEmpty) return;
    final references = await (widget.db.select(widget.db.products)
          ..where((p) => p.photoPath.equals(photoPath)))
        .get();
    if (references.isEmpty) {
      final file = File(photoPath);
      if (await file.exists()) await file.delete();
    }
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
    await _deletePhotoIfUnused(product.photoPath);
    await _load();
  }

  Future<void> _adjustStock(Product product) async {
    final qtyCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    String direction = 'in';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Penyesuaian Stok • ${product.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: direction,
                decoration: const InputDecoration(labelText: 'Jenis perubahan'),
                items: const [
                  DropdownMenuItem(value: 'in', child: Text('Stok masuk')),
                  DropdownMenuItem(value: 'out', child: Text('Stok keluar')),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => direction = value);
                },
              ),
              TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Jumlah barang'),
              ),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(labelText: 'Alasan (wajib)'),
              ),
              const SizedBox(height: 8),
              Text('Stok saat ini: ${product.stock}'),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                final qty = int.tryParse(qtyCtrl.text) ?? 0;
                if (qty <= 0 || reasonCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;
    final qty = int.tryParse(qtyCtrl.text) ?? 0;
    final reason = reasonCtrl.text.trim();
    try {
      await widget.db.transaction(() async {
        final current = await (widget.db.select(widget.db.products)
              ..where((p) => p.id.equals(product.id)))
            .getSingleOrNull();
        if (current == null) throw StateError('Barang tidak ditemukan.');

        final delta = direction == 'in' ? qty : -qty;
        final nextStock = current.stock + delta;
        if (nextStock < 0) {
          throw StateError('Stok tidak cukup. Stok tersedia: ${current.stock}.');
        }

        await (widget.db.update(widget.db.products)
              ..where((p) => p.id.equals(product.id)))
            .write(ProductsCompanion(
          stock: Value(nextStock),
          updatedAt: Value(DateTime.now()),
        ));

        await widget.db.into(widget.db.stockMovements).insert(
          StockMovementsCompanion.insert(
            storeId: Value(widget.storeId),
            productId: current.id,
            productName: current.name,
            qtyDelta: delta,
            stockBefore: current.stock,
            stockAfter: nextStock,
            reason: reason,
          ),
        );
      });
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Stok berhasil diperbarui.')),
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
    final movements = await (widget.db.select(widget.db.stockMovements)
          ..where((m) => m.productId.equals(product.id))
          ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
          ..limit(50))
        .get();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Riwayat Stok • ${product.name}'),
        content: SizedBox(
          width: double.maxFinite,
          height: 320,
          child: movements.isEmpty
              ? const Center(child: Text('Belum ada riwayat penyesuaian stok.'))
              : ListView.builder(
                  itemCount: movements.length,
                  itemBuilder: (ctx, index) {
                    final movement = movements[index];
                    final incoming = movement.qtyDelta > 0;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        incoming ? Icons.add_circle_outline : Icons.remove_circle_outline,
                        color: incoming ? Colors.green : Colors.orange,
                      ),
                      title: Text('${incoming ? '+' : ''}${movement.qtyDelta} • Stok ${movement.stockAfter}'),
                      subtitle: Text('${movement.reason}\n${DateFormat('dd/MM/yy HH:mm').format(movement.createdAt)}'),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Tutup')),
        ],
      ),
    );
  }

  Future<void> _openForm({Product? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final barcodeCtrl = TextEditingController(text: existing?.barcode ?? '');
    final priceCtrl = TextEditingController(text: (existing?.sellPrice ?? 0).toString());
    final costCtrl = TextEditingController(text: (existing?.costPrice ?? 0).toString());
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
                            builder: (_) => const VisionScanScreen(allowPhotoCapture: false),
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
                  controller: costCtrl,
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
                            builder: (_) => const VisionScanScreen(allowPhotoCapture: true),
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
                final cost = int.tryParse(costCtrl.text) ?? 0;
                final stock = int.tryParse(stockCtrl.text) ?? 0;
                final code = barcodeCtrl.text.trim().isEmpty ? null : barcodeCtrl.text.trim();

                if (existing == null) {
                  await widget.db.transaction(() async {
                    final newProductId = await widget.db.into(widget.db.products).insert(
                      ProductsCompanion.insert(
                        storeId: Value(widget.storeId),
                        name: name,
                        barcode: Value(code),
                        photoPath: Value(photoPath),
                        sellPrice: Value(price),
                        costPrice: Value(cost),
                        stock: Value(stock),
                      ),
                    );
                    if (stock > 0) {
                      await widget.db.into(widget.db.stockMovements).insert(
                        StockMovementsCompanion.insert(
                          storeId: Value(widget.storeId),
                          productId: newProductId,
                          productName: name,
                          qtyDelta: stock,
                          stockBefore: 0,
                          stockAfter: stock,
                          reason: 'Stok awal barang',
                        ),
                      );
                    }
                  });
                } else {
                  await widget.db.transaction(() async {
                    await (widget.db.update(widget.db.products)
                          ..where((p) => p.id.equals(existing.id)))
                        .write(
                      ProductsCompanion(
                        name: Value(name),
                        barcode: Value(code),
                        photoPath: Value(photoPath),
                        sellPrice: Value(price),
                        costPrice: Value(cost),
                        stock: Value(stock),
                        updatedAt: Value(DateTime.now()),
                      ),
                    );
                    if (stock != existing.stock) {
                      await widget.db.into(widget.db.stockMovements).insert(
                        StockMovementsCompanion.insert(
                          storeId: Value(widget.storeId),
                          productId: existing.id,
                          productName: name,
                          qtyDelta: stock - existing.stock,
                          stockBefore: existing.stock,
                          stockAfter: stock,
                          reason: 'Perubahan stok melalui edit barang',
                        ),
                      );
                    }
                  });
                }
                if (existing != null && existing.photoPath != photoPath) {
                  await _deletePhotoIfUnused(existing.photoPath);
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
              subtitle: Text('Stok: ${p.stock}${p.barcode != null ? ' • ${p.barcode}' : ''}'),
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
                  PopupMenuButton<String>(
                    tooltip: 'Menu barang',
                    onSelected: (value) {
                      if (value == 'history') _showStockHistory(p);
                      if (value == 'delete') _deleteProduct(p);
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'history', child: Text('Riwayat stok')),
                      PopupMenuItem(value: 'delete', child: Text('Hapus barang')),
                    ],
                  ),
                ],
              ),
              onTap: () => _openForm(existing: p),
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
