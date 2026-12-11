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
  String _period = 'today';
  bool _loading = true;
  int _totalSales = 0;
  int _totalCost = 0;
  int _grossProfit = 0;
  int _transactionCount = 0;
  bool _hasUnknownCost = false;
  List<Transaction> _transactions = [];

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    late DateTime start;
    late DateTime end;

    switch (_period) {
      case 'week':
        start = today.subtract(Duration(days: today.weekday - 1));
        end = start.add(const Duration(days: 7));
        break;
      case 'month':
        start = DateTime(now.year, now.month, 1);
        end = DateTime(now.year, now.month + 1, 1);
        break;
      default:
        start = today;
        end = today.add(const Duration(days: 1));
    }

    try {
      final rows = await (widget.db.select(widget.db.transactions)
            ..where((t) =>
                t.storeId.equals(widget.storeId) &
                t.createdAt.isBiggerOrEqualValue(start) &
                t.createdAt.isSmallerThanValue(end))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .get();

      final ids = rows.map((t) => t.id).toList();
      final items = ids.isEmpty
          ? <TransactionItem>[]
          : await (widget.db.select(widget.db.transactionItems)
                ..where((i) => i.transactionId.isIn(ids)))
              .get();

      final sales = rows.fold(0, (sum, t) => sum + t.totalAmount);
      final cost = items.fold(0, (sum, item) => sum + item.unitCost * item.qty);
      final profit = items.fold(
        0,
        (sum, item) => sum + (item.unitPrice - item.unitCost) * item.qty,
      );

      if (!mounted) return;
      setState(() {
        _transactions = rows.take(50).toList();
        _totalSales = sales;
        _totalCost = cost;
        _grossProfit = profit;
        _transactionCount = rows.length;
        _hasUnknownCost = items.any((item) => item.unitCost <= 0);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Laporan gagal dimuat. Coba muat ulang.')),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  String get _periodLabel {
    switch (_period) {
      case 'week':
        return 'Minggu ini';
      case 'month':
        return 'Bulan ini';
      default:
        return 'Hari ini';
    }
  }

  Widget _summaryCard(String title, int value, IconData icon, Color color, String note) {
    return Card(
      elevation: 0,
      color: color.withOpacity(.08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _rupiah.format(value),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 4),
            Text(note, style: TextStyle(fontSize: 10, color: Colors.grey.shade700)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Text(
            'Laporan Penjualan',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'today', label: Text('Harian')),
              ButtonSegment(value: 'week', label: Text('Mingguan')),
              ButtonSegment(value: 'month', label: Text('Bulanan')),
            ],
            selected: {_period},
            onSelectionChanged: (selection) {
              setState(() => _period = selection.first);
              _load();
            },
          ),
          const SizedBox(height: 8),
          Text(_periodLabel, style: TextStyle(color: Colors.grey.shade700)),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.35,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              children: [
                _summaryCard('Omzet', _totalSales, Icons.payments_outlined, Colors.teal, 'Total penjualan'),
                _summaryCard('Modal terjual', _totalCost, Icons.account_balance_wallet_outlined, Colors.indigo, 'Modal barang terjual'),
                _summaryCard('Laba kotor', _grossProfit, Icons.trending_up, Colors.green, 'Sebelum biaya operasional'),
                Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.receipt_long, color: Colors.blue),
                        const SizedBox(height: 8),
                        const Text('Transaksi', style: TextStyle(fontSize: 12)),
                        const SizedBox(height: 6),
                        Text(
                          '$_transactionCount',
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text('Nota pada periode ini', style: TextStyle(fontSize: 10, color: Colors.grey.shade700)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (_hasUnknownCost)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Catatan: sebagian barang belum memiliki harga modal pada saat transaksi. Laba kotor yang tampil belum mencakup barang tersebut.',
                  style: TextStyle(fontSize: 12, color: Colors.orange),
                ),
              ),
            const SizedBox(height: 12),
            const Text('Riwayat transaksi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_transactions.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Belum ada transaksi pada periode ini.'),
              )
            else
              ..._transactions.map(
                (t) => ListTile(
                  title: Text(t.invoiceCode),
                  subtitle: Text(_dateFmt.format(t.createdAt)),
                  trailing: Text(
                    _rupiah.format(t.totalAmount),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
