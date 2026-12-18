import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_warung_android/db/app_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('schema v8 to v9 migration tolerates an already-present request id column', () async {
    final directory = await Directory.systemTemp.createTemp('pos-warung-migration-');
    final file = File('${directory.path}/migration.sqlite');

    final oldDb = AppDatabase(NativeDatabase(file));
    final productId = await oldDb.into(oldDb.products).insert(
      ProductsCompanion.insert(name: 'Barang lama', stock: const Value(7)),
    );
    final customerId = await oldDb.into(oldDb.customers).insert(
      CustomersCompanion.insert(name: 'Pelanggan lama'),
    );
    await oldDb.into(oldDb.suppliers).insert(
      SuppliersCompanion.insert(name: 'Pemasok lama'),
    );
    await oldDb.into(oldDb.expenses).insert(
      ExpensesCompanion.insert(category: 'Listrik', amount: 45000),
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

    // Recreate a partially upgraded v8 shape from a fresh database, then mark it as v8.
    // Keep stock_movements.request_id to simulate an interrupted migration where
    // the column exists but user_version was not advanced.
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
    await migratedDb.into(migratedDb.expenses).insert(
      ExpensesCompanion.insert(
        category: 'Internet',
        amount: 100000,
        requestId: const Value('expense-v9'),
      ),
    );
    await migratedDb.into(migratedDb.customers).insert(
      CustomersCompanion.insert(name: 'Pelanggan baru', requestId: const Value('customer-v9')),
    );
    await migratedDb.into(migratedDb.receivables).insert(
      ReceivablesCompanion.insert(
        invoiceCode: 'PIUTANG-BARU',
        originalAmount: 25000,
        requestId: const Value('receivable-v9'),
      ),
    );
    await migratedDb.into(migratedDb.stockMovements).insert(
      StockMovementsCompanion.insert(
        productId: productId,
        productName: 'Barang lama',
        qtyDelta: 2,
        stockBefore: 7,
        stockAfter: 9,
        reason: 'Penyesuaian v9',
        requestId: const Value('stock-v9'),
      ),
    );

    expect(
      (await (migratedDb.select(migratedDb.suppliers)
            ..where((row) => row.requestId.equals('supplier-v9')))
          .getSingle()).name,
      'Pemasok baru',
    );
    expect(
      (await (migratedDb.select(migratedDb.expenses)
            ..where((row) => row.requestId.equals('expense-v9')))
          .getSingle()).amount,
      100000,
    );
    expect(
      (await (migratedDb.select(migratedDb.customers)
            ..where((row) => row.requestId.equals('customer-v9')))
          .getSingle()).name,
      'Pelanggan baru',
    );
    expect(
      (await (migratedDb.select(migratedDb.receivables)
            ..where((row) => row.requestId.equals('receivable-v9')))
          .getSingle()).originalAmount,
      25000,
    );
    expect(
      (await (migratedDb.select(migratedDb.stockMovements)
            ..where((row) => row.requestId.equals('stock-v9')))
          .getSingle()).stockAfter,
      9,
    );
    // The v9 request-id indexes must reject duplicate non-null IDs while
    // continuing to allow multiple legacy rows whose request_id is NULL.
    await migratedDb.into(migratedDb.suppliers).insert(
      SuppliersCompanion.insert(name: 'Pemasok tanpa ID'),
    );
    await migratedDb.into(migratedDb.suppliers).insert(
      SuppliersCompanion.insert(name: 'Pemasok tanpa ID kedua'),
    );

    await expectLater(
      migratedDb.into(migratedDb.suppliers).insert(
        SuppliersCompanion.insert(
          name: 'Duplikat pemasok',
          requestId: const Value('supplier-v9'),
        ),
      ),
      throwsA(anything),
    );
    await expectLater(
      migratedDb.into(migratedDb.expenses).insert(
        ExpensesCompanion.insert(
          category: 'Duplikat',
          amount: 1,
          requestId: const Value('expense-v9'),
        ),
      ),
      throwsA(anything),
    );
    await expectLater(
      migratedDb.into(migratedDb.customers).insert(
        CustomersCompanion.insert(
          name: 'Duplikat pelanggan',
          requestId: const Value('customer-v9'),
        ),
      ),
      throwsA(anything),
    );
    await expectLater(
      migratedDb.into(migratedDb.receivables).insert(
        ReceivablesCompanion.insert(
          invoiceCode: 'DUPLIKAT',
          originalAmount: 1,
          requestId: const Value('receivable-v9'),
        ),
      ),
      throwsA(anything),
    );
    await expectLater(
      migratedDb.into(migratedDb.stockMovements).insert(
        StockMovementsCompanion.insert(
          productId: productId,
          productName: 'Barang duplikat',
          qtyDelta: 1,
          stockBefore: 9,
          stockAfter: 10,
          reason: 'Duplikat',
          requestId: const Value('stock-v9'),
        ),
      ),
      throwsA(anything),
    );

  });
}
