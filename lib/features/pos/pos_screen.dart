import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';
import '../vision/ai_vision_service.dart';
import '../vision/vision_scan_screen.dart';

class _CartItem {
  final Product product;
  int qty;

  _CartItem({required this.product, this.qty = 1});

  int get subtotal => product.sellPrice * qty;
}

class PosScreen extends StatefulWidget {
  final AppDatabase db;
  final String storeId;
  final String storeName;
  final AiVisionService? visionService;

  const PosScreen({
    super.key,
    required this.db,
    required this.storeId,
    required this.storeName,
    this.visionService,
  });

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _rupiah = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  final _searchCtrl = TextEditingController();
  final Map<int, _CartItem> _cart = {};
  List<Product> _products = [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadProducts() async {
    final list = await (widget.db.select(widget.db.products)
          ..where((p) => p.storeId.equals(widget.storeId))
          ..orderBy([(p) => OrderingTerm.asc(p.name)]))
        .get();
    if (mounted) {
      setState(() => _products = list);
    }
  }

  void _addToCart(Product product) {
    if (product.stock <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stok ${product.name} habis!')),
      );
      return;
    }
    setState(() {
      final existing = _cart[product.id];
      if (existing != null) {
        if (existing.qty < product.stock) {
          existing.qty += 1;
        }
      } else {
        _cart[product.id] = _CartItem(product: product, qty: 1);
      }
    });
  }

  Future<void> _openScanner(VisionScanMode mode) async {
    final result = await Navigator.of(context).push<ScanResult>(
      MaterialPageRoute(
        builder: (_) => VisionScanScreen(
          db: widget.db,
          visionService: widget.visionService,
          storeId: widget.storeId,
          mode: mode,
          allowPhotoCapture: mode != VisionScanMode.barcode,
        ),
      ),
    );

    if (!mounted || result == null) return;
    await _loadProducts();

    if (result.barcode != null && result.barcode!.isNotEmpty) {
      final code = result.barcode!.trim();
      final matches = _products.where((p) => (p.barcode ?? '').trim() == code).toList();
      if (matches.isNotEmpty) {
        _addToCart(matches.first);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Ditambahkan: ${matches.first.name}')),
          );
        }
      } else {
        _searchCtrl.text = code;
        setState(() => _query = code);
      }
      return;
    }

    if (result.photoPath != null && result.photoPath!.isNotEmpty) {
      final photoFile = File(result.photoPath!);
      try {
        final service = widget.visionService ?? AiVisionService(db: widget.db);
        final matched = await service.matchProductByPhoto(result.photoPath!, storeId: widget.storeId);
        if (!mounted) return;
        if (matched != null) {
          _addToCart(matched);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('AI mengenali: ${matched.name}')),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Barang belum cocok dengan foto tersimpan di menu Barang.')),
          );
        }
      } finally {
        if (mode == VisionScanMode.aiLookup && await photoFile.exists()) {
          await photoFile.delete();
        }
      }
    }
  }

  int get _totalAmount => _cart.values.fold(0, (sum, item) => sum + item.subtotal);
  int get _totalQty => _cart.values.fold(0, (sum, item) => sum + item.qty);

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;

    final paidCtrl = TextEditingController(text: _totalAmount.toString());
    final discountCtrl = TextEditingController(text: '0');
    bool saving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final paid = int.tryParse(paidCtrl.text) ?? 0;
            final discount = int.tryParse(discountCtrl.text) ?? 0;
            final payable = (_totalAmount - discount).clamp(0, _totalAmount);
            final change = paid - payable;

            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Subtotal: ${_rupiah.format(_totalAmount)}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  Text('Diskon: ${_rupiah.format(discount)}'),
                  Text(
                    'Total bayar: ${_rupiah.format(payable)}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: discountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Diskon (Rp)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: paidCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Uang Bayar (Rp)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    change >= 0
                        ? 'Kembalian: ${_rupiah.format(change)}'
                        : 'Kurang: ${_rupiah.format(change.abs())}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: change >= 0 ? Colors.teal : Colors.red,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: saving ? null : () async {
                      if (discount < 0 || discount > _totalAmount || paid < payable) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Periksa diskon dan uang pembayaran.')),
                        );
                        return;
                      }
                      setSheetState(() => saving = true);
                      try {
                        await _saveTransaction(paid: paid, change: change, discountAmount: discount);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (error) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Transaksi gagal disimpan: $error')),
                          );
                        }
                      } finally {
                        if (ctx.mounted) setSheetState(() => saving = false);
                      }
                    },
                    child: saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Simpan Transaksi'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _saveTransaction({required int paid, required int change, required int discountAmount}) async {
    final invoice = 'INV-${DateTime.now().microsecondsSinceEpoch}';
    final items = _cart.values.toList();
    final total = _totalAmount - discountAmount;

    await widget.db.transaction(() async {
      final trxId = await widget.db.into(widget.db.transactions).insert(
            TransactionsCompanion.insert(
              storeId: Value(widget.storeId),
              invoiceCode: invoice,
              totalAmount: Value(total),
              paidAmount: Value(paid),
              changeAmount: Value(change),
              discountAmount: Value(discountAmount),
            ),
          );

      for (final item in items) {
        await widget.db.into(widget.db.transactionItems).insert(
              TransactionItemsCompanion.insert(
                transactionId: trxId,
                productId: item.product.id,
                productName: item.product.name,
                qty: Value(item.qty),
                unitPrice: Value(item.product.sellPrice),
                costPrice: Value(item.product.costPrice),
                subtotal: Value(item.subtotal),
              ),
            );

        final currentProduct = await (widget.db.select(widget.db.products)
              ..where((p) => p.id.equals(item.product.id)))
            .getSingleOrNull();
        if (currentProduct == null || currentProduct.stock < item.qty) {
          throw StateError('Stok ${item.product.name} tidak mencukupi. Muat ulang barang.');
        }
        final nextStock = currentProduct.stock - item.qty;
        await (widget.db.update(widget.db.products)
              ..where((p) => p.id.equals(item.product.id)))
            .write(ProductsCompanion(stock: Value(nextStock)));
        await widget.db.into(widget.db.stockMovements).insert(
          StockMovementsCompanion.insert(
            storeId: Value(widget.storeId),
            productId: item.product.id,
            quantityChange: -item.qty,
            reason: 'Penjualan',
            note: Value(invoice),
          ),
        );
      }
    });

    if (mounted) setState(() => _cart.clear());
    await _loadProducts();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Transaksi $invoice tersimpan')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _products.where((p) {
      final q = _query.toLowerCase();
      return p.name.toLowerCase().contains(q) ||
          (p.barcode ?? '').toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Cari barang / barcode...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          )
                        : null,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: () => _openScanner(VisionScanMode.aiLookup),
                icon: const Icon(Icons.center_focus_strong),
                label: const Text('Scan AI'),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: () => _openScanner(VisionScanMode.barcode),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Barcode'),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadProducts,
            child: ListView.separated(
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, idx) {
                final p = filtered[idx];
                final inCart = _cart[p.id]?.qty ?? 0;

                return ListTile(
                  title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('${_rupiah.format(p.sellPrice)} • Stok: ${p.stock}'),
                  trailing: inCart == 0
                      ? IconButton(
                          icon: const Icon(Icons.add_circle, color: Colors.teal),
                          onPressed: () => _addToCart(p),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: () {
                                setState(() {
                                  if (inCart <= 1) {
                                    _cart.remove(p.id);
                                  } else {
                                    _cart[p.id]!.qty -= 1;
                                  }
                                });
                              },
                            ),
                            Text('$inCart', style: const TextStyle(fontWeight: FontWeight.bold)),
                            IconButton(
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: () => _addToCart(p),
                            ),
                          ],
                        ),
                  onTap: () => _addToCart(p),
                );
              },
            ),
          ),
        ),
        if (_cart.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            color: Colors.teal.shade50,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$_totalQty item', style: const TextStyle(fontSize: 12)),
                      Text(
                        _rupiah.format(_totalAmount),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _cart.clear()),
                  child: const Text('Batal'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _checkout,
                  child: const Text('Bayar'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
