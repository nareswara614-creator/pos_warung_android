import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';

class ReportsScreen extends StatefulWidget {
  final AppDatabase db;
  final String storeId;

  const ReportsScreen({
    super.key,
    required this.db,
    required this.storeId,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final _rupiah = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  final _dateFmt = DateFormat('dd MMM yyyy HH:mm');
  List<Transaction> _transactions = [];
  String _period = 'Hari ini';
  int _profit = 0;
  int _discountTotal = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    DateTime? start;
    if (_period == 'Hari ini') {
      start = DateTime(now.year, now.month, now.day);
    } else if (_period == '7 hari') {
      start = now.subtract(const Duration(days: 7));
    } else if (_period == 'Bulan ini') {
      start = DateTime(now.year, now.month, 1);
    }
    final query = widget.db.select(widget.db.transactions)
      ..where((t) => t.storeId.equals(widget.storeId) &
          (start == null ? const Constant(true) : t.createdAt.isBiggerOrEqualValue(start)));
    final rows = await (query
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(200))
        .get();
    final active = rows.where((t) => !t.isCancelled).toList();
    final ids = active.map((t) => t.id).toList();
    final items = ids.isEmpty
        ? <TransactionItem>[]
        : await (widget.db.select(widget.db.transactionItems)
              ..where((i) => i.transactionId.isIn(ids)))
            .get();
    final profitBeforeDiscount = items.fold<int>(
      0,
      (sum, item) => sum + ((item.unitPrice - item.costPrice) * item.qty),
    );
    final discounts = active.fold<int>(0, (sum, t) => sum + t.discountAmount);
    if (mounted) {
      setState(() {
        _transactions = rows;
        _profit = profitBeforeDiscount - discounts;
        _discountTotal = discounts;
      });
    }
  }

  Future<void> _cancelTransaction(Transaction transaction) async {
    if (transaction.isCancelled) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batalkan transaksi?'),
        content: Text(
          'Transaksi ${transaction.invoiceCode} akan dibatalkan dan stok barang dikembalikan. '
          'Tindakan ini akan dicatat di riwayat.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Jangan')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Batalkan transaksi'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.db.transaction(() async {
        final current = await (widget.db.select(widget.db.transactions)
              ..where((t) => t.id.equals(transaction.id)))
            .getSingleOrNull();
        if (current == null || current.isCancelled) return;
        final items = await (widget.db.select(widget.db.transactionItems)
              ..where((i) => i.transactionId.equals(transaction.id)))
            .get();
        await (widget.db.update(widget.db.transactions)
              ..where((t) => t.id.equals(transaction.id)))
            .write(const TransactionsCompanion(isCancelled: Value(true)));
        for (final item in items) {
          final product = await (widget.db.select(widget.db.products)
                ..where((p) => p.id.equals(item.productId)))
              .getSingleOrNull();
          if (product == null) continue;
          await (widget.db.update(widget.db.products)
                ..where((p) => p.id.equals(product.id)))
              .write(ProductsCompanion(
            stock: Value(product.stock + item.qty),
            updatedAt: Value(DateTime.now()),
          ));
          await widget.db.into(widget.db.stockMovements).insert(
            StockMovementsCompanion.insert(
              storeId: Value(widget.storeId),
              productId: product.id,
              quantityChange: item.qty,
              reason: 'Pembatalan transaksi',
              note: Value(transaction.invoiceCode),
            ),
          );
        }
      });
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pembatalan gagal: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _transactions.where((t) => !t.isCancelled).toList();
    final total = active.fold(0, (s, t) => s + t.totalAmount);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          DropdownButtonFormField<String>(
            value: _period,
            decoration: const InputDecoration(labelText: 'Periode laporan'),
            items: const [
              DropdownMenuItem(value: 'Hari ini', child: Text('Hari ini')),
              DropdownMenuItem(value: '7 hari', child: Text('7 hari terakhir')),
              DropdownMenuItem(value: 'Bulan ini', child: Text('Bulan ini')),
              DropdownMenuItem(value: 'Semua', child: Text('Semua (maks. 200 transaksi terbaru)')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _period = value);
              _load();
            },
          ),
          const SizedBox(height: 8),
          Card(
            color: Colors.teal.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total Penjualan'),
                  const SizedBox(height: 4),
                  Text(
                    _rupiah.format(total),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  Text('${active.length} transaksi berhasil • ${_transactions.where((t) => t.isCancelled).length} dibatalkan'),
                  const SizedBox(height: 4),
                  Text('Diskon: ${_rupiah.format(_discountTotal)}'),
                  Text('Estimasi laba transaksi: ${_rupiah.format(_profit)}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          ..._transactions.map(
            (t) => ListTile(
              title: Text(t.invoiceCode),
              subtitle: Text(_dateFmt.format(t.createdAt)),
              trailing: t.isCancelled
                  ? const Text('DIBATALKAN', style: TextStyle(color: Colors.red, fontSize: 11, fontWeight: FontWeight.bold))
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_rupiah.format(t.totalAmount), style: const TextStyle(fontWeight: FontWeight.bold)),
                        IconButton(
                          tooltip: 'Batalkan transaksi dan kembalikan stok',
                          icon: const Icon(Icons.undo, color: Colors.red),
                          onPressed: () => _cancelTransaction(t),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
