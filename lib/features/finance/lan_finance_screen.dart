import 'package:flutter/material.dart';

import '../../features/settings/lan_pos_client.dart';
import '../reports/report_calculations.dart';

class LanFinanceScreen extends StatefulWidget {
  const LanFinanceScreen({super.key});

  @override
  State<LanFinanceScreen> createState() => _LanFinanceScreenState();
}

class _LanFinanceScreenState extends State<LanFinanceScreen> {
  final LanPosClient _client = LanPosClient();
  Map<String, dynamic>? _snapshot;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _client.fetchFinanceSnapshot();
      if (mounted) setState(() => _snapshot = result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _rows(String key) {
    final raw = _snapshot?[key];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  int _sum(String key, String field) => _rows(key).fold<int>(
    0, (total, row) => total + ((row[field] as num?)?.toInt() ?? 0),
  );

  int _outstanding(String key, String totalField, String paidField) =>
      _rows(key).fold<int>(0, (total, row) {
        final original = (row[totalField] as num?)?.toInt() ?? 0;
        final paid = (row[paidField] as num?)?.toInt() ?? 0;
        return total + effectiveReceivableBalance(
          transactionTotalAmount: original,
          paidAmount: paid,
          adjustedOriginalAmount: original,
          cancelled: row['status'] == 'cancelled',
        );
      });

  String _money(int value) {
    final digits = value.abs().toString();
    final grouped = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return '${value < 0 ? '-' : ''}Rp $grouped';
  }

  Widget _metric(String title, int value, IconData icon) => Card(
    child: ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(title),
      subtitle: Text(_money(value), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cashIn = _rows('cashMovements')
        .where((row) => row['movementType'] == 'in')
        .fold<int>(0, (sum, row) => sum + ((row['amount'] as num?)?.toInt() ?? 0));
    final cashOut = _rows('cashMovements')
        .where((row) => row['movementType'] == 'out')
        .fold<int>(0, (sum, row) => sum + ((row['amount'] as num?)?.toInt() ?? 0));
    final receivables = _outstanding('receivables', 'originalAmount', 'paidAmount');
    final payables = _rows('purchases').fold<int>(0, (sum, row) {
      final total = (row['totalAmount'] as num?)?.toInt() ?? 0;
      final paid = (row['paidAmount'] as num?)?.toInt() ?? 0;
      return sum + outstandingPayableAmount(
        totalAmount: total,
        paidAmount: paid,
        cancelled: row['status'] == 'cancelled',
      );
    });
    final expenses = _sum('expenses', 'amount');
    final inventoryValue = _rows('products').fold<int>(0, (sum, row) {
      final stock = (row['stock'] as num?)?.toInt() ?? 0;
      final cost = (row['costPrice'] as num?)?.toInt() ?? 0;
      return sum + stock * cost;
    });

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Ringkasan keuangan HP utama', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  tooltip: 'Muat ulang',
                  onPressed: _loading ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const Text('Data hanya-baca dari HP utama. Perubahan transaksi dan keuangan dilakukan di HP utama.'),
            const SizedBox(height: 12),
            if (_loading && _snapshot == null)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            if (_error != null)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.cloud_off),
                  title: const Text('Data keuangan belum dapat dimuat'),
                  subtitle: Text(_error!),
                  trailing: TextButton(onPressed: _refresh, child: const Text('Coba lagi')),
                ),
              ),
            if (_snapshot != null) ...[
              _metric('Kas masuk (akumulasi)', cashIn, Icons.south_west),
              _metric('Kas keluar (akumulasi)', cashOut, Icons.north_east),
              _metric('Piutang tersisa', receivables, Icons.account_balance_wallet_outlined),
              _metric('Utang pemasok tersisa', payables, Icons.storefront_outlined),
              _metric('Biaya operasional tercatat', expenses, Icons.receipt_long),
              _metric('Nilai modal stok', inventoryValue, Icons.inventory_2_outlined),
              const SizedBox(height: 8),
              Text('Data tercatat', style: Theme.of(context).textTheme.titleMedium),
              Card(
                child: Column(
                  children: [
                    _count('Pemasok', 'suppliers'),
                    _count('Pembelian', 'purchases'),
                    _count('Pelanggan', 'customers'),
                    _count('Piutang', 'receivables'),
                    _count('Pembayaran piutang', 'receivablePayments'),
                    _count('Pembayaran pemasok', 'supplierPayments'),
                    _count('Mutasi stok', 'stockMovements'),
                  ],
                ),
              ),
              if (_loading) const LinearProgressIndicator(),
              if (_snapshot?['generatedAt'] is String)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Terakhir diperbarui: ${DateTime.tryParse(_snapshot!['generatedAt'] as String)?.toLocal() ?? ''}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _count(String label, String key) => ListTile(
    dense: true,
    title: Text(label),
    trailing: Text(_rows(key).length.toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
  );
}
