import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../db/app_database.dart';
import '../settings/lan_pos_client.dart';
import '../settings/receipt_printer_service.dart';

class LanHistoryScreen extends StatefulWidget {
  final AppDatabase db;
  final String storeId;

  const LanHistoryScreen({super.key, required this.db, required this.storeId});

  @override
  State<LanHistoryScreen> createState() => _LanHistoryScreenState();
}

class _LanHistoryScreenState extends State<LanHistoryScreen> {
  final _rupiah = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  final _date = DateFormat('dd MMM yyyy, HH:mm');
  List<Map<String, dynamic>> _transactions = [];
  bool _loading = true;
  String? _error;
  final Set<String> _printing = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final rows = await LanPosClient().fetchTransactionHistory();
      if (!mounted) return;
      setState(() { _transactions = rows; _loading = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  Future<void> _reprint(Map<String, dynamic> transaction) async {
    final invoice = transaction['invoice'].toString();
    if (_printing.contains(invoice)) return;
    setState(() => _printing.add(invoice));
    try {
      final printer = await (widget.db.select(widget.db.printerSettings)
            ..where((p) => p.deviceId.equals('cashier')))
          .getSingleOrNull();
      if (printer == null || printer.printerType == 'none') {
        throw StateError('Atur printer HP kedua terlebih dahulu di Pengaturan.');
      }
      final items = (transaction['items'] as List).map((raw) {
        final item = raw as Map<String, dynamic>;
        return <String, dynamic>{
          'name': item['name'].toString(),
          'qty': item['qty'] as int,
          'price': item['price'] as int,
          'subtotal': item['subtotal'] as int,
        };
      }).toList();
      final error = await ReceiptPrinterService(widget.db, deviceId: 'cashier').printReceipt(
        storeId: widget.storeId,
        fallbackStoreName: 'Warung POS',
        invoice: invoice,
        items: items,
        subtotal: transaction['subtotal'] as int,
        discount: transaction['discount'] as int,
        total: transaction['total'] as int,
        paid: transaction['paid'] as int,
        change: (transaction['receivable'] as int) > 0
            ? -(transaction['receivable'] as int)
            : transaction['change'] as int,
        paymentMethod: transaction['paymentMethod'].toString(),
        createdAt: DateTime.parse(transaction['createdAt'].toString()),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(error == null ? 'Struk $invoice berhasil dicetak ulang.' : 'Transaksi tetap tersimpan. Cetak ulang gagal: $error'),
        ));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Cetak ulang gagal: $error')));
    } finally {
      if (mounted) setState(() => _printing.remove(invoice));
    }
  }

  String _paymentLabel(String value) => switch (value) {
    'cash' => 'Tunai',
    'transfer' => 'Transfer',
    'qris' => 'QRIS',
    'debit' => 'Debit',
    _ => 'Lainnya',
  };

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Riwayat transaksi belum dapat dimuat.'),
          const SizedBox(height: 8),
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Coba lagi')),
        ]),
      ));
    }
    if (_transactions.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Belum ada transaksi.'),
        TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Muat ulang')),
      ]));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _transactions.length,
        itemBuilder: (context, index) {
          final transaction = _transactions[index];
          final invoice = transaction['invoice'].toString();
          final items = transaction['items'] as List;
          final createdAt = DateTime.parse(transaction['createdAt'].toString());
          final status = transaction['status'].toString();
          final total = transaction['total'] as int;
          final paid = transaction['paid'] as int;
          return Card(
            child: ExpansionTile(
              title: Text(invoice, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${_date.format(createdAt)} • ${_rupiah.format(total)} • ${status == 'completed' ? 'Selesai' : status}'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ...items.map((raw) {
                      final item = raw as Map<String, dynamic>;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          Expanded(child: Text('${item['name']} × ${item['qty']}')),
                          Text(_rupiah.format(item['subtotal'] as int)),
                        ]),
                      );
                    }),
                    const Divider(),
                    Text('Subtotal: ${_rupiah.format(transaction['subtotal'] as int)}'),
                    Text('Diskon: ${_rupiah.format(transaction['discount'] as int)}'),
                    Text('Total: ${_rupiah.format(total)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text('Dibayar: ${_rupiah.format(paid)}'),
                    Text('Metode: ${_paymentLabel(transaction['paymentMethod'].toString())}'),
                    if ((transaction['receivable'] as int) > 0)
                      Text('Sisa piutang: ${_rupiah.format(transaction['receivable'] as int)}'),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: status == 'completed' && !_printing.contains(invoice) ? () => _reprint(transaction) : null,
                      icon: _printing.contains(invoice)
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.print),
                      label: const Text('Cetak ulang di HP kedua'),
                    ),
                  ]),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
