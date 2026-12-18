import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';
import '../vision/ai_vision_service.dart';
import '../vision/vision_scan_screen.dart';
import '../settings/lan_pos_client.dart';
import '../settings/receipt_printer_service.dart';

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
  bool _savingTransaction = false;
  String? _pendingRequestId;
  final LanPosClient _lanClient = LanPosClient();
  bool _remoteMode = false;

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
    final config = await _lanClient.loadConfig();
    if (config != null) {
      if (mounted) setState(() => _remoteMode = true);
      try {
        final list = await _lanClient.fetchProducts();
        final profile = await _lanClient.fetchStoreProfile();
        final profileValues = StoreProfilesCompanion(
          storeName: Value((profile['storeName'] ?? 'Warung POS').toString()),
          address: Value(profile['address']?.toString()),
          phone: Value(profile['phone']?.toString()),
        );
        await widget.db.transaction(() async {
          final existingProfile = await (widget.db.select(widget.db.storeProfiles)
                ..where((row) => row.storeId.equals(widget.storeId)))
              .getSingleOrNull();
          if (existingProfile == null) {
            await widget.db.into(widget.db.storeProfiles).insert(
              StoreProfilesCompanion.insert(
                storeId: widget.storeId,
                storeName: Value((profile['storeName'] ?? 'Warung POS').toString()),
                address: Value(profile['address']?.toString()),
                phone: Value(profile['phone']?.toString()),
              ),
            );
          } else {
            await (widget.db.update(widget.db.storeProfiles)
                  ..where((row) => row.id.equals(existingProfile.id)))
                .write(profileValues);
          }
        });
        if (mounted) setState(() => _products = list);
      } catch (error) {
        if (mounted) {
          setState(() => _products = []);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Tidak dapat memuat data HP utama: $error')),
          );
        }
      }
      return;
    }
    if (mounted) setState(() => _remoteMode = false);
    final list = await (widget.db.select(widget.db.products)
          ..where((p) => p.storeId.equals(widget.storeId))
          ..orderBy([(p) => OrderingTerm.asc(p.name)]))
        .get();
    if (mounted) setState(() => _products = list);
  }

  void _addToCart(Product product) {
    if (product.stock <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Stok ${product.name} habis!')),
      );
      return;
    }
    _pendingRequestId = null;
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

  Future<void> _editCartQuantity(Product product, int currentQty) async {
    final controller = TextEditingController(text: currentQty.toString());
    final entered = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Ubah jumlah ${product.name}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Jumlah barang',
            helperText: 'Masukkan 0 sampai ${product.stock} (0 untuk hapus)',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Batal')),
          FilledButton(
            onPressed: () {
              final value = int.tryParse(controller.text.trim());
              if (value == null || value < 0 || value > product.stock) return;
              Navigator.pop(dialogContext, value);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || entered == null) return;
    setState(() {
      _pendingRequestId = null;
      if (entered == 0) {
        _cart.remove(product.id);
      } else {
        final item = _cart[product.id];
        if (item != null) item.qty = entered;
      }
    });
  }
  Future<void> _openBarcodeScanner() async {
    final result = await Navigator.of(context).push<ScanResult>(
      MaterialPageRoute(
        builder: (_) => const VisionScanScreen(allowPhotoCapture: false),
      ),
    );

    if (!mounted || result?.barcode == null || result!.barcode!.isEmpty) return;
    final code = result.barcode!.trim();
    await _loadProducts();
    if (!mounted) return;

    final matches = _products.where((p) => (p.barcode ?? '').trim() == code).toList();
    if (matches.isNotEmpty) {
      _addToCart(matches.first);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Barcode ditemukan: ${matches.first.name}')),
      );
    } else {
      _searchCtrl.text = code;
      setState(() => _query = code);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Barcode belum terdaftar.')),
      );
    }
  }

  Future<void> _openAiScanner() async {
    final result = await Navigator.of(context).push<ScanResult>(
      MaterialPageRoute(
        builder: (_) => const VisionScanScreen(
          allowPhotoCapture: false,
          photoOnly: true,
          persistPhoto: false,
        ),
      ),
    );

    final photoPath = result?.photoPath;
    if (!mounted || photoPath == null || photoPath.isEmpty) return;

    try {
      final service = widget.visionService ?? AiVisionService(db: widget.db);
      final matched = await service.matchProductByPhoto(
        photoPath,
        storeId: widget.storeId,
        candidates: _remoteMode ? _products : null,
      );
      if (!mounted) return;

      if (matched != null) {
        await _loadProducts();
        if (!mounted) return;
        Product? current;
        for (final product in _products) {
          if (product.id == matched.id) {
            current = product;
            break;
          }
        }
        if (current != null) {
          _addToCart(current);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Hasil scan: ${current.name}')),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Barang belum cocok. Coba foto ulang atau cari secara manual.')),
        );
      }
    } finally {
      try {
        final file = File(photoPath);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // File sementara boleh dibersihkan oleh sistem jika sudah tidak tersedia.
      }
    }
  }

  int get _totalAmount => _cart.values.fold(0, (sum, item) => sum + item.subtotal);
  int get _totalQty => _cart.values.fold(0, (sum, item) => sum + item.qty);

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;

    final paidCtrl = TextEditingController(text: _totalAmount.toString());
    final discountCtrl = TextEditingController(text: '0');
    String paymentMethod = 'cash';
    var checkoutSaving = false;

    try {
      await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final paid = int.tryParse(paidCtrl.text) ?? 0;
            final requestedDiscount = int.tryParse(discountCtrl.text) ?? 0;
            final discount = requestedDiscount.clamp(0, _totalAmount);
            final payable = _totalAmount - discount;
            final change = paid - payable;

            return PopScope(
              canPop: !checkoutSaving,
              child: Padding(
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
                  Text('Subtotal: ${_rupiah.format(_totalAmount)}'),
                  const SizedBox(height: 8),
                  TextField(
                    controller: discountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Diskon (Rp)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setSheetState(() {
                      final value = (int.tryParse(discountCtrl.text) ?? 0).clamp(0, _totalAmount);
                      paidCtrl.text = (_totalAmount - value).toString();
                    }),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Total bayar: ${_rupiah.format(payable)}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: paymentMethod,
                    decoration: const InputDecoration(labelText: 'Metode pembayaran', border: OutlineInputBorder()),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Tunai')),
                      DropdownMenuItem(value: 'transfer', child: Text('Transfer bank')),
                      DropdownMenuItem(value: 'qris', child: Text('QRIS')),
                      DropdownMenuItem(value: 'debit', child: Text('Kartu debit')),
                      DropdownMenuItem(value: 'other', child: Text('Lainnya')),
                    ],
                    onChanged: (value) => setSheetState(() => paymentMethod = value ?? 'cash'),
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
                        : 'Sisa piutang: ${_rupiah.format(change.abs())}',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: change >= 0 ? Colors.teal : Colors.red,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () async {
                      if (paid < 0 || _savingTransaction) return;
                      setSheetState(() {
                        checkoutSaving = true;
                        _savingTransaction = true;
                      });
                      try {
                        await _saveTransaction(paid: paid, change: change, discount: discount, paymentMethod: paymentMethod);
                        if (mounted) setState(() => _savingTransaction = false);
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (error) {
                        checkoutSaving = false;
                        if (mounted) setState(() => _savingTransaction = false);
                        if (ctx.mounted) setSheetState(() => _savingTransaction = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Transaksi gagal disimpan: $error')),
                          );
                        }
                      }
                    },
                    child: _savingTransaction
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Simpan Transaksi'),
                  ),
                ],
              ),
              ),
            );
          },
        );
      },
      );
    } finally {
      paidCtrl.dispose();
      discountCtrl.dispose();
    }
  }

  Future<void> _saveTransaction({required int paid, required int change, required int discount, required String paymentMethod}) async {
    final requestId = _pendingRequestId ?? '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32).toRadixString(16)}';
    _pendingRequestId = requestId;
    final invoice = 'INV-$requestId';
    final items = _cart.values.toList();
    final total = _totalAmount - discount;
    if (paymentMethod != 'cash' && paid > total) {
      throw StateError('Pembayaran non-tunai tidak boleh melebihi total. Periksa nominal transfer/QRIS/kartu.');
    }

    if (_remoteMode) {
      final result = await _lanClient.submitTransaction(
        requestId: requestId,
        paid: paid,
        discount: discount,
        paymentMethod: paymentMethod,
        deviceId: 'kasir_android',
        items: items.map((item) => {'productId': item.product.id, 'qty': item.qty}).toList(),
      );
      final serverItems = (result['items'] as List<dynamic>).map((raw) {
        final item = raw as Map<String, dynamic>;
        return <String, dynamic>{
          'name': item['name'] as String,
          'qty': item['qty'] as int,
          'price': item['price'] as int,
          'subtotal': item['subtotal'] as int,
        };
      }).toList();
      final serverSubtotal = result['subtotal'] as int;
      final serverTotal = result['total'] as int;
      final serverPaid = result['paid'] as int;
      final serverChange = result['change'] as int;
      await _printReceiptSafely(
        invoice: (result['invoice'] ?? invoice).toString(),
        items: serverItems,
        subtotal: serverSubtotal, discount: discount, total: serverTotal, paid: serverPaid,
        change: serverChange, paymentMethod: paymentMethod,
      );
      if (mounted) setState(() => _cart.clear());
      await _loadProducts();
      _pendingRequestId = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Transaksi ${result['invoice']} tersimpan • ${serverChange >= 0 ? 'Kembalian ${_rupiah.format(serverChange)}' : 'Sisa piutang ${_rupiah.format(serverChange.abs())}'}')),
        );
      }
      return;
    }

    final existing = await (widget.db.select(widget.db.transactions)
          ..where((t) => t.requestId.equals(requestId)))
        .getSingleOrNull();
    if (existing != null) {
      setState(() => _cart.clear());
      await _loadProducts();
      _pendingRequestId = null;
      return;
    }

    final confirmedItems = <Map<String, dynamic>>[];
    await widget.db.transaction(() async {
      final currentProducts = <int, Product>{};
      for (final item in items) {
        final currentProduct = await (widget.db.select(widget.db.products)
              ..where((p) => p.id.equals(item.product.id)))
            .getSingleOrNull();
        if (currentProduct == null || currentProduct.storeId != widget.storeId || currentProduct.stock < item.qty) {
          throw StateError('Stok ${item.product.name} tidak mencukupi atau barang sudah tidak tersedia. Muat ulang barang.');
        }
        if (currentProduct.sellPrice != item.product.sellPrice) {
          throw StateError('Harga ${currentProduct.name} berubah. Muat ulang daftar barang dan periksa kembali total sebelum menyimpan.');
        }
        currentProducts[item.product.id] = currentProduct;
      }

      final trxId = await widget.db.into(widget.db.transactions).insert(
            TransactionsCompanion.insert(
              storeId: Value(widget.storeId),
              invoiceCode: invoice,
              requestId: Value(requestId),
              totalAmount: Value(total),
              paidAmount: Value(paid),
              changeAmount: Value(change),
              discountAmount: Value(discount),
              paymentMethod: Value(paymentMethod),
            ),
          );

      for (final item in items) {
        final currentProduct = currentProducts[item.product.id]!;
        final itemSubtotal = currentProduct.sellPrice * item.qty;
        await widget.db.into(widget.db.transactionItems).insert(
              TransactionItemsCompanion.insert(
                transactionId: trxId,
                productId: currentProduct.id,
                productName: currentProduct.name,
                qty: Value(item.qty),
                unitPrice: Value(currentProduct.sellPrice),
                subtotal: Value(itemSubtotal),
                unitCost: Value(currentProduct.costPrice),
              ),
            );
        confirmedItems.add({
          'name': currentProduct.name,
          'qty': item.qty,
          'price': currentProduct.sellPrice,
          'subtotal': itemSubtotal,
        });
        final nextStock = currentProduct.stock - item.qty;
        await (widget.db.update(widget.db.products)
              ..where((p) => p.id.equals(item.product.id)))
            .write(ProductsCompanion(stock: Value(nextStock)));
        await widget.db.into(widget.db.stockMovements).insert(
          StockMovementsCompanion.insert(
            storeId: Value(widget.storeId),
            productId: currentProduct.id,
            productName: currentProduct.name,
            qtyDelta: -item.qty,
            stockBefore: currentProduct.stock,
            stockAfter: nextStock,
            reason: 'Penjualan $invoice',
            requestId: Value('$requestId:stock:${currentProduct.id}'),
          ),
        );
      }
      if (paid > 0) {
        await widget.db.into(widget.db.cashMovements).insert(CashMovementsCompanion.insert(
          storeId: Value(widget.storeId), movementType: 'in', category: 'Penjualan - $paymentMethod',
          amount: paid >= total ? total : paid, referenceType: const Value('transaction'), referenceId: Value(trxId),
          requestId: Value('$requestId:cash'),
        ));
      }
      if (paid < total) {
        await widget.db.into(widget.db.receivables).insert(ReceivablesCompanion.insert(
          storeId: Value(widget.storeId), transactionId: Value(trxId),
          invoiceCode: invoice, originalAmount: total - paid,
          requestId: Value('$requestId:receivable'),
          dueDate: Value(DateTime.now().add(const Duration(days: 30))),
        ));
      }
    });

    await _printReceiptSafely(
      invoice: invoice,
      items: confirmedItems,
      subtotal: _totalAmount, discount: discount, total: total, paid: paid,
      change: change, paymentMethod: paymentMethod,
    );
    setState(() => _cart.clear());
    await _loadProducts();
    _pendingRequestId = null;

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Transaksi $invoice tersimpan${paid < total ? ' • Sisa piutang ${_rupiah.format(total - paid)}' : ''}')),
      );
    }
  }

  Future<void> _printReceiptSafely({
    required String invoice,
    required List<Map<String, dynamic>> items,
    required int subtotal,
    required int discount,
    required int total,
    required int paid,
    required int change,
    required String paymentMethod,
  }) async {
    try {
      final error = await ReceiptPrinterService(
        widget.db,
        deviceId: _remoteMode ? 'cashier' : 'main',
      ).printReceipt(
        storeId: widget.storeId,
        fallbackStoreName: widget.storeName,
        invoice: invoice,
        items: items,
        subtotal: subtotal,
        discount: discount,
        total: total,
        paid: paid,
        change: change,
        paymentMethod: paymentMethod,
      );
      if (error != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Transaksi tersimpan, tetapi cetak struk gagal: $error. Struk dapat dicetak ulang dari riwayat.')),
        );
      }
    } catch (error) {
      // Printing is a post-commit convenience. A settings/database error here
      // must never make a successfully saved sale look like a failed sale.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Transaksi tersimpan, tetapi struk gagal diproses: $error. Periksa pengaturan printer dan cetak ulang dari riwayat.')),
        );
      }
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
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: 'Scan AI barang',
                onPressed: _openAiScanner,
                icon: const Icon(Icons.auto_awesome),
              ),
              const SizedBox(width: 2),
              IconButton.filledTonal(
                tooltip: 'Scan barcode',
                onPressed: _openBarcodeScanner,
                icon: const Icon(Icons.qr_code_scanner),
              ),
            ],
          ),
        ),
        if (_remoteMode)
          const Padding(
            padding: EdgeInsets.only(left: 12, right: 12, bottom: 4),
            child: Row(children: [Icon(Icons.wifi, size: 15, color: Colors.green), SizedBox(width: 5), Text('Terhubung ke database HP utama', style: TextStyle(fontSize: 11, color: Colors.green))]),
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
                                  _pendingRequestId = null;
                                  if (inCart <= 1) {
                                    _cart.remove(p.id);
                                  } else {
                                    _cart[p.id]!.qty -= 1;
                                  }
                                });
                              },
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => _editCartQuantity(p, inCart),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                child: Text('$inCart', style: const TextStyle(fontWeight: FontWeight.bold, decoration: TextDecoration.underline)),
                              ),
                            ),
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
                  onPressed: () => setState(() {
                    _cart.clear();
                    _pendingRequestId = null;
                  }),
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
