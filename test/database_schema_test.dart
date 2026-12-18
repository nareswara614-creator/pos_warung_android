import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';

import 'package:pos_warung_android/db/app_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('schema v9 creates accounting, printer, sales return and sync identity columns', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final productId = await db.into(db.products).insert(
      ProductsCompanion.insert(name: 'Air Mineral', stock: const Value(4), costPrice: const Value(2000)),
    );
    final supplierId = await db.into(db.suppliers).insert(
      SuppliersCompanion.insert(name: 'Pemasok Utama', requestId: const Value('supplier-test')),
    );
    final purchaseId = await db.into(db.purchases).insert(
      PurchasesCompanion.insert(supplierId: Value(supplierId), totalAmount: const Value(10000)),
    );
    await db.into(db.purchaseItems).insert(PurchaseItemsCompanion.insert(
      purchaseId: purchaseId, productId: productId, productName: 'Air Mineral',
      qty: 5, unitCost: 2000, subtotal: 10000,
    ));
    await db.into(db.expenses).insert(ExpensesCompanion.insert(category: 'Listrik', amount: 50000, requestId: const Value('expense-test')));
    final customerId = await db.into(db.customers).insert(
      CustomersCompanion.insert(name: 'Pelanggan', requestId: const Value('customer-test')),
    );
    await db.into(db.receivables).insert(ReceivablesCompanion.insert(
      customerId: Value(customerId), invoiceCode: 'PIUTANG-TEST', originalAmount: 25000,
      requestId: const Value('receivable-test'),
    ));
    await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
      productId: productId, productName: 'Air Mineral', qtyDelta: 1, stockBefore: 4,
      stockAfter: 5, reason: 'Tes', requestId: const Value('stock-test'),
    ));
    await db.into(db.storeProfiles).insert(StoreProfilesCompanion.insert(
      storeId: 'store_01',
      storeName: const Value('Warung POS'),
    ));
    // A remote cashier may already have a local profile for this store ID.
    // Update by the unique store_id instead of using the default primary-key
    // conflict target, which would violate store_profiles.store_id.
    await db.transaction(() async {
      final existingProfile = await (db.select(db.storeProfiles)
            ..where((row) => row.storeId.equals('store_01')))
          .getSingleOrNull();
      if (existingProfile == null) {
        await db.into(db.storeProfiles).insert(StoreProfilesCompanion.insert(
          storeId: 'store_01',
          storeName: const Value('Warung POS Remote'),
        ));
      } else {
        await (db.update(db.storeProfiles)
              ..where((row) => row.id.equals(existingProfile.id)))
            .write(const StoreProfilesCompanion(
          storeName: Value('Warung POS Remote'),
        ));
      }
    });
    final savedProfile = await db.select(db.storeProfiles).getSingle();
    expect(savedProfile.storeId, 'store_01');
    expect(savedProfile.storeName, 'Warung POS Remote');
    expect(await db.select(db.storeProfiles).get(), hasLength(1));
    await db.into(db.printerSettings).insert(PrinterSettingsCompanion.insert(deviceId: 'main'));
    final transactionId = await db.into(db.transactions).insert(
      TransactionsCompanion.insert(invoiceCode: 'INV-TEST'),
    );
    final itemId = await db.into(db.transactionItems).insert(TransactionItemsCompanion.insert(
      transactionId: transactionId, productId: productId, productName: 'Air Mineral',
      qty: const Value(2), unitPrice: const Value(3000), subtotal: const Value(6000),
    ));
    final returnId = await db.into(db.salesReturns).insert(SalesReturnsCompanion.insert(
      transactionId: transactionId, refundAmount: 3000, reason: 'Barang rusak',
    ));
    await db.into(db.salesReturnItems).insert(SalesReturnItemsCompanion.insert(
      returnId: returnId, transactionItemId: itemId, productId: productId,
      productName: 'Air Mineral', qty: 1, unitPrice: 3000, unitCost: 2000, subtotal: 3000,
    ));

    expect(await db.select(db.purchases).get(), hasLength(1));
    expect(await db.select(db.expenses).get(), hasLength(1));
    expect(await db.select(db.salesReturns).get(), hasLength(1));
    expect(await db.select(db.printerSettings).get(), hasLength(1));
    expect((await db.select(db.suppliers).getSingle()).requestId, 'supplier-test');
    expect((await db.select(db.expenses).getSingle()).requestId, 'expense-test');
    expect((await db.select(db.customers).getSingle()).requestId, 'customer-test');
    expect((await db.select(db.receivables).getSingle()).requestId, 'receivable-test');
    expect((await db.select(db.stockMovements).getSingle()).requestId, 'stock-test');
  });
}
