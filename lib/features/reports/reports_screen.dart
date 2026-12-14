import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/painting.dart' as painting;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:excel_community/excel_community.dart';
import 'package:intl/intl.dart';
import '../../db/app_database.dart';
import 'report_calculations.dart';
import '../settings/receipt_printer_service.dart';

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
  bool _exporting = false;
  List<Transaction> _exportTransactions = [];
  List<SalesReturn> _periodReturns = [];
  int _totalSales = 0;
  int _totalCost = 0;
  int _grossProfit = 0;
  int _totalExpenses = 0;
  int _totalReturns = 0;
  int _fundsOpening = 0;
  int _fundsIn = 0;
  int _fundsOut = 0;
  int _fundsClosing = 0;
  int _netProfit = 0;
  double _netMargin = 0;
  int _transactionCount = 0;
  Map<String, int> _paymentTotals = {};
  Map<String, int> _supplierPaymentTotals = {};
  Map<String, int> _receivablePaymentTotals = {};
  List<MapEntry<String, int>> _fastMoving = [];
  List<MapEntry<String, int>> _slowMoving = [];
  bool _hasUnknownCost = false;
  List<Transaction> _transactions = [];
  Map<int, List<TransactionItem>> _itemsByTransaction = {};
  Map<int, List<SalesReturn>> _returnsByTransaction = {};
  Map<int, List<SalesReturnItem>> _returnItemsByReturn = {};
  Map<int, int> _receivableBalancesByTransaction = {};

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
      case 'year':
        start = DateTime(now.year, 1, 1);
        end = DateTime(now.year + 1, 1, 1);
        break;
      default:
        start = today;
        end = today.add(const Duration(days: 1));
    }

    try {
      final allRows = await (widget.db.select(widget.db.transactions)
            ..where((t) => t.storeId.equals(widget.storeId))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
          .get();
      // Keep period transactions separate from the detail list: a return
      // recorded in this period may belong to a sale from an earlier period.
      final rows = allRows
          .where((t) => !t.createdAt.isBefore(start) && t.createdAt.isBefore(end))
          .toList();
      final allReturns = await (widget.db.select(widget.db.salesReturns)
            ..where((r) => r.storeId.equals(widget.storeId)))
          .get();
      final periodReturns = allReturns
          .where((r) => !r.createdAt.isBefore(start) && r.createdAt.isBefore(end))
          .toList();
      final returnTransactionIds = periodReturns.map((r) => r.transactionId).toSet();
      final recentPeriodRows = rows.take(50).toList();
      final recentPeriodIds = recentPeriodRows.map((t) => t.id).toSet();
      // Keep the normal 50-invoice limit, but always include the source
      // invoice for every return in this period, even if that old invoice
      // falls outside the 50 most recent sales.
      final displayRows = <Transaction>[
        ...recentPeriodRows,
        ...allRows.where((t) =>
            returnTransactionIds.contains(t.id) && !recentPeriodIds.contains(t.id)),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      // Financial calculations below must use rows/activeRows only. displayRows
      // adds older invoices solely so users can inspect the return context.
      final activeRows = rows.where((t) => t.status == 'completed').toList();
      final ids = displayRows.map((t) => t.id).toList();
      final items = ids.isEmpty
          ? <TransactionItem>[]
          : await (widget.db.select(widget.db.transactionItems)
                ..where((i) => i.transactionId.isIn(ids)))
              .get();

      final groupedItems = <int, List<TransactionItem>>{};
      for (final item in items) {
        groupedItems.putIfAbsent(item.transactionId, () => []).add(item);
      }

      final expenseRows = await (widget.db.select(widget.db.expenses)
            ..where((e) => e.storeId.equals(widget.storeId)))
          .get();
      final periodExpenses = expenseRows.where((e) => !e.createdAt.isBefore(start) && e.createdAt.isBefore(end)).toList();
      final expenses = periodExpenses.fold(0, (sum, e) => sum + e.amount);
      final returnIds = allReturns.map((r) => r.id).toList();
      final allReturnItems = returnIds.isEmpty ? <SalesReturnItem>[] : await (widget.db.select(widget.db.salesReturnItems)
            ..where((r) => r.returnId.isIn(returnIds))).get();
      final periodReturnIds = periodReturns.map((r) => r.id).toSet();
      final returnItems = allReturnItems.where((item) => periodReturnIds.contains(item.returnId)).toList();
      final returnsByTransaction = <int, List<SalesReturn>>{};
      for (final item in allReturns) {
        returnsByTransaction.putIfAbsent(item.transactionId, () => []).add(item);
      }
      final returnItemsByReturn = <int, List<SalesReturnItem>>{};
      for (final item in allReturnItems) {
        returnItemsByReturn.putIfAbsent(item.returnId, () => []).add(item);
      }
      final returnAmount = periodReturns.fold(0, (sum, r) => sum + r.refundAmount);
      final returnedCost = returnItems.fold(0, (sum, r) => sum + r.unitCost * r.qty);
      final cashRows = await (widget.db.select(widget.db.cashMovements)
            ..where((m) => m.storeId.equals(widget.storeId)))
          .get();
      final openingFunds = cashRows
          .where((m) => m.createdAt.isBefore(start))
          .fold<int>(0, (sum, m) => sum + (m.movementType == 'in' ? m.amount : -m.amount));
      final periodCashRows = cashRows
          .where((m) => !m.createdAt.isBefore(start) && m.createdAt.isBefore(end))
          .toList();
      final fundsIn = periodCashRows
          .where((m) => m.movementType == 'in')
          .fold<int>(0, (sum, m) => sum + m.amount);
      final fundsOut = periodCashRows
          .where((m) => m.movementType == 'out')
          .fold<int>(0, (sum, m) => sum + m.amount);
      final paymentTotals = <String, int>{};
      for (final transaction in activeRows) {
        // Payment-method totals represent money actually received at checkout.
        // Any unpaid remainder is reported separately as a receivable and must
        // not be counted as cash/transfer/QRIS collected yet.
        final received = receivedPaymentAmount(
          totalAmount: transaction.totalAmount,
          paidAmount: transaction.paidAmount,
        );
        paymentTotals[transaction.paymentMethod] =
            (paymentTotals[transaction.paymentMethod] ?? 0) + received;
      }
      final supplierPaymentRows = await (widget.db.select(widget.db.supplierPayments)
            ..where((p) => p.storeId.equals(widget.storeId)))
          .get();
      final supplierPaymentTotals = <String, int>{};
      for (final payment in supplierPaymentRows.where((p) => !p.createdAt.isBefore(start) && p.createdAt.isBefore(end))) {
        supplierPaymentTotals[payment.paymentMethod] = (supplierPaymentTotals[payment.paymentMethod] ?? 0) + payment.amount;
      }
      final receivableRows = await (widget.db.select(widget.db.receivables)
            ..where((r) => r.storeId.equals(widget.storeId)))
          .get();
      final receivableBalances = <int, int>{
        for (final receivable in receivableRows)
          if (receivable.transactionId != null)
            receivable.transactionId!: effectiveReceivableBalance(
              transactionTotalAmount: receivable.originalAmount,
              paidAmount: receivable.paidAmount,
              adjustedOriginalAmount: receivable.originalAmount,
              cancelled: receivable.status == 'cancelled',
            ),
      };
      final receivablePaymentRows = await (widget.db.select(widget.db.receivablePayments)
            ..where((p) => p.storeId.equals(widget.storeId)))
          .get();
      final receivablePaymentTotals = <String, int>{};
      for (final payment in receivablePaymentRows.where((p) => !p.createdAt.isBefore(start) && p.createdAt.isBefore(end))) {
        receivablePaymentTotals[payment.paymentMethod] = (receivablePaymentTotals[payment.paymentMethod] ?? 0) + payment.amount;
      }
      // Voided transactions remain in the detail list, but must not affect
      // sales, cost of goods, profit, or product movement summaries.
      final activeTransactionIds = activeRows.map((transaction) => transaction.id).toSet();
      final activeItems = items
          .where((item) => activeTransactionIds.contains(item.transactionId))
          .toList();
      final movementQty = <String, int>{};
      for (final item in activeItems) {
        movementQty[item.productName] = (movementQty[item.productName] ?? 0) + item.qty;
      }
      final fastMoving = movementQty.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      final slowMoving = movementQty.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
      final sales = activeRows.fold(0, (sum, t) => sum + t.totalAmount) - returnAmount;
      final discounts = activeRows.fold(0, (sum, t) => sum + t.discountAmount);
      final knownCostItems = activeItems.where((item) => item.unitCost > 0).toList();
      final cost = knownCostItems.fold(0, (sum, item) => sum + item.unitCost * item.qty) - returnedCost;
      final profit = knownCostItems.fold(
            0,
            (sum, item) => sum + (item.unitPrice - item.unitCost) * item.qty,
          ) -
          discounts - returnAmount + returnedCost;

      if (!mounted) return;
      setState(() {
        _transactions = displayRows;
        _exportTransactions = rows;
        _periodReturns = periodReturns;
        _itemsByTransaction = groupedItems;
        _returnsByTransaction = returnsByTransaction;
        _returnItemsByReturn = returnItemsByReturn;
        _receivableBalancesByTransaction = receivableBalances;
        _totalSales = sales;
        _totalCost = cost;
        _grossProfit = profit;
        _totalExpenses = expenses;
        _totalReturns = returnAmount;
        _fundsOpening = openingFunds;
        _fundsIn = fundsIn;
        _fundsOut = fundsOut;
        _fundsClosing = openingFunds + fundsIn - fundsOut;
        _netProfit = profit - expenses;
        _netMargin = sales <= 0 ? 0.0 : ((profit - expenses) / sales) * 100;
        _paymentTotals = paymentTotals;
        _supplierPaymentTotals = supplierPaymentTotals;
        _receivablePaymentTotals = receivablePaymentTotals;
        _fastMoving = fastMoving.take(5).toList();
        _slowMoving = slowMoving.take(5).toList();
        _transactionCount = activeRows.length;
        _hasUnknownCost = activeItems.any((item) => item.unitCost <= 0);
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

  Future<void> _exportPdf() async {
    setState(() => _exporting = true);
    try {
      final document = pw.Document();
      document.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (context) => [
          pw.Text('Laporan POS Warung', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.Text('Periode: $_periodLabel'),
          pw.SizedBox(height: 12),
          pw.Text('Omzet: ${_rupiah.format(_totalSales)}'),
          pw.Text('Modal barang terjual: ${_rupiah.format(_totalCost)}'),
          pw.Text('Laba kotor: ${_hasUnknownCost ? 'Belum lengkap' : _rupiah.format(_grossProfit)}'),
          pw.Text('Retur / refund: ${_rupiah.format(_totalReturns)}'),
          pw.Text('Biaya operasional: ${_rupiah.format(_totalExpenses)}'),
          pw.Text('Laba bersih: ${_hasUnknownCost ? 'Belum lengkap' : _rupiah.format(_netProfit)}'),
          pw.Text('Margin laba bersih: ${_hasUnknownCost ? 'Belum lengkap' : '${_netMargin.toStringAsFixed(2)}%'}'),
          pw.SizedBox(height: 6),
          pw.Text('ARUS DANA', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.Text('Saldo awal dana: ${_rupiah.format(_fundsOpening)}'),
          pw.Text('Dana masuk: ${_rupiah.format(_fundsIn)}'),
          pw.Text('Dana keluar: ${_rupiah.format(_fundsOut)}'),
          pw.Text('Saldo akhir dana: ${_rupiah.format(_fundsClosing)}'),
          pw.SizedBox(height: 6),
          pw.Text('PENERIMAAN PENJUALAN BERDASARKAN METODE'),
          ..._paymentTotals.entries.map((e) => pw.Text('${_paymentLabel(e.key)}: ${_rupiah.format(e.value)}')),
          pw.Text('PENERIMAAN PIUTANG BERDASARKAN METODE'),
          ..._receivablePaymentTotals.entries.map((e) => pw.Text('${_paymentLabel(e.key)}: ${_rupiah.format(e.value)}')),
          pw.Text('PEMBAYARAN PEMASOK BERDASARKAN METODE'),
          ..._supplierPaymentTotals.entries.map((e) => pw.Text('${_paymentLabel(e.key)}: ${_rupiah.format(e.value)}')), 
          if (_hasUnknownCost) pw.Text('Catatan: laba belum lengkap karena ada barang tanpa harga modal.'),
          pw.SizedBox(height: 14),
          pw.Text('RINCIAN RETUR PADA PERIODE', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          if (_periodReturns.isEmpty)
            pw.Text('Tidak ada retur pada periode ini.')
          else
            pw.TableHelper.fromTextArray(
              headers: ['Nota asal', 'Tanggal retur', 'Barang / jumlah', 'Alasan', 'Refund'],
              data: _periodReturns.map((r) {
                final source = _transactions.where((t) => t.id == r.transactionId);
                final invoice = source.isEmpty ? 'Nota #${r.transactionId}' : source.first.invoiceCode;
                final returnedItems = (_returnItemsByReturn[r.id] ?? [])
                    .map((item) => '${item.productName} x${item.qty}')
                    .join(', ');
                return [invoice, _dateFmt.format(r.createdAt), returnedItems,
                    r.reason, _rupiah.format(r.refundAmount)];
              }).toList(),
            ),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: ['Nota', 'Tanggal', 'Metode', 'Total', 'Dibayar', 'Piutang', 'Status'],
            data: _exportTransactions.map((t) => [
              t.invoiceCode,
              _dateFmt.format(t.createdAt),
              _paymentLabel(t.paymentMethod),
              _rupiah.format(t.totalAmount),
              _rupiah.format(t.paidAmount),
              _rupiah.format(_outstandingForTransaction(t)),
              t.status == 'completed' ? 'Selesai' : 'Dibatalkan',
            ]).toList(),
          ),
        ],
      ));
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/laporan_pos_${DateTime.now().millisecondsSinceEpoch}.pdf');
      await file.writeAsBytes(await document.save(), flush: true);
      await Share.shareXFiles([XFile(file.path)], text: 'Laporan POS Warung - $_periodLabel');
    } catch (error) {
      _showExportError(error);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportExcel() async {
    setState(() => _exporting = true);
    try {
      final excel = Excel.createExcel();
      final sheet = excel['Laporan'];
      sheet.appendRow([TextCellValue('Laporan POS Warung - $_periodLabel')]);
      sheet.appendRow([TextCellValue('Omzet'), IntCellValue(_totalSales)]);
      sheet.appendRow([TextCellValue('Modal barang terjual'), IntCellValue(_totalCost)]);
      sheet.appendRow([TextCellValue('Laba kotor'), TextCellValue(_hasUnknownCost ? 'Belum lengkap' : _grossProfit.toString())]);
      sheet.appendRow([TextCellValue('Retur / refund'), IntCellValue(_totalReturns)]);
      sheet.appendRow([TextCellValue('Biaya operasional'), IntCellValue(_totalExpenses)]);
      sheet.appendRow([TextCellValue('Laba bersih'), TextCellValue(_hasUnknownCost ? 'Belum lengkap' : _netProfit.toString())]);
      sheet.appendRow([TextCellValue('Margin laba bersih (%)'), TextCellValue(_hasUnknownCost ? 'Belum lengkap' : _netMargin.toStringAsFixed(2))]);
      sheet.appendRow([]);
      sheet.appendRow([TextCellValue('ARUS DANA')]);
      sheet.appendRow([TextCellValue('Saldo awal dana'), IntCellValue(_fundsOpening)]);
      sheet.appendRow([TextCellValue('Dana masuk'), IntCellValue(_fundsIn)]);
      sheet.appendRow([TextCellValue('Dana keluar'), IntCellValue(_fundsOut)]);
      sheet.appendRow([TextCellValue('Saldo akhir dana'), IntCellValue(_fundsClosing)]);
      sheet.appendRow([]);
      sheet.appendRow([TextCellValue('Penerimaan penjualan berdasarkan metode')]);
      for (final e in _paymentTotals.entries) { sheet.appendRow([TextCellValue(_paymentLabel(e.key)), IntCellValue(e.value)]); }
      sheet.appendRow([TextCellValue('Penerimaan piutang berdasarkan metode')]);
      for (final e in _receivablePaymentTotals.entries) { sheet.appendRow([TextCellValue(_paymentLabel(e.key)), IntCellValue(e.value)]); }
      sheet.appendRow([TextCellValue('Pembayaran pemasok berdasarkan metode')]);
      for (final e in _supplierPaymentTotals.entries) { sheet.appendRow([TextCellValue(_paymentLabel(e.key)), IntCellValue(e.value)]); }
      if (_hasUnknownCost) sheet.appendRow([TextCellValue('Catatan'), TextCellValue('Laba belum lengkap karena ada barang tanpa harga modal.')]);
      sheet.appendRow([]);
      sheet.appendRow([TextCellValue('RINCIAN RETUR PADA PERIODE')]);
      sheet.appendRow(['Nota asal', 'Tanggal retur', 'Barang', 'Jumlah', 'Alasan', 'Refund']
          .map((v) => TextCellValue(v)).toList());
      for (final r in _periodReturns) {
        final source = _transactions.where((t) => t.id == r.transactionId);
        final invoice = source.isEmpty ? 'Nota #${r.transactionId}' : source.first.invoiceCode;
        final items = _returnItemsByReturn[r.id] ?? [];
        if (items.isEmpty) {
          sheet.appendRow([TextCellValue(invoice), TextCellValue(_dateFmt.format(r.createdAt)),
            TextCellValue('-'), IntCellValue(0), TextCellValue(r.reason), IntCellValue(r.refundAmount)]);
        } else {
          for (var i = 0; i < items.length; i++) {
            final item = items[i];
            sheet.appendRow([TextCellValue(invoice), TextCellValue(_dateFmt.format(r.createdAt)),
              TextCellValue(item.productName), IntCellValue(item.qty),
              TextCellValue(i == 0 ? r.reason : ''), IntCellValue(i == 0 ? r.refundAmount : 0)]);
          }
        }
      }
      sheet.appendRow([]);
      sheet.appendRow(['Nota', 'Tanggal', 'Metode pembayaran', 'Total', 'Dibayar', 'Piutang', 'Status'].map((v) => TextCellValue(v)).toList());
      for (final t in _exportTransactions) {
        sheet.appendRow([
          TextCellValue(t.invoiceCode),
          TextCellValue(_dateFmt.format(t.createdAt)),
          TextCellValue(_paymentLabel(t.paymentMethod)),
          IntCellValue(t.totalAmount),
          IntCellValue(t.paidAmount),
          IntCellValue(_outstandingForTransaction(t)),
          TextCellValue(t.status),
        ]);
      }
      final bytes = excel.encode();
      if (bytes == null) throw StateError('File Excel gagal dibuat.');
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/laporan_pos_${DateTime.now().millisecondsSinceEpoch}.xlsx');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(file.path)], text: 'Laporan POS Warung - $_periodLabel');
    } catch (error) {
      _showExportError(error);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _showExportError(Object error) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Ekspor laporan gagal: $error')),
    );
  }

  Future<void> _shareReceipt(Transaction transaction) async {
    final items = _itemsByTransaction[transaction.id] ?? [];
    if (items.isEmpty) return;
    final profile = await (widget.db.select(widget.db.storeProfiles)
          ..where((p) => p.storeId.equals(widget.storeId)))
        .getSingleOrNull();
    final subtotal = items.fold<int>(0, (sum, item) => sum + item.subtotal);
    final outstanding = _outstandingForTransaction(transaction);
    final document = pw.Document();
    document.addPage(pw.Page(
      pageFormat: PdfPageFormat.roll80,
      build: (context) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Center(child: pw.Text(profile?.storeName ?? 'Warung POS', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold))),
        if ((profile?.address ?? '').isNotEmpty) pw.Center(child: pw.Text(profile!.address!, style: const pw.TextStyle(fontSize: 8))),
        pw.Divider(),
        pw.Text(transaction.invoiceCode),
        pw.Text(_dateFmt.format(transaction.createdAt)),
        pw.Divider(),
        ...items.map((item) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(item.productName),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('${item.qty} x ${_rupiah.format(item.unitPrice)}'),
            pw.Text(_rupiah.format(item.subtotal)),
          ]),
        ])),
        pw.Divider(),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Subtotal'), pw.Text(_rupiah.format(subtotal))]),
        if (transaction.discountAmount > 0)
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('Diskon'), pw.Text('-${_rupiah.format(transaction.discountAmount)}'),
          ]),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('TOTAL'), pw.Text(_rupiah.format(transaction.totalAmount))]),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text('Bayar'), pw.Text(_rupiah.format(transaction.paidAmount))]),
        if (transaction.changeAmount >= 0)
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('Kembali'), pw.Text(_rupiah.format(transaction.changeAmount)),
          ])
        else
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
            pw.Text('Sisa piutang'), pw.Text(_rupiah.format(outstanding)),
          ]),
        pw.Text('Metode: ${_paymentLabel(transaction.paymentMethod)}'),
        pw.Center(child: pw.Text('Terima kasih telah berbelanja')),
      ]),
    ));
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/struk_${transaction.invoiceCode}.pdf');
    await file.writeAsBytes(await document.save(), flush: true);
    await Share.shareXFiles([XFile(file.path)], text: 'Struk ${transaction.invoiceCode}');
  }

  Future<void> _returnItems(Transaction transaction) async {
    if (transaction.status != 'completed') return;
    final items = _itemsByTransaction[transaction.id] ?? [];
    if (items.isEmpty) return;

    final remaining = <int, int>{};
    for (final item in items) {
      final prior = await (widget.db.select(widget.db.salesReturnItems)
            ..where((r) => r.transactionItemId.equals(item.id))).get();
      remaining[item.id] = (item.qty -
          prior.fold<int>(0, (sum, row) => sum + row.qty))
          .clamp(0, item.qty)
          .toInt();
    }

    final controllers = <int, TextEditingController>{
      for (final item in items) item.id: TextEditingController(text: '0'),
    };
    final reason = TextEditingController();
    bool accepted = false;
    try {
      accepted = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Retur barang • ${transaction.invoiceCode}'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ...items.map((item) => Row(children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.productName,
                                      style: const TextStyle(fontWeight: FontWeight.w600)),
                                  Text('Terjual ${item.qty} • Sisa dapat diretur ${remaining[item.id]}'),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 72,
                              child: TextField(
                                controller: controllers[item.id],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Retur'),
                              ),
                            ),
                          ])),
                      TextField(
                        controller: reason,
                        decoration: const InputDecoration(labelText: 'Alasan retur'),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () {
                    final any = items.any((item) =>
                        (int.tryParse(controllers[item.id]!.text) ?? 0) > 0);
                    if (any && reason.text.trim().isNotEmpty) {
                      Navigator.pop(ctx, true);
                    }
                  },
                  child: const Text('Simpan retur'),
                ),
              ],
            ),
          ) ??
          false;
      if (!accepted) return;

      final quantities = <int, int>{};
      for (final item in items) {
        final raw = controllers[item.id]!.text.trim();
        final qty = raw.isEmpty ? 0 : int.tryParse(raw);
        if (qty == null || qty < 0 || qty > (remaining[item.id] ?? 0)) {
          throw StateError('Jumlah retur ${item.productName} tidak valid.');
        }
        if (qty > 0) quantities[item.id] = qty;
      }
      if (quantities.isEmpty) return;

      // Re-check the sale and all prior returns inside the same write
      // transaction. This prevents two rapid submissions from returning the
      // same sold quantity twice.
      var receivableReduction = 0;
      final refundAmount = await widget.db.transaction(() async {
        final current = await (widget.db.select(widget.db.transactions)
              ..where((row) => row.id.equals(transaction.id)))
            .getSingleOrNull();
        if (current == null ||
            current.storeId != widget.storeId ||
            current.status != 'completed') {
          throw StateError('Nota sudah dibatalkan, tidak tersedia, atau bukan milik toko ini.');
        }
        final currentItems = await (widget.db.select(widget.db.transactionItems)
              ..where((row) => row.transactionId.equals(transaction.id)))
            .get();
        final currentById = {for (final item in currentItems) item.id: item};
        final originalSubtotal = currentItems.fold<int>(
            0, (sum, item) => sum + item.subtotal);
        var grossRefund = 0;

        for (final entry in quantities.entries) {
          final item = currentById[entry.key];
          if (item == null) {
            throw StateError('Rincian barang nota berubah. Muat ulang laporan.');
          }
          final prior = await (widget.db.select(widget.db.salesReturnItems)
                ..where((row) => row.transactionItemId.equals(item.id)))
              .get();
          final alreadyReturned =
              prior.fold<int>(0, (sum, row) => sum + row.qty);
          if (entry.value <= 0 || alreadyReturned + entry.value > item.qty) {
            throw StateError(
                'Jumlah retur ${item.productName} melebihi sisa yang dapat diretur.');
          }
          grossRefund += item.unitPrice * entry.value;
        }

        final priorReturns = await (widget.db.select(widget.db.salesReturns)
              ..where((row) => row.transactionId.equals(transaction.id)))
            .get();
        final priorReturnIds = priorReturns.map((row) => row.id).toList();
        final priorReturnItems = priorReturnIds.isEmpty
            ? <SalesReturnItem>[]
            : await (widget.db.select(widget.db.salesReturnItems)
                  ..where((row) => row.returnId.isIn(priorReturnIds)))
                .get();
        final previouslyReturnedGross = priorReturnItems.fold<int>(
          0,
          (sum, row) => sum + row.unitPrice * row.qty,
        );
        final previouslyRefundedAmount = priorReturns.fold<int>(
          0,
          (sum, row) => sum + row.refundAmount,
        );
        final refund = incrementalRefundAfterDiscount(
          originalSubtotal: originalSubtotal,
          discountAmount: current.discountAmount,
          previouslyReturnedGross: previouslyReturnedGross,
          currentReturnedGross: grossRefund,
          previouslyRefundedAmount: previouslyRefundedAmount,
        );
        final returnId = await widget.db.into(widget.db.salesReturns).insert(
              SalesReturnsCompanion.insert(
                storeId: Value(widget.storeId),
                transactionId: transaction.id,
                requestId: Value('RET-${DateTime.now().microsecondsSinceEpoch}'),
                refundAmount: refund,
                reason: reason.text.trim(),
              ),
            );

        for (final entry in quantities.entries) {
          final item = currentById[entry.key]!;
          final qty = entry.value;
          final product = await (widget.db.select(widget.db.products)
                ..where((row) => row.id.equals(item.productId)))
              .getSingleOrNull();
          if (product == null || product.storeId != widget.storeId) {
            throw StateError(
                'Barang ${item.productName} tidak ditemukan di toko ini; retur dibatalkan agar stok dan catatan tetap konsisten.');
          }
          final nextStock = product.stock + qty;
          await widget.db.into(widget.db.salesReturnItems).insert(
                SalesReturnItemsCompanion.insert(
                  returnId: returnId,
                  transactionItemId: item.id,
                  productId: item.productId,
                  productName: item.productName,
                  qty: qty,
                  unitPrice: item.unitPrice,
                  unitCost: item.unitCost,
                  subtotal: item.unitPrice * qty,
                ),
              );
          await (widget.db.update(widget.db.products)
                ..where((row) => row.id.equals(product.id)))
              .write(ProductsCompanion(
            stock: Value(nextStock),
            updatedAt: Value(DateTime.now()),
          ));
          await widget.db.into(widget.db.stockMovements).insert(
                StockMovementsCompanion.insert(
                  storeId: Value(widget.storeId),
                  productId: product.id,
                  productName: item.productName,
                  qtyDelta: qty,
                  stockBefore: product.stock,
                  stockAfter: nextStock,
                  reason: 'Retur nota ${transaction.invoiceCode}: ${reason.text.trim()}',
                ),
              );
        }

        // A return first reduces any unpaid balance on the original sale.
        // Only the portion already collected from the customer is paid back in cash.
        final receivable = await (widget.db.select(widget.db.receivables)
              ..where((row) => row.transactionId.equals(transaction.id)))
            .getSingleOrNull();
        receivableReduction = 0;
        var receivableBalance = 0;
        if (receivable != null) {
          if (receivable.storeId != widget.storeId ||
              receivable.status == 'cancelled') {
            throw StateError(
                'Data piutang nota tidak konsisten atau bukan milik toko ini. Retur dibatalkan agar kas dan piutang tetap aman.');
          }
          receivableBalance = effectiveReceivableBalance(
            transactionTotalAmount: receivable.originalAmount,
            paidAmount: receivable.paidAmount,
          );
        }
        final allocation = allocateReturnRefund(
          refundAmount: refund,
          receivableBalance: receivableBalance,
        );
        receivableReduction = allocation.receivableReduction;
        if (receivable != null && receivableReduction > 0) {
          final adjustedOriginal = receivable.originalAmount - receivableReduction;
          final nextStatus = adjustedOriginal <= receivable.paidAmount
              ? 'paid'
              : (receivable.paidAmount > 0 ? 'partial' : 'open');
          await (widget.db.update(widget.db.receivables)
                ..where((row) => row.id.equals(receivable.id)))
              .write(ReceivablesCompanion(
            originalAmount: Value(adjustedOriginal),
            status: Value(nextStatus),
          ));
        }
        final cashRefund = allocation.cashRefund;
        if (cashRefund > 0) {
          await widget.db.into(widget.db.cashMovements).insert(
                CashMovementsCompanion.insert(
                  storeId: Value(widget.storeId),
                  movementType: 'out',
                  category: 'Pengembalian penjualan',
                  amount: cashRefund,
                  referenceType: const Value('sales_return'),
                  referenceId: Value(returnId),
                  notes: Value('Retur ${transaction.invoiceCode}'),
                ),
              );
        }
        return refund;
      });

      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Retur tersimpan. Piutang berkurang ${_rupiah.format(receivableReduction)}; pengembalian tunai ${_rupiah.format(refundAmount - receivableReduction)}. Stok sudah diperbarui.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Retur gagal: $error')),
        );
      }
    } finally {
      for (final controller in controllers.values) {
        controller.dispose();
      }
      reason.dispose();
    }
  }

  Future<void> _reprintReceipt(Transaction transaction) async {
    final items = _itemsByTransaction[transaction.id] ?? [];
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Rincian barang tidak tersedia untuk nota ini.')));
      return;
    }
    final printer = await (widget.db.select(widget.db.printerSettings)..where((p) => p.deviceId.equals('main'))).getSingleOrNull();
    if (printer == null || printer.printerType == 'none') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Atur printer HP utama terlebih dahulu di Pengaturan.')));
      return;
    }
    final subtotal = items.fold<int>(0, (sum, item) => sum + item.subtotal);
    final error = await ReceiptPrinterService(widget.db, deviceId: 'main').printReceipt(
      storeId: widget.storeId,
      fallbackStoreName: 'Warung POS',
      invoice: transaction.invoiceCode,
      items: items.map((item) => {'name': item.productName, 'qty': item.qty, 'price': item.unitPrice, 'subtotal': item.subtotal}).toList(),
      subtotal: subtotal,
      discount: transaction.discountAmount,
      total: transaction.totalAmount,
      paid: transaction.paidAmount,
      change: transaction.changeAmount,
      paymentMethod: transaction.paymentMethod,
      createdAt: transaction.createdAt,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(error == null ? 'Struk berhasil dicetak ulang.' : 'Transaksi tetap tersimpan. Cetak ulang gagal: $error'),
    ));
  }

  Future<void> _cancelTransaction(Transaction transaction) async {
    if (transaction.status != 'completed') return;
    final priorReturns = await (widget.db.select(widget.db.salesReturns)
          ..where((r) => r.transactionId.equals(transaction.id)))
        .get();
    if (priorReturns.isNotEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nota yang sudah memiliki retur tidak dapat dibatalkan penuh.')),
      );
      return;
    }
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Batalkan ${transaction.invoiceCode}?'),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Alasan pembatalan',
            hintText: 'Contoh: salah input barang',
          ),
          maxLines: 2,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Kembali')),
          FilledButton(
            onPressed: () {
              if (reasonCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Batalkan transaksi'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.db.transaction(() async {
        final currentTransaction = await (widget.db.select(widget.db.transactions)
              ..where((t) => t.id.equals(transaction.id)))
            .getSingleOrNull();
        if (currentTransaction == null ||
            currentTransaction.storeId != widget.storeId ||
            currentTransaction.status != 'completed') {
          throw StateError('Transaksi sudah dibatalkan, tidak tersedia, atau bukan milik toko ini.');
        }
        // Re-check inside the write transaction: a return may have been
        // recorded while the cancellation confirmation dialog was open.
        final returnsAtCancellation = await (widget.db.select(widget.db.salesReturns)
              ..where((r) => r.transactionId.equals(transaction.id)))
            .get();
        if (returnsAtCancellation.isNotEmpty) {
          throw StateError('Nota sudah memiliki retur dan tidak dapat dibatalkan penuh.');
        }
        await (widget.db.update(widget.db.transactions)
              ..where((t) => t.id.equals(transaction.id)))
            .write(TransactionsCompanion(
          status: const Value('voided'),
          voidReason: Value(reasonCtrl.text.trim()),
          voidedAt: Value(DateTime.now()),
        ));

        final items = await (widget.db.select(widget.db.transactionItems)
              ..where((i) => i.transactionId.equals(transaction.id)))
            .get();
        for (final item in items) {
          final product = await (widget.db.select(widget.db.products)
                ..where((p) => p.id.equals(item.productId)))
              .getSingleOrNull();
          if (product == null) {
            throw StateError('Barang ${item.productName} tidak ditemukan. Stok tidak dapat dikembalikan.');
          }
          final nextStock = product.stock + item.qty;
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
              productName: item.productName,
              qtyDelta: item.qty,
              stockBefore: product.stock,
              stockAfter: nextStock,
              reason: 'Pembatalan ${transaction.invoiceCode}: ${reasonCtrl.text.trim()}',
            ),
          );
        }
        final originalCashEntries = await (widget.db.select(widget.db.cashMovements)
              ..where((m) => m.referenceType.equals('transaction')))
            .get();
        CashMovement? originalCashEntry;
        for (final entry in originalCashEntries) {
          if (entry.referenceId == transaction.id && entry.movementType == 'in') {
            originalCashEntry = entry;
            break;
          }
        }
        var refundPaidAmount = originalCashEntry?.amount ?? 0;
        final receivable = await (widget.db.select(widget.db.receivables)
              ..where((r) => r.transactionId.equals(transaction.id)))
            .getSingleOrNull();
        if (receivable != null) {
          final payments = await (widget.db.select(widget.db.receivablePayments)
                ..where((p) => p.receivableId.equals(receivable.id)))
              .get();
          refundPaidAmount += payments.fold<int>(0, (sum, payment) => sum + payment.amount);
          await (widget.db.update(widget.db.receivables)..where((r) => r.id.equals(receivable.id))).write(
            const ReceivablesCompanion(status: Value('cancelled')),
          );
        }
        if (refundPaidAmount > 0) {
          await widget.db.into(widget.db.cashMovements).insert(CashMovementsCompanion.insert(
            storeId: Value(widget.storeId), movementType: 'out',
            category: 'Pengembalian dana pembatalan penjualan',
            amount: refundPaidAmount,
            referenceType: const Value('transaction'),
            referenceId: Value(transaction.id),
            notes: Value('Pembatalan ${transaction.invoiceCode}'),
          ));
        }
      });
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Transaksi dibatalkan dan stok dikembalikan.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Pembatalan gagal: $error')),
        );
      }
    }
  }

  int _outstandingForTransaction(Transaction transaction) {
    if (transaction.status != 'completed') return 0;
    return _receivableBalancesByTransaction[transaction.id] ??
        outstandingReceivableAmount(
          totalAmount: transaction.totalAmount,
          paidAmount: transaction.paidAmount,
        );
  }

  String _paymentLabel(String method) {
    switch (method) {
      case 'transfer': return 'Transfer bank';
      case 'qris': return 'QRIS';
      case 'debit': return 'Kartu debit';
      case 'other': return 'Lainnya';
      default: return 'Tunai';
    }
  }

  String get _periodLabel {
    switch (_period) {
      case 'week':
        return 'Minggu ini';
      case 'month':
        return 'Bulan ini';
      case 'year':
        return 'Tahun ini';
      default:
        return 'Hari ini';
    }
  }

  Widget _movementBar(MapEntry<String, int> entry, int maxValue) {
    final ratio = maxValue <= 0 ? 0.0 : (entry.value / maxValue).clamp(0.0, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(flex: 5, child: Text(entry.key, maxLines: 1, overflow: TextOverflow.ellipsis)),
        Expanded(flex: 4, child: LinearProgressIndicator(value: ratio)),
        const SizedBox(width: 8),
        SizedBox(width: 30, child: Text('${entry.value}', textAlign: TextAlign.end)),
      ]),
    );
  }

  Widget _summaryCard(String title, String value, IconData icon, Color color, String note) {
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
                value,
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
              ButtonSegment(value: 'year', label: Text('Tahunan')),
            ],
            selected: {_period},
            onSelectionChanged: (selection) {
              setState(() => _period = selection.first);
              _load();
            },
          ),
          const SizedBox(height: 8),
          Text(_periodLabel, style: TextStyle(color: Colors.grey.shade700)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(onPressed: _exporting ? null : _exportPdf, icon: const Icon(Icons.picture_as_pdf), label: const Text('Ekspor PDF')),
            OutlinedButton.icon(onPressed: _exporting ? null : _exportExcel, icon: const Icon(Icons.table_view), label: const Text('Ekspor Excel')),
            if (_exporting) const Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          ]),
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
                _summaryCard('Omzet', _rupiah.format(_totalSales), Icons.payments_outlined, Colors.teal, 'Total penjualan'),
                _summaryCard('Modal terjual', _hasUnknownCost ? 'Belum lengkap' : _rupiah.format(_totalCost), Icons.account_balance_wallet_outlined, Colors.indigo, 'Modal barang terjual'),
                _summaryCard('Laba kotor', _hasUnknownCost ? 'Belum lengkap' : _rupiah.format(_grossProfit), Icons.trending_up, Colors.green, 'Sebelum biaya operasional'),
                _summaryCard('Retur / refund', _rupiah.format(_totalReturns), Icons.assignment_return, Colors.deepOrange, 'Pengembalian dana penjualan'),
                _summaryCard('Biaya operasional', _rupiah.format(_totalExpenses), Icons.money_off, Colors.orange, 'Tidak termasuk pembelian stok'),
                _summaryCard('Laba bersih', _hasUnknownCost ? 'Belum lengkap' : _rupiah.format(_netProfit), Icons.account_balance, Colors.teal, 'Laba kotor dikurangi biaya'),
                _summaryCard('Margin bersih', _hasUnknownCost ? 'Belum lengkap' : '${_netMargin.toStringAsFixed(1)}%', Icons.percent, Colors.purple, 'Laba bersih dibanding omzet'),
                _summaryCard('Saldo awal dana', _rupiah.format(_fundsOpening), Icons.account_balance_wallet_outlined, Colors.blueGrey, 'Akumulasi sebelum periode'),
                _summaryCard('Dana masuk', _rupiah.format(_fundsIn), Icons.south_west, Colors.green, 'Penjualan dan penerimaan lain'),
                _summaryCard('Dana keluar', _rupiah.format(_fundsOut), Icons.north_east, Colors.deepOrange, 'Pembelian, biaya, dan pengeluaran'),
                _summaryCard('Saldo akhir dana', _rupiah.format(_fundsClosing), Icons.account_balance, Colors.blue, 'Saldo awal + masuk - keluar'),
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
            const SizedBox(height: 12),
            const Text('Penjualan berdasarkan pembayaran', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_paymentTotals.isEmpty)
              const Padding(padding: EdgeInsets.all(8), child: Text('Belum ada transaksi pada periode ini.'))
            else
              ..._paymentTotals.entries.map((entry) => ListTile(
                dense: true,
                title: Text(_paymentLabel(entry.key)),
                trailing: Text(_rupiah.format(entry.value), style: const TextStyle(fontWeight: FontWeight.w600)),
              )),
            const SizedBox(height: 12),
            const Text('Penerimaan piutang berdasarkan pembayaran', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_receivablePaymentTotals.isEmpty)
              const Padding(padding: EdgeInsets.all(8), child: Text('Belum ada penerimaan piutang pada periode ini.'))
            else
              ..._receivablePaymentTotals.entries.map((entry) => ListTile(
                dense: true,
                title: Text(_paymentLabel(entry.key)),
                trailing: Text(_rupiah.format(entry.value), style: const TextStyle(fontWeight: FontWeight.w600)),
              )),
            const Text('Pembayaran pemasok berdasarkan metode', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_supplierPaymentTotals.isEmpty)
              const Padding(padding: EdgeInsets.all(8), child: Text('Belum ada pembayaran pemasok pada periode ini.'))
            else
              ..._supplierPaymentTotals.entries.map((entry) => ListTile(
                dense: true,
                title: Text(_paymentLabel(entry.key)),
                trailing: Text(_rupiah.format(entry.value), style: const TextStyle(fontWeight: FontWeight.w600)),
              )),
            const Text('Pergerakan produk', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_fastMoving.isEmpty)
              const Padding(padding: EdgeInsets.all(8), child: Text('Belum ada data pergerakan barang.'))
            else ...[
              const Text('Terlaris / cepat bergerak', style: TextStyle(fontWeight: FontWeight.w600)),
              ..._fastMoving.map((entry) => _movementBar(entry, _fastMoving.first.value)),
              const SizedBox(height: 6),
              const Text('Paling lambat bergerak', style: TextStyle(fontWeight: FontWeight.w600)),
              ..._slowMoving.map((entry) => _movementBar(entry, _fastMoving.first.value)),
            ],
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
                (t) => Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  elevation: 0,
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                    title: Text(t.invoiceCode, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      t.status == 'completed'
                          ? _dateFmt.format(t.createdAt)
                          : '${_dateFmt.format(t.createdAt)} • DIBATALKAN',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_rupiah.format(t.totalAmount), style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (t.status == 'completed')
                          PopupMenuButton<String>(
                            tooltip: 'Aksi transaksi',
                            onSelected: (value) {
                              if (value == 'cancel') _cancelTransaction(t);
                              if (value == 'return') _returnItems(t);
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(value: 'return', child: Text('Retur barang')),
                              PopupMenuItem(value: 'cancel', child: Text('Batalkan transaksi')),
                            ],
                          ),
                      ],
                    ),
                    children: [
                      const Divider(height: 1),
                      ...(_itemsByTransaction[t.id] ?? []).map((item) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.productName, style: const TextStyle(fontWeight: FontWeight.w500)),
                                  Text('${item.qty} x ${_rupiah.format(item.unitPrice)}',
                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                                ],
                              ),
                            ),
                            Text(_rupiah.format(item.subtotal), style: const TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                      )),
                      ...(_returnsByTransaction[t.id] ?? []).map((returnRecord) => Container(
                        width: double.infinity,
                        margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.08),
                          border: painting.Border.all(color: Colors.orange.withValues(alpha: 0.35)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('RETUR', style: TextStyle(fontWeight: FontWeight.bold)),
                                Text(_rupiah.format(returnRecord.refundAmount), style: const TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                            Text(_dateFmt.format(returnRecord.createdAt), style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                            if (returnRecord.reason.trim().isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text('Alasan: ${returnRecord.reason}'),
                              ),
                            ...(_returnItemsByReturn[returnRecord.id] ?? []).map((returnItem) => Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(child: Text('${returnItem.productName} × ${returnItem.qty}')),
                                  Text(_rupiah.format(returnItem.unitPrice * returnItem.qty)),
                                ],
                              ),
                            )),
                          ],
                        ),
                      )),
                      if (t.discountAmount > 0)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Diskon'),
                              Text('-${_rupiah.format(t.discountAmount)}'),
                            ],
                          ),
                        ),
                      if (t.status == 'completed')
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                          child: Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                            OutlinedButton.icon(
                              onPressed: () => _shareReceipt(t),
                              icon: const Icon(Icons.share),
                              label: const Text('Bagikan PDF'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _reprintReceipt(t),
                              icon: const Icon(Icons.print),
                              label: const Text('Cetak ulang'),
                            ),
                          ]),
                        ),
                      if ((_itemsByTransaction[t.id] ?? []).isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('Rincian barang tidak tersedia untuk transaksi ini.'),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
