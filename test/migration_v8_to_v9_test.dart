import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_warung_android/db/app_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('schema v8 to v9 migration preserves existing finance and stock records', () async {
    final directory = await Directory.systemTemp.createTemp('pos-warung-migration-');
    final file = File('${directory.path}/migration.sqlite');

    final oldDb = AppDatabase(NativeDatabase(file));
    final productId = await oldDb.into(oldDb.products).insert(
      ProductsCompanion.insert(name: 'Barang lama', stock: const Value(7)),
    );
    final supplierId = await oldDb.into(oldDb.suppliers).insert(
      SuppliersCompanion.insert(name: 'Pemasok lama'),
    );
    await oldDb.into(oldDb.expenses).insert(
      ExpensesCompanion.insert(category: 'Listrik', amount: 45000),
    );
    final customerId = await oldDb.into(oldDb.customers).insert(
      CustomersCompanion.insert(name: 'Pelanggan lama'),
    );
    await oldDb.into(oldDb.receivables).insert(
      ReceivablesCompanion.insert(
        customerId: Value(customerId),
        invoiceCode: 'PIUTANG-LAMA',
        originalAmount: 90000,
      ),
    );
    await oldDb.into(oldDb.stockMovements).insert(
      StockMovementsCompanion.insert(
        productId: productId,
        productName: 'Barang lama',
        qtyDelta: -1,
        stockBefore: 8,
        stockAfter: 7,
        reason: 'Penjualan lama',
      ),
    );

    // Recreate the v8 shape from a fresh database, then mark it as v8.
    for (final index in [
      'stock_movements_request_id_unique',
      'suppliers_request_id_unique',
      'expenses_request_id_unique',
      'customers_request_id_unique',
      'receivables_request_id_unique',
    ]) {
      await oldDb.customStatement('DROP INDEX IF EXISTS $index');
    }
    for (final table in [
      'stock_movements',
      'suppliers',
      'expenses',
      'customers',
      'receivables',
    ]) {
      await oldDb.customStatement('ALTER TABLE $table DROP COLUMN request_id');
    }
    await oldDb.customStatement('PRAGMA user_version = 8');
    await oldDb.close();

    final migratedDb = AppDatabase(NativeDatabase(file));
    addTearDown(() async {
      await migratedDb.close();
      await directory.delete(recursive: true);
    });

    expect((await migratedDb.select(migratedDb.products).getSingle()).stock, 7);
    expect((await migratedDb.select(migratedDb.suppliers).getSingle()).name, 'Pemasok lama');
    expect((await migratedDb.select(migratedDb.expenses).getSingle()).amount, 45000);
    expect((await migratedDb.select(migratedDb.customers).getSingle()).name, 'Pelanggan lama');
    expect((await migratedDb.select(migratedDb.receivables).getSingle()).originalAmount, 90000);
    expect((await migratedDb.select(migratedDb.stockMovements).getSingle()).reason, 'Penjualan lama');

    await migratedDb.into(migratedDb.suppliers).insert(
      SuppliersCompanion.insert(name: 'Pemasok baru', requestId: const Value('supplier-v9')),
    );
    expect(
      (await (migratedDb.select(migratedDb.suppliers)
            ..where((row) => row.requestId.equals('supplier-v9')))
          .getSingle()).name,
      'Pemasok baru',
    );
  });
}
