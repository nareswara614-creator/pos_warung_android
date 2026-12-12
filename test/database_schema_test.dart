import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';

import 'package:pos_warung_android/db/app_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('schema v8 creates accounting, printer and sales return tables', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final productId = await db.into(db.products).insert(
      ProductsCompanion.insert(name: 'Air Mineral', stock: const Value(4), costPrice: const Value(2000)),
    );
    final supplierId = await db.into(db.suppliers).insert(
      SuppliersCompanion.insert(name: 'Pemasok Utama'),
    );
    final purchaseId = await db.into(db.purchases).insert(
      PurchasesCompanion.insert(supplierId: Value(supplierId), totalAmount: const Value(10000)),
    );
    await db.into(db.purchaseItems).insert(PurchaseItemsCompanion.insert(
      purchaseId: purchaseId, productId: productId, productName: 'Air Mineral',
      qty: 5, unitCost: 2000, subtotal: 10000,
    ));
    await db.into(db.expenses).insert(ExpensesCompanion.insert(category: 'Listrik', amount: 50000));
    await db.into(db.storeProfiles).insert(StoreProfilesCompanion.insert(storeId: 'store_01'));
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
  });
}
