import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';

import '../../db/app_database.dart';

class FinanceScreen extends StatefulWidget {
  final AppDatabase db;
  final String storeId;

  const FinanceScreen({super.key, required this.db, required this.storeId});

  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  final _money = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  bool _loading = true;
  List<Supplier> _suppliers = [];
  List<Product> _products = [];
  List<Purchase> _purchases = [];
  List<Expense> _expenses = [];
  List<SupplierPayment> _supplierPayments = [];
  List<ReceivablePayment> _receivablePayments = [];
  List<Receivable> _receivables = [];
  List<Customer> _customers = [];
  List<CashMovement> _cash = [];
  List<StockMovement> _stockMovements = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final suppliers = await (widget.db.select(widget.db.suppliers)
          ..where((s) => s.storeId.equals(widget.storeId))
          ..orderBy([(s) => OrderingTerm.asc(s.name)])).get();
    final products = await (widget.db.select(widget.db.products)
          ..where((p) => p.storeId.equals(widget.storeId))
          ..orderBy([(p) => OrderingTerm.asc(p.name)])).get();
    final purchases = await (widget.db.select(widget.db.purchases)
          ..where((p) => p.storeId.equals(widget.storeId))
          ..orderBy([(p) => OrderingTerm.desc(p.createdAt)])).get();
    final expenses = await (widget.db.select(widget.db.expenses)
          ..where((e) => e.storeId.equals(widget.storeId))
          ..orderBy([(e) => OrderingTerm.desc(e.createdAt)])).get();
    final customers = await (widget.db.select(widget.db.customers)
          ..where((c) => c.storeId.equals(widget.storeId))
          ..orderBy([(c) => OrderingTerm.asc(c.name)])).get();
    final receivables = await (widget.db.select(widget.db.receivables)
          ..where((r) => r.storeId.equals(widget.storeId))
          ..orderBy([(r) => OrderingTerm.desc(r.createdAt)])).get();
    final supplierPayments = await (widget.db.select(widget.db.supplierPayments)
          ..where((p) => p.storeId.equals(widget.storeId))
          ..orderBy([(p) => OrderingTerm.desc(p.createdAt)])
          ..limit(30)).get();
    final receivablePayments = await (widget.db.select(widget.db.receivablePayments)
          ..where((p) => p.storeId.equals(widget.storeId))
          ..orderBy([(p) => OrderingTerm.desc(p.createdAt)])
          ..limit(30)).get();
    final stockMovements = await (widget.db.select(widget.db.stockMovements)
          ..where((m) => m.storeId.equals(widget.storeId))
          ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
          ..limit(40)).get();
    final cash = await (widget.db.select(widget.db.cashMovements)
          ..where((m) => m.storeId.equals(widget.storeId))
          ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])).get();
    if (!mounted) return;
    setState(() {
      _suppliers = suppliers;
      _products = products;
      _purchases = purchases;
      _expenses = expenses;
      _supplierPayments = supplierPayments;
      _receivablePayments = receivablePayments;
      _receivables = receivables;
      _customers = customers;
      _cash = cash;
      _stockMovements = stockMovements;
      _loading = false;
    });
  }

  String _newRequestId(String prefix) {
    final random = Random.secure();
    final suffix = List<int>.generate(8, (_) => random.nextInt(256))
        .map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '$prefix-${DateTime.now().microsecondsSinceEpoch}-$suffix';
  }

  Future<void> _addSupplier() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Tambah pemasok'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Nama pemasok')),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Nomor telepon (opsional)')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan'))],
    ));
    if (ok != true || name.text.trim().isEmpty) return;
    await widget.db.into(widget.db.suppliers).insert(SuppliersCompanion.insert(
      requestId: Value(_newRequestId('supplier')), storeId: Value(widget.storeId), name: name.text.trim(),
      phone: Value(phone.text.trim().isEmpty ? null : phone.text.trim()),
    ));
    await _load();
  }

  Future<void> _addExpense() async {
    final category = TextEditingController();
    final amount = TextEditingController();
    final notes = TextEditingController();
    String? evidencePath;
    DateTime expenseDate = DateTime.now();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: const Text('Catat biaya operasional'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: category, decoration: const InputDecoration(labelText: 'Kategori', hintText: 'Listrik, sewa, transportasi...')),
        TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah rupiah')),
        TextField(controller: notes, decoration: const InputDecoration(labelText: 'Catatan (opsional)')),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.calendar_today),
          title: const Text('Tanggal biaya'),
          subtitle: Text(DateFormat('dd/MM/yyyy').format(expenseDate)),
          trailing: const Icon(Icons.edit_calendar),
          onTap: () async {
            final pickedDate = await showDatePicker(
              context: ctx,
              initialDate: expenseDate,
              firstDate: DateTime(2000),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (pickedDate != null) {
              setDialog(() => expenseDate = DateTime(
                pickedDate.year, pickedDate.month, pickedDate.day,
              ));
            }
          },
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            final picked = await FilePicker.platform.pickFiles(type: FileType.image, withData: false);
            final sourcePath = picked?.files.single.path;
            if (sourcePath == null) return;
            final appDir = await getApplicationDocumentsDirectory();
            final evidenceDir = Directory(p.join(appDir.path, 'expense_evidence'));
            await evidenceDir.create(recursive: true);
            final extension = p.extension(sourcePath);
            final destination = File(p.join(evidenceDir.path, 'expense_${DateTime.now().microsecondsSinceEpoch}$extension'));
            await File(sourcePath).copy(destination.path);
            setDialog(() => evidencePath = destination.path);
          },
          icon: const Icon(Icons.attach_file),
          label: Text(evidencePath == null ? 'Lampirkan foto bukti (opsional)' : 'Bukti: ${p.basename(evidencePath!)}'),
        ),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan biaya')),
      ],
    )));
    final value = int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (ok != true || category.text.trim().isEmpty || value == null || value <= 0) return;
    await widget.db.transaction(() async {
      final id = await widget.db.into(widget.db.expenses).insert(ExpensesCompanion.insert(
        requestId: Value(_newRequestId('expense')), storeId: Value(widget.storeId), category: category.text.trim(), amount: value,
        notes: Value(notes.text.trim().isEmpty ? null : notes.text.trim()),
        evidencePath: Value(evidencePath),
        createdAt: Value(expenseDate),
      ));
      await widget.db.into(widget.db.cashMovements).insert(CashMovementsCompanion.insert(
        storeId: Value(widget.storeId), movementType: 'out', category: 'Biaya operasional: ${category.text.trim()}',
        requestId: Value(_newRequestId('cash-expense')), amount: value, referenceType: const Value('expense'), referenceId: Value(id),
        createdAt: Value(expenseDate),
      ));
    });
    await _load();
  }

  Future<void> _addPurchase() async {
    if (_products.isEmpty) {
      _message('Tambahkan barang terlebih dahulu di menu Barang.');
      return;
    }
    final suppliers = _suppliers;
    Product selected = _products.first;
    Supplier? supplier = suppliers.isEmpty ? null : suppliers.first;
    final qty = TextEditingController(text: '1');
    final cost = TextEditingController(text: selected.costPrice.toString());
    final paid = TextEditingController();
    final invoice = TextEditingController();
    final notes = TextEditingController();
    String paymentType = 'cash';
    String purchasePaymentMethod = 'cash';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: const Text('Catat pembelian stok'),
      content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<Product>(value: selected, isExpanded: true, decoration: const InputDecoration(labelText: 'Barang'),
          items: _products.map((p) => DropdownMenuItem(value: p, child: Text(p.name, overflow: TextOverflow.ellipsis))).toList(),
          onChanged: (p) { if (p != null) setDialog(() { selected = p; cost.text = p.costPrice.toString(); }); }),
        if (suppliers.isNotEmpty) DropdownButtonFormField<Supplier>(value: supplier, isExpanded: true, decoration: const InputDecoration(labelText: 'Pemasok'),
          items: suppliers.map((s) => DropdownMenuItem(value: s, child: Text(s.name))).toList(), onChanged: (s) => setDialog(() => supplier = s)),
        TextField(controller: qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah masuk')),
        TextField(controller: cost, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga modal per unit')),
        TextField(controller: invoice, decoration: const InputDecoration(labelText: 'Nomor faktur (opsional)')),
        DropdownButtonFormField<String>(value: paymentType, decoration: const InputDecoration(labelText: 'Jenis pembelian'),
          items: const [DropdownMenuItem(value: 'cash', child: Text('Tunai')), DropdownMenuItem(value: 'credit', child: Text('Kredit / tempo'))],
          onChanged: (v) => setDialog(() { paymentType = v ?? 'cash'; if (paymentType == 'cash') paid.text = ''; }) ),
        DropdownButtonFormField<String>(value: purchasePaymentMethod, decoration: const InputDecoration(labelText: 'Metode pembayaran'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Tunai')),
            DropdownMenuItem(value: 'transfer', child: Text('Transfer')),
            DropdownMenuItem(value: 'qris', child: Text('QRIS')),
            DropdownMenuItem(value: 'debit', child: Text('Debit')),
            DropdownMenuItem(value: 'other', child: Text('Lainnya')),
          ],
          onChanged: (v) => setDialog(() => purchasePaymentMethod = v ?? 'cash')),
        TextField(controller: paid, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Dibayar sekarang (kosong = 0)')),
        TextField(controller: notes, decoration: const InputDecoration(labelText: 'Catatan')),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan pembelian'))],
    )));
    final q = int.tryParse(qty.text);
    final unitCost = int.tryParse(cost.text.replaceAll(RegExp(r'[^0-9]'), ''));
    final totalPreview = (int.tryParse(qty.text) ?? 0) * (int.tryParse(cost.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0);
    final paidAmount = paymentType == 'cash' && paid.text.trim().isEmpty ? totalPreview : (int.tryParse(paid.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0);
    if (ok != true) return;
    if (q == null || q <= 0 || unitCost == null || unitCost <= 0) { _message('Jumlah dan harga modal harus lebih dari nol.'); return; }
    final total = q * unitCost;
    if (paidAmount < 0 || paidAmount > total || (paymentType == 'cash' && paidAmount != total)) {
      _message('Nominal pembayaran tidak sesuai total pembelian.'); return;
    }
    await widget.db.transaction(() async {
      final purchaseRequestId = _newRequestId('purchase');
      final purchaseId = await widget.db.into(widget.db.purchases).insert(PurchasesCompanion.insert(
        requestId: Value(purchaseRequestId), storeId: Value(widget.storeId), supplierId: Value(supplier?.id), invoiceNumber: Value(invoice.text.trim().isEmpty ? null : invoice.text.trim()),
        paymentType: Value(paymentType), totalAmount: Value(total), paidAmount: Value(paidAmount),
        dueDate: Value(paymentType == 'credit' ? DateTime.now().add(const Duration(days: 30)) : null),
        notes: Value(notes.text.trim().isEmpty ? null : notes.text.trim()),
      ));
      await widget.db.into(widget.db.purchaseItems).insert(PurchaseItemsCompanion.insert(
        purchaseId: purchaseId, productId: selected.id, productName: selected.name, qty: q,
        unitCost: unitCost, subtotal: total,
      ));
      final nextStock = selected.stock + q;
      final previousStockValue = selected.stock * selected.costPrice;
      final incomingStockValue = q * unitCost;
      final weightedAverageCost = nextStock > 0
          ? ((previousStockValue + incomingStockValue) / nextStock).round()
          : unitCost;
      await (widget.db.update(widget.db.products)..where((p) => p.id.equals(selected.id))).write(ProductsCompanion(
        stock: Value(nextStock), costPrice: Value(weightedAverageCost), updatedAt: Value(DateTime.now()),
      ));
      await widget.db.into(widget.db.stockMovements).insert(StockMovementsCompanion.insert(
        requestId: Value(_newRequestId('stock-purchase')), storeId: Value(widget.storeId), productId: selected.id, productName: selected.name, qtyDelta: q,
        stockBefore: selected.stock, stockAfter: nextStock, reason: 'Pembelian stok ${invoice.text.trim()}',
      ));
      if (paidAmount > 0) {
        await widget.db.into(widget.db.supplierPayments).insert(SupplierPaymentsCompanion.insert(
          requestId: Value(_newRequestId('supplier-payment')), storeId: Value(widget.storeId), supplierId: Value(supplier?.id), purchaseId: Value(purchaseId),
          amount: paidAmount, paymentMethod: Value(purchasePaymentMethod), notes: const Value('Pembayaran saat pembelian'),
        ));
        await widget.db.into(widget.db.cashMovements).insert(CashMovementsCompanion.insert(
          storeId: Value(widget.storeId), movementType: 'out', category: 'Pembayaran pembelian stok - $purchasePaymentMethod',
          requestId: Value(_newRequestId('cash-purchase')), amount: paidAmount, referenceType: const Value('purchase'), referenceId: Value(purchaseId),
        ));
      }
    });
    await _load();
  }

  Future<void> _paySupplier(Purchase purchase) async {
    final balance = purchase.totalAmount - purchase.paidAmount;
    if (balance <= 0) return;
    final amount = TextEditingController(text: balance.toString());
    String paymentMethod = 'cash';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: const Text('Bayar utang pemasok'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah pembayaran')),
        DropdownButtonFormField<String>(value: paymentMethod, decoration: const InputDecoration(labelText: 'Metode pembayaran'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Tunai')),
            DropdownMenuItem(value: 'transfer', child: Text('Transfer')),
            DropdownMenuItem(value: 'qris', child: Text('QRIS')),
            DropdownMenuItem(value: 'debit', child: Text('Debit')),
            DropdownMenuItem(value: 'other', child: Text('Lainnya')),
          ],
          onChanged: (v) => setDialog(() => paymentMethod = v ?? 'cash')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Bayar'))],
    )));

    final value = int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (ok != true || value == null || value <= 0 || value > balance) { if (ok == true) _message('Pembayaran melebihi sisa utang.'); return; }
    try {
      await widget.db.transaction(() async {
        final current = await (widget.db.select(widget.db.purchases)
              ..where((p) => p.id.equals(purchase.id)))
            .getSingleOrNull();
        if (current == null || current.storeId != widget.storeId || value > current.totalAmount - current.paidAmount) {
          throw StateError('Sisa utang pemasok sudah berubah. Muat ulang data sebelum membayar.');
        }
        await (widget.db.update(widget.db.purchases)..where((p) => p.id.equals(current.id))).write(
          PurchasesCompanion(paidAmount: Value(current.paidAmount + value)));
        await widget.db.into(widget.db.supplierPayments).insert(SupplierPaymentsCompanion.insert(
          requestId: Value(_newRequestId('supplier-payment')), storeId: Value(widget.storeId), supplierId: Value(current.supplierId), purchaseId: Value(current.id),
          amount: value, paymentMethod: Value(paymentMethod),
        ));
        await widget.db.into(widget.db.cashMovements).insert(CashMovementsCompanion.insert(
          storeId: Value(widget.storeId), movementType: 'out', category: 'Pelunasan utang pemasok - $paymentMethod',
          requestId: Value(_newRequestId('cash-supplier')), amount: value, referenceType: const Value('purchase'), referenceId: Value(current.id),
        ));
      });
      await _load();
    } catch (error) {
      _message('Pembayaran pemasok tidak tersimpan: $error');
    }
  }

  Future<void> _adjustStock() async {
    if (_products.isEmpty) {
      _message('Belum ada barang untuk dilakukan stok opname.');
      return;
    }
    Product selected = _products.first;
    final actual = TextEditingController(text: selected.stock.toString());
    final reason = TextEditingController(text: 'Stok opname');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: const Text('Stok opname / penyesuaian'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<Product>(
          value: selected,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Barang'),
          items: _products.map((p) => DropdownMenuItem(value: p, child: Text(p.name, overflow: TextOverflow.ellipsis))).toList(),
          onChanged: (p) { if (p != null) setDialog(() { selected = p; actual.text = p.stock.toString(); }); },
        ),
        Text('Stok sistem saat ini: ${selected.stock}', style: const TextStyle(fontSize: 12)),
        TextField(controller: actual, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah fisik sebenarnya')),
        TextField(controller: reason, decoration: const InputDecoration(labelText: 'Alasan penyesuaian')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan opname')),
      ],
    )));
    final count = int.tryParse(actual.text);
    if (ok != true) return;
    if (count == null || count < 0 || reason.text.trim().isEmpty) {
      _message('Jumlah stok dan alasan harus diisi dengan benar.');
      return;
    }
    final delta = count - selected.stock;
    if (delta == 0) {
      _message('Stok sudah sesuai. Tidak ada perubahan.');
      return;
    }
    await widget.db.transaction(() async {
      await (widget.db.update(widget.db.products)..where((p) => p.id.equals(selected.id))).write(
        ProductsCompanion(stock: Value(count), updatedAt: Value(DateTime.now())),
      );
      await widget.db.into(widget.db.stockMovements).insert(StockMovementsCompanion.insert(
        requestId: Value(_newRequestId('stock-adjustment')), storeId: Value(widget.storeId), productId: selected.id, productName: selected.name,
        qtyDelta: delta, stockBefore: selected.stock, stockAfter: count,
        reason: 'Stok opname: ${reason.text.trim()}',
      ));
    });
    await _load();
    _message('Stok ${selected.name} diperbarui menjadi $count.');
  }

  Future<void> _addCashMovement() async {
    String type = 'capital';
    final amount = TextEditingController();
    final notes = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: const Text('Catat pergerakan kas'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
          value: type,
          decoration: const InputDecoration(labelText: 'Jenis'),
          items: const [
            DropdownMenuItem(value: 'opening', child: Text('Saldo kas awal')),
            DropdownMenuItem(value: 'capital', child: Text('Modal masuk')),
            DropdownMenuItem(value: 'withdrawal', child: Text('Penarikan pemilik')),
          ],
          onChanged: (v) => setDialog(() => type = v ?? 'capital'),
        ),
        TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah rupiah')),
        TextField(controller: notes, decoration: const InputDecoration(labelText: 'Catatan')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan'))],
    )));
    final value = int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (ok != true || value == null || value <= 0) return;
    final incoming = type != 'withdrawal';
    final label = type == 'opening' ? 'Saldo kas awal' : type == 'capital' ? 'Modal masuk' : 'Penarikan pemilik';
    await widget.db.into(widget.db.cashMovements).insert(CashMovementsCompanion.insert(
      requestId: Value(_newRequestId('cash-adjustment')),
      storeId: Value(widget.storeId),
      movementType: incoming ? 'in' : 'out',
      category: label,
      amount: value,
      notes: Value(notes.text.trim().isEmpty ? null : notes.text.trim()),
    ));
    await _load();
  }

  Future<void> _addReceivable() async {
    final customer = TextEditingController();
    final invoice = TextEditingController();
    final amount = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Catat piutang pelanggan'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: customer, decoration: const InputDecoration(labelText: 'Nama pelanggan')),
        TextField(controller: invoice, decoration: const InputDecoration(labelText: 'Nomor nota')),
        TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah piutang')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan piutang'))],
    ));
    final value = int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (ok != true || customer.text.trim().isEmpty || value == null || value <= 0) return;
    await widget.db.transaction(() async {
      final customerId = await widget.db.into(widget.db.customers).insert(CustomersCompanion.insert(
        requestId: Value(_newRequestId('customer')), storeId: Value(widget.storeId), name: customer.text.trim(),
      ));
      await widget.db.into(widget.db.receivables).insert(ReceivablesCompanion.insert(
        requestId: Value(_newRequestId('receivable')), storeId: Value(widget.storeId), customerId: Value(customerId),
        invoiceCode: invoice.text.trim().isEmpty ? 'PIUTANG-${DateTime.now().millisecondsSinceEpoch}' : invoice.text.trim(),
        originalAmount: value,
        dueDate: Value(DateTime.now().add(const Duration(days: 30))),
      ));
    });
    await _load();
  }

  Future<void> _payReceivable(Receivable receivable) async {
    final balance = max(0, receivable.originalAmount - receivable.paidAmount);
    if (balance <= 0) return;
    final amount = TextEditingController(text: balance.toString());
    String paymentMethod = 'cash';
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: const Text('Terima pembayaran piutang'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Jumlah diterima')),
        DropdownButtonFormField<String>(value: paymentMethod, decoration: const InputDecoration(labelText: 'Metode pembayaran'),
          items: const [
            DropdownMenuItem(value: 'cash', child: Text('Tunai')),
            DropdownMenuItem(value: 'transfer', child: Text('Transfer')),
            DropdownMenuItem(value: 'qris', child: Text('QRIS')),
            DropdownMenuItem(value: 'debit', child: Text('Debit')),
            DropdownMenuItem(value: 'other', child: Text('Lainnya')),
          ],
          onChanged: (v) => setDialog(() => paymentMethod = v ?? 'cash')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan'))],
    )));

    final value = int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    if (ok != true || value == null || value <= 0 || value > balance) { if (ok == true) _message('Jumlah melebihi sisa piutang.'); return; }
    try {
      await widget.db.transaction(() async {
        final current = await (widget.db.select(widget.db.receivables)
              ..where((r) => r.id.equals(receivable.id)))
            .getSingleOrNull();
        if (current == null || current.storeId != widget.storeId || current.status == 'cancelled' || value > max(0, current.originalAmount - current.paidAmount)) {
          throw StateError('Sisa piutang sudah berubah. Muat ulang data sebelum menerima pembayaran.');
        }
        final paid = current.paidAmount + value;
        await (widget.db.update(widget.db.receivables)..where((r) => r.id.equals(current.id))).write(
          ReceivablesCompanion(paidAmount: Value(paid), status: Value(paid >= current.originalAmount ? 'paid' : 'partial')));
        await widget.db.into(widget.db.receivablePayments).insert(ReceivablePaymentsCompanion.insert(
          requestId: Value(_newRequestId('receivable-payment')), storeId: Value(widget.storeId), receivableId: current.id, amount: value, paymentMethod: Value(paymentMethod),
        ));
        await widget.db.into(widget.db.cashMovements).insert(CashMovementsCompanion.insert(
          storeId: Value(widget.storeId), movementType: 'in', category: 'Penerimaan piutang pelanggan - $paymentMethod',
          requestId: Value(_newRequestId('cash-receivable')), amount: value, referenceType: const Value('receivable'), referenceId: Value(current.id),
        ));
      });
      await _load();
    } catch (error) {
      _message('Penerimaan piutang tidak tersimpan: $error');
    }
  }

  String? _customerName(int? id) {
    for (final customer in _customers) {
      if (customer.id == id) return customer.name;
    }
    return null;
  }

  String? _supplierName(int? id) {
    for (final supplier in _suppliers) {
      if (supplier.id == id) return supplier.name;
    }
    return null;
  }

  void _message(String value) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  @override
  Widget build(BuildContext context) {
    final paidIn = _cash.where((m) => m.movementType == 'in').fold<int>(0, (s, m) => s + m.amount);
    final paidOut = _cash.where((m) => m.movementType == 'out').fold<int>(0, (s, m) => s + m.amount);
    final receivableBalance = _receivables.fold<int>(0, (s, r) => s + max(0, r.originalAmount - r.paidAmount));
    final payableBalance = _purchases.fold<int>(0, (s, p) => s + p.totalAmount - p.paidAmount);
    final inventoryValue = _products.fold<int>(0, (sum, p) => sum + p.stock * p.costPrice);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        const Text('Keuangan & Pembelian', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        if (_loading) const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator()))
        else ...[
          GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2,
            childAspectRatio: 1.55, crossAxisSpacing: 8, mainAxisSpacing: 8, children: [
              _metric('Kas masuk tercatat', _money.format(paidIn), Icons.south_west, Colors.green),
              _metric('Kas keluar tercatat', _money.format(paidOut), Icons.north_east, Colors.orange),
              _metric('Sisa piutang', _money.format(receivableBalance), Icons.people_alt_outlined, Colors.blue),
              _metric('Sisa utang pemasok', _money.format(payableBalance), Icons.store_outlined, Colors.deepOrange),
              _metric('Saldo kas bersih', _money.format(paidIn - paidOut), Icons.account_balance, Colors.teal),
              _metric('Nilai modal stok', _money.format(inventoryValue), Icons.inventory_2, Colors.indigo),
            ]),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: _addPurchase, icon: const Icon(Icons.add_shopping_cart), label: const Text('Pembelian stok')),
            OutlinedButton.icon(onPressed: _addSupplier, icon: const Icon(Icons.store), label: const Text('Pemasok')),
            OutlinedButton.icon(onPressed: _addExpense, icon: const Icon(Icons.receipt_long), label: const Text('Biaya')),
            OutlinedButton.icon(onPressed: _addReceivable, icon: const Icon(Icons.person_add_alt), label: const Text('Piutang')),
            OutlinedButton.icon(onPressed: _addCashMovement, icon: const Icon(Icons.account_balance_wallet), label: const Text('Kas / Modal')),
            OutlinedButton.icon(onPressed: _adjustStock, icon: const Icon(Icons.fact_check), label: const Text('Stok opname')),
          ]),
          const SizedBox(height: 12),
          _section('Riwayat pembelian & utang'),
          if (_purchases.isEmpty) const ListTile(title: Text('Belum ada pembelian stok.'))
          else ..._purchases.map((p) {
            final supplier = _supplierName(p.supplierId);
            final balance = p.totalAmount - p.paidAmount;
            return Card(elevation: 0, child: ListTile(
              title: Text(supplier ?? 'Pemasok tidak dipilih'),
              subtitle: Text('${p.invoiceNumber ?? 'Pembelian'} • ${DateFormat('dd/MM/yy').format(p.createdAt)}${p.dueDate == null ? '' : ' • Tempo ${DateFormat('dd/MM/yy').format(p.dueDate!)}'} • Sisa ${_money.format(balance)}'),
              trailing: balance > 0 ? TextButton(onPressed: () => _paySupplier(p), child: const Text('Bayar')) : const Icon(Icons.check_circle, color: Colors.green),
              leading: const Icon(Icons.inventory_2_outlined),
            ));
          }),
          _section('Piutang pelanggan'),
          if (_receivables.isEmpty) const ListTile(title: Text('Belum ada piutang.'))
          else ..._receivables.map((r) {
            final balance = max(0, r.originalAmount - r.paidAmount);
            final customer = null;
            return Card(elevation: 0, child: ListTile(
              title: Text(_customerName(r.customerId) ?? r.invoiceCode),
              subtitle: Text('${r.invoiceCode} • Total ${_money.format(r.originalAmount)} • Sisa ${_money.format(balance)}${r.dueDate == null ? '' : ' • Jatuh tempo ${DateFormat('dd/MM/yy').format(r.dueDate!)}'}'),
              trailing: balance > 0 ? TextButton(onPressed: () => _payReceivable(r), child: const Text('Terima')) : const Icon(Icons.check_circle, color: Colors.green),
              leading: const Icon(Icons.account_balance_wallet_outlined),
            ));
          }),
          _section('Riwayat pembayaran pemasok'),
          if (_supplierPayments.isEmpty) const ListTile(title: Text('Belum ada pembayaran pemasok.'))
          else ..._supplierPayments.map((p) => ListTile(
            dense: true,
            title: Text('Pembayaran ${_money.format(p.amount)}'),
            subtitle: Text('${DateFormat('dd/MM/yy HH:mm').format(p.createdAt)} • ${p.paymentMethod.toUpperCase()}'),
            leading: const Icon(Icons.outbox, color: Colors.orange),
          )),
          _section('Riwayat penerimaan piutang'),
          if (_receivablePayments.isEmpty) const ListTile(title: Text('Belum ada penerimaan piutang.'))
          else ..._receivablePayments.map((p) => ListTile(
            dense: true,
            title: Text('Diterima ${_money.format(p.amount)}'),
            subtitle: Text('${DateFormat('dd/MM/yy HH:mm').format(p.createdAt)} • ${p.paymentMethod.toUpperCase()}'),
            leading: const Icon(Icons.move_to_inbox, color: Colors.green),
          )),
          _section('Biaya operasional'),
          if (_expenses.isEmpty) const ListTile(title: Text('Belum ada biaya operasional.'))
          else ..._expenses.take(30).map((e) => ListTile(
            dense: true, title: Text(e.category), subtitle: Text('${DateFormat('dd/MM/yy HH:mm').format(e.createdAt)}${e.evidencePath == null ? '' : ' • Ada bukti'}'),
            trailing: Text(_money.format(e.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
          )),
          _section('Pergerakan stok terbaru'),
          if (_stockMovements.isEmpty) const ListTile(title: Text('Belum ada pergerakan stok.'))
          else ..._stockMovements.take(20).map((m) => ListTile(
            dense: true, leading: Icon(m.qtyDelta >= 0 ? Icons.add_box_outlined : Icons.indeterminate_check_box_outlined),
            title: Text(m.productName), subtitle: Text('${m.reason} • ${DateFormat('dd/MM/yy HH:mm').format(m.createdAt)}'),
            trailing: Text('${m.qtyDelta > 0 ? '+' : ''}${m.qtyDelta}'),
          )),
          _section('Arus kas terbaru'),
          if (_cash.isEmpty) const ListTile(title: Text('Belum ada pergerakan kas tercatat.'))
          else ..._cash.take(30).map((m) => ListTile(
            dense: true, leading: Icon(m.movementType == 'in' ? Icons.arrow_downward : Icons.arrow_upward,
              color: m.movementType == 'in' ? Colors.green : Colors.red),
            title: Text(m.category), subtitle: Text(DateFormat('dd/MM/yy HH:mm').format(m.createdAt)),
            trailing: Text('${m.movementType == 'in' ? '+' : '-'}${_money.format(m.amount)}'),
          )),
        ],
      ]),
    );
  }

  Widget _metric(String title, String value, IconData icon, Color color) => Card(
    elevation: 0, child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color), const SizedBox(height: 6),
        Text(title, style: const TextStyle(fontSize: 11)),
        const SizedBox(height: 4),
        FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown,
          child: Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
      ],
    )),
  );

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 6),
    child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
  );
}
