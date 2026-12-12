import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';

class DashboardScreen extends StatefulWidget {
  final AppDatabase db;
  final String storeId;

  const DashboardScreen({super.key, required this.db, required this.storeId});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _rupiah = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  bool _loading = true;
  String? _error;
  int _todayRevenue = 0;
  int _todayCount = 0;
  int _todayItems = 0;
  int _lowStockCount = 0;
  int _totalStockCost = 0;
  int _estimatedStockProfit = 0;
  List<MapEntry<String, int>> _topProducts = [];
  List<Transaction> _recent = [];
  List<Product> _lowStock = [];

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    setState(() { _loading = true; _error = null; });
    try {
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      final end = start.add(const Duration(days: 1));
      final allTransactions = await (widget.db.select(widget.db.transactions)
            ..where((t) => t.storeId.equals(widget.storeId)))
          .get();
      final today = allTransactions
          .where((t) => t.status == 'completed' && !t.createdAt.isBefore(start) && t.createdAt.isBefore(end))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final products = await (widget.db.select(widget.db.products)
            ..where((p) => p.storeId.equals(widget.storeId))
            ..orderBy([(p) => OrderingTerm.asc(p.stock)]))
          .get();

      final ids = today.map((t) => t.id).toList();
      final items = ids.isEmpty
          ? <TransactionItem>[]
          : await (widget.db.select(widget.db.transactionItems)
                ..where((i) => i.transactionId.isIn(ids)))
              .get();
      final quantities = <String, int>{};
      var totalQty = 0;
      for (final item in items) {
        quantities[item.productName] = (quantities[item.productName] ?? 0) + item.qty;
        totalQty += item.qty;
      }
      final top = quantities.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final low = products.where((p) => p.stock <= 5).take(5).toList();

      if (!mounted) return;
      setState(() {
        _todayRevenue = today.fold(0, (sum, t) => sum + t.totalAmount);
        _todayCount = today.length;
        _todayItems = totalQty;
        _lowStock = low;
        _lowStockCount = products.where((p) => p.stock <= 5).length;
        _totalStockCost = products.fold(0, (sum, p) => sum + (p.costPrice > 0 && p.stock > 0 ? p.stock * p.costPrice : 0));
        _estimatedStockProfit = products.fold(0, (sum, p) => sum + (p.costPrice > 0 && p.stock > 0 ? p.stock * (p.sellPrice - p.costPrice) : 0));
        _topProducts = top.take(5).toList();
        _recent = today.take(5).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = 'Data dashboard gagal dimuat: $e'; _loading = false; });
    }
  }

  Widget _metricCard(String title, String value, IconData icon, Color color, String note) {
    return Card(
      elevation: 0,
      color: color.withOpacity(.09),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 7),
            Expanded(child: Text(title, style: TextStyle(color: Colors.grey.shade700, fontSize: 12))),
          ]),
          const SizedBox(height: 12),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold))),
          const SizedBox(height: 4),
          Text(note, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        ]),
      ),
    );
  }

  Widget _sectionTitle(String title, IconData icon) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Row(children: [Icon(icon, size: 19, color: Colors.teal), const SizedBox(width: 8),
      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))]),
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return RefreshIndicator(
      onRefresh: _loadDashboard,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
        children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Ringkasan usaha', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 3),
              Text(DateFormat('dd/MM/yyyy').format(now), style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
            ])),
            IconButton(onPressed: _loadDashboard, tooltip: 'Muat ulang', icon: const Icon(Icons.refresh)),
          ]),
          if (_loading) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null) Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: const TextStyle(color: Colors.red))))
          else ...[
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.55, crossAxisSpacing: 8, mainAxisSpacing: 8,
              children: [
                _metricCard('Omzet hari ini', _rupiah.format(_todayRevenue), Icons.payments_outlined, Colors.teal, 'Total transaksi hari ini'),
                _metricCard('Transaksi', '$_todayCount', Icons.receipt_long, Colors.blue, 'Nota berhasil tersimpan'),
                _metricCard('Barang terjual', '$_todayItems', Icons.shopping_bag_outlined, Colors.deepPurple, 'Jumlah unit hari ini'),
                _metricCard('Stok menipis', '$_lowStockCount', Icons.warning_amber_rounded, Colors.orange, 'Stok 5 atau kurang'),
                _metricCard('Total modal stok', _rupiah.format(_totalStockCost), Icons.account_balance_wallet_outlined, Colors.indigo, 'Barang dengan harga modal terisi'),
                _metricCard('Estimasi profit stok', _rupiah.format(_estimatedStockProfit), Icons.trending_up, Colors.green, 'Estimasi dari barang dengan modal terisi'),
              ],
            ),
            _sectionTitle('Produk terlaris hari ini', Icons.trending_up),
            Card(elevation: 0, child: _topProducts.isEmpty
              ? const Padding(padding: EdgeInsets.all(16), child: Text('Belum ada penjualan hari ini.'))
              : Column(children: [for (var i = 0; i < _topProducts.length; i++) ListTile(
                  dense: true, leading: CircleAvatar(radius: 15, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                  title: Text(_topProducts[i].key), trailing: Text('${_topProducts[i].value} terjual', style: const TextStyle(fontWeight: FontWeight.w600)),
                )]),
            ),
            _sectionTitle('Transaksi terbaru', Icons.history),
            Card(elevation: 0, child: _recent.isEmpty
              ? const Padding(padding: EdgeInsets.all(16), child: Text('Belum ada transaksi hari ini.'))
              : Column(children: [for (final t in _recent) ListTile(
                  dense: true, leading: const CircleAvatar(child: Icon(Icons.receipt, size: 18)),
                  title: Text(t.invoiceCode, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(DateFormat('HH:mm').format(t.createdAt)),
                  trailing: Text(_rupiah.format(t.totalAmount), style: const TextStyle(fontWeight: FontWeight.bold)),
                )]),
            ),
            _sectionTitle('Stok menipis', Icons.inventory_2_outlined),
            Card(elevation: 0, child: _lowStock.isEmpty
              ? const Padding(padding: EdgeInsets.all(16), child: Text('Semua stok masih di atas batas minimum.'))
              : Column(children: [for (final p in _lowStock) ListTile(
                  dense: true, leading: Icon(Icons.warning_amber, color: p.stock == 0 ? Colors.red : Colors.orange),
                  title: Text(p.name), trailing: Text('${p.stock} tersisa', style: TextStyle(fontWeight: FontWeight.bold, color: p.stock == 0 ? Colors.red : Colors.orange)),
                )]),
            ),
          ],
        ],
      ),
    );
  }
}
