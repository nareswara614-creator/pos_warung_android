import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';

class StoreOption {
  final String id;
  final String name;
  const StoreOption({required this.id, required this.name});
}

class InventoryScreen extends StatefulWidget {
  final AppDatabase db;
  final List<StoreOption> stores;
  final String activeStoreId;
  final UserRole viewerRole;
  final ValueChanged<String> onStoreChanged;
  final ValueChanged<UserRole> onRoleChanged;

  const InventoryScreen({
    super.key,
    required this.db,
    required this.stores,
    required this.activeStoreId,
    required this.viewerRole,
    required this.onStoreChanged,
    required this.onRoleChanged,
  });

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _rupiah = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  Future<void> _showAddProductDialog() async {
    final nameCtrl = TextEditingController();
    final skuCtrl = TextEditingController();
    final stockCtrl = TextEditingController(text: '24');
    final sellPriceCtrl = TextEditingController(text: '3500');
    final hppCtrl = TextEditingController(text: '2800');
    final packUnitCtrl = TextEditingController(text: 'Dus');
    final packMultCtrl = TextEditingController(text: '24');
    final packPriceCtrl = TextEditingController(text: '78000');
    bool isBundle = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Tambah Produk & Multi-Satuan'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Produk'),
                ),
                TextField(
                  controller: skuCtrl,
                  decoration: const InputDecoration(labelText: 'SKU / Kode'),
                ),
                TextField(
                  controller: stockCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Stok Awal (Satuan Dasar / Pcs)',
                  ),
                ),
                TextField(
                  controller: sellPriceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Harga Jual Satuan Dasar (Rp)',
                  ),
                ),
                if (widget.viewerRole == UserRole.owner)
                  TextField(
                    controller: hppCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'HPP / Modal per Satuan Dasar (Rp)',
                    ),
                  ),
                const Divider(height: 20),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Konversi Multi-Satuan (Opsional)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                TextField(
                  controller: packUnitCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Satuan Besar (misal: Dus / Renceng)',
                  ),
                ),
                TextField(
                  controller: packMultCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Isi ke Satuan Dasar (misal: 24)',
                  ),
                ),
                TextField(
                  controller: packPriceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Harga Jual Satuan Besar (Rp)',
                  ),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tandai sebagai Paket Bundling'),
                  value: isBundle,
                  onChanged: (v) => setLocal(() => isBundle = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;

                final now = DateTime.now();
                final prodId = 'PRD-${now.microsecondsSinceEpoch}';
                final baseStock = int.tryParse(stockCtrl.text.trim()) ?? 0;
                final sellPrice = int.tryParse(sellPriceCtrl.text.trim()) ?? 0;
                final hpp = widget.viewerRole == UserRole.owner
                    ? (int.tryParse(hppCtrl.text.trim()) ?? 0)
                    : 0;

                await widget.db.transaction(() async {
                  await widget.db.into(widget.db.products).insert(
                        ProductsCompanion.insert(
                          id: prodId,
                          storeId: widget.activeStoreId,
                          sku: skuCtrl.text.trim().isEmpty
                              ? 'SKU-${now.millisecondsSinceEpoch.toString().substring(7)}'
                              : skuCtrl.text.trim(),
                          name: name,
                          baseStock: Value(baseStock),
                          hppPerBaseUnit: hpp,
                          sellPricePerBaseUnit: sellPrice,
                          isBundle: Value(isBundle),
                          updatedAt: now,
                        ),
                      );

                  final mult = int.tryParse(packMultCtrl.text.trim()) ?? 0;
                  final packPrice = int.tryParse(packPriceCtrl.text.trim()) ?? 0;
                  final packName = packUnitCtrl.text.trim();
                  if (packName.isNotEmpty && mult > 1 && packPrice > 0) {
                    await widget.db.into(widget.db.productUnits).insert(
                          ProductUnitsCompanion.insert(
                            id: 'UNT-${now.microsecondsSinceEpoch}',
                            productId: prodId,
                            unitName: packName,
                            multiplierToBase: mult,
                            sellPrice: packPrice,
                          ),
                        );
                  }
                });

                if (ctx.mounted) Navigator.pop(ctx);
                setState(() {});
              },
              child: const Text('Simpan Produk'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = widget.viewerRole == UserRole.owner;
    final catalogQuery = widget.db.select(widget.db.products)
      ..where((p) => p.storeId.equals(widget.activeStoreId))
      ..orderBy([(p) => OrderingTerm.asc(p.name)]);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pengaturan Cabang & Peran Akses',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: widget.activeStoreId,
                  decoration: const InputDecoration(
                    labelText: 'Pilih Cabang Toko',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.stores
                      .map((s) => DropdownMenuItem(
                            value: s.id,
                            child: Text('${s.name} (${s.id})'),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) widget.onStoreChanged(v);
                  },
                ),
                const SizedBox(height: 10),
                SegmentedButton<UserRole>(
                  segments: const [
                    ButtonSegment(
                      value: UserRole.cashier,
                      label: Text('Kasir (HPP Tersembunyi)'),
                      icon: Icon(Icons.point_of_sale),
                    ),
                    ButtonSegment(
                      value: UserRole.owner,
                      label: Text('Owner (Akses Penuh)'),
                      icon: Icon(Icons.admin_panel_settings),
                    ),
                  ],
                  selected: {widget.viewerRole},
                  onSelectionChanged: (set) => widget.onRoleChanged(set.first),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Katalog & Stok Cabang',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('Produk'),
              onPressed: _showAddProductDialog,
            ),
          ],
        ),
        const SizedBox(height: 6),
        FutureBuilder<List<Product>>(
          future: catalogQuery.get(),
          builder: (context, snapshot) {
            final products = snapshot.data ?? [];
            if (products.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Belum ada produk di cabang ini. Tekan "+ Produk".'),
              );
            }
            return Column(
              children: products.map((p) {
                return Card(
                  child: ListTile(
                    title: Text(
                      '${p.name}${p.isBundle ? ' [BUNDLING]' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      'SKU: ${p.sku} • Stok Dasar: ${p.baseStock}'
                      '${isOwner ? ' • HPP: ${_rupiah.format(p.hppPerBaseUnit)}' : ''}',
                    ),
                    trailing: Text(
                      _rupiah.format(p.sellPricePerBaseUnit),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }
}
