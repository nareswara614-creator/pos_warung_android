import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'database_restore_recovery.dart';

export 'package:drift/drift.dart' show Value, OrderingTerm, Constant;

part 'app_database.g.dart';

class Products extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  TextColumn get barcode => text().nullable()();
  TextColumn get photoPath => text().nullable()();
  TextColumn get name => text()();
  IntColumn get sellPrice => integer().withDefault(const Constant(0))();
  IntColumn get costPrice => integer().withDefault(const Constant(0))();
  IntColumn get stock => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  TextColumn get invoiceCode => text()();
  TextColumn get requestId => text().nullable()();
  IntColumn get totalAmount => integer().withDefault(const Constant(0))();
  IntColumn get paidAmount => integer().withDefault(const Constant(0))();
  IntColumn get changeAmount => integer().withDefault(const Constant(0))();
  IntColumn get discountAmount => integer().withDefault(const Constant(0))();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  IntColumn get customerId => integer().nullable()();
  DateTimeColumn get dueDate => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('completed'))();
  TextColumn get voidReason => text().nullable()();
  DateTimeColumn get voidedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class TransactionItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get productId => integer().references(Products, #id)();
  TextColumn get productName => text()();
  IntColumn get qty => integer().withDefault(const Constant(1))();
  IntColumn get unitPrice => integer().withDefault(const Constant(0))();
  IntColumn get subtotal => integer().withDefault(const Constant(0))();
  IntColumn get unitCost => integer().withDefault(const Constant(0))();
}

class StockMovements extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get requestId => text().nullable()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  IntColumn get productId => integer()();
  TextColumn get productName => text()();
  IntColumn get qtyDelta => integer()();
  IntColumn get stockBefore => integer()();
  IntColumn get stockAfter => integer()();
  TextColumn get reason => text()();
  TextColumn get deviceId => text().withDefault(const Constant('device_local'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}


class Suppliers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get requestId => text().nullable()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Purchases extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  IntColumn get supplierId => integer().nullable()();
  TextColumn get invoiceNumber => text().nullable()();
  TextColumn get requestId => text().nullable()();
  TextColumn get paymentType => text().withDefault(const Constant('cash'))();
  TextColumn get status => text().withDefault(const Constant('received'))();
  IntColumn get totalAmount => integer().withDefault(const Constant(0))();
  IntColumn get paidAmount => integer().withDefault(const Constant(0))();
  DateTimeColumn get dueDate => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class PurchaseItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get purchaseId => integer().references(Purchases, #id, onDelete: KeyAction.cascade)();
  IntColumn get productId => integer()();
  TextColumn get productName => text()();
  IntColumn get qty => integer()();
  IntColumn get unitCost => integer()();
  IntColumn get subtotal => integer()();
}

class SupplierPayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  IntColumn get supplierId => integer().nullable()();
  IntColumn get purchaseId => integer().nullable()();
  TextColumn get requestId => text().nullable()();
  IntColumn get amount => integer()();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Expenses extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get requestId => text().nullable()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  TextColumn get category => text()();
  IntColumn get amount => integer()();
  TextColumn get notes => text().nullable()();
  TextColumn get evidencePath => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Customers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get requestId => text().nullable()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class Receivables extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get requestId => text().nullable()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  IntColumn get customerId => integer().nullable()();
  IntColumn get transactionId => integer().nullable()();
  TextColumn get invoiceCode => text()();
  IntColumn get originalAmount => integer()();
  IntColumn get paidAmount => integer().withDefault(const Constant(0))();
  DateTimeColumn get dueDate => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('open'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class ReceivablePayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  IntColumn get receivableId => integer().references(Receivables, #id, onDelete: KeyAction.cascade)();
  TextColumn get requestId => text().nullable()();
  IntColumn get amount => integer()();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class CashMovements extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  TextColumn get movementType => text()();
  TextColumn get category => text()();
  IntColumn get amount => integer()();
  TextColumn get referenceType => text().nullable()();
  IntColumn get referenceId => integer().nullable()();
  TextColumn get requestId => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}


class StoreProfiles extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().unique()();
  TextColumn get storeName => text().withDefault(const Constant('Warung POS'))();
  TextColumn get address => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get logoPath => text().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class PrinterSettings extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get deviceId => text().unique()();
  TextColumn get printerType => text().withDefault(const Constant('none'))();
  TextColumn get printerName => text().nullable()();
  TextColumn get address => text().nullable()();
  IntColumn get port => integer().nullable()();
  IntColumn get paperWidth => integer().withDefault(const Constant(58))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}


class SalesReturns extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  IntColumn get transactionId => integer().references(Transactions, #id)();
  TextColumn get requestId => text().nullable()();
  IntColumn get refundAmount => integer()();
  TextColumn get reason => text()();
  TextColumn get paymentMethod => text().withDefault(const Constant('cash'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class SalesReturnItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get returnId => integer().references(SalesReturns, #id, onDelete: KeyAction.cascade)();
  IntColumn get transactionItemId => integer().references(TransactionItems, #id)();
  IntColumn get productId => integer()();
  TextColumn get productName => text()();
  IntColumn get qty => integer()();
  IntColumn get unitPrice => integer()();
  IntColumn get unitCost => integer()();
  IntColumn get subtotal => integer()();
}

@DriftDatabase(tables: [
  Products,
  Transactions,
  TransactionItems,
  StockMovements,
  Suppliers,
  Purchases,
  PurchaseItems,
  SupplierPayments,
  Expenses,
  Customers,
  Receivables,
  ReceivablePayments,
  CashMovements,
  StoreProfiles,
  PrinterSettings,
  SalesReturns,
  SalesReturnItems,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openDefaultConnection());

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS stock_movements_request_id_unique ON stock_movements (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS suppliers_request_id_unique ON suppliers (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS expenses_request_id_unique ON expenses (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS customers_request_id_unique ON customers (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS receivables_request_id_unique ON receivables (request_id)');
          await customStatement(
            'CREATE UNIQUE INDEX IF NOT EXISTS transactions_request_id_unique ON transactions (request_id)',
          );
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS purchases_request_id_unique ON purchases (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS supplier_payments_request_id_unique ON supplier_payments (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS receivable_payments_request_id_unique ON receivable_payments (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS cash_movements_request_id_unique ON cash_movements (request_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS store_profiles_store_id_unique ON store_profiles (store_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS printer_settings_device_id_unique ON printer_settings (device_id)');
          await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS sales_returns_request_id_unique ON sales_returns (request_id)');
        },
        onUpgrade: (m, from, to) async {
          // Some existing installations can have a column from a newer schema
          // while user_version still points to an older migration. Make column
          // additions idempotent so opening the database preserves existing data.
          Future<bool> tableExists(String tableName) async {
            final rows = await customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
              variables: [Variable.withString(tableName)],
            ).get();
            return rows.isNotEmpty;
          }

          Future<void> createTableIfMissing(
            String tableName,
            Future<void> Function() createTable,
          ) async {
            if (!await tableExists(tableName)) await createTable();
          }

          Future<void> addColumnIfMissing(
            String tableName,
            String columnName,
            Future<void> Function() addColumn,
          ) async {
            final columns = await customSelect('PRAGMA table_info("$tableName")').get();
            final exists = columns.any((row) => row.data['name'] == columnName);
            if (!exists) await addColumn();
          }

          if (from < 2) {
            await addColumnIfMissing('transaction_items', 'unit_cost',
                () => m.addColumn(transactionItems, transactionItems.unitCost));
          }
          if (from < 3) {
            await createTableIfMissing('stock_movements', () => m.createTable(stockMovements));
          }
          if (from < 4) {
            await addColumnIfMissing('transactions', 'discount_amount',
                () => m.addColumn(transactions, transactions.discountAmount));
            await addColumnIfMissing('transactions', 'status',
                () => m.addColumn(transactions, transactions.status));
            await addColumnIfMissing('transactions', 'void_reason',
                () => m.addColumn(transactions, transactions.voidReason));
            await addColumnIfMissing('transactions', 'voided_at',
                () => m.addColumn(transactions, transactions.voidedAt));
          }
          if (from < 5) {
            await addColumnIfMissing('transactions', 'request_id',
                () => m.addColumn(transactions, transactions.requestId));
            await customStatement(
              'CREATE UNIQUE INDEX IF NOT EXISTS transactions_request_id_unique ON transactions (request_id)',
            );
          }
          if (from < 6) {
            await addColumnIfMissing('transactions', 'payment_method',
                () => m.addColumn(transactions, transactions.paymentMethod));
            await addColumnIfMissing('transactions', 'customer_id',
                () => m.addColumn(transactions, transactions.customerId));
            await addColumnIfMissing('transactions', 'due_date',
                () => m.addColumn(transactions, transactions.dueDate));
            await createTableIfMissing('suppliers', () => m.createTable(suppliers));
            await createTableIfMissing('purchases', () => m.createTable(purchases));
            await createTableIfMissing('purchase_items', () => m.createTable(purchaseItems));
            await createTableIfMissing('supplier_payments', () => m.createTable(supplierPayments));
            await createTableIfMissing('expenses', () => m.createTable(expenses));
            await createTableIfMissing('customers', () => m.createTable(customers));
            await createTableIfMissing('receivables', () => m.createTable(receivables));
            await createTableIfMissing('receivable_payments', () => m.createTable(receivablePayments));
            await createTableIfMissing('cash_movements', () => m.createTable(cashMovements));
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS purchases_request_id_unique ON purchases (request_id)');
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS supplier_payments_request_id_unique ON supplier_payments (request_id)');
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS receivable_payments_request_id_unique ON receivable_payments (request_id)');
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS cash_movements_request_id_unique ON cash_movements (request_id)');
          }
          if (from < 7) {
            await createTableIfMissing('store_profiles', () => m.createTable(storeProfiles));
            await createTableIfMissing('printer_settings', () => m.createTable(printerSettings));
          }
          if (from < 8) {
            await createTableIfMissing('sales_returns', () => m.createTable(salesReturns));
            await createTableIfMissing('sales_return_items', () => m.createTable(salesReturnItems));
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS sales_returns_request_id_unique ON sales_returns (request_id)');
          }
          if (from < 9) {
            // A previous interrupted/partially applied migration may already
            // have added some request_id columns while user_version is still 8.
            // Check every table independently before altering it.
            await addColumnIfMissing('stock_movements', 'request_id',
                () => m.addColumn(stockMovements, stockMovements.requestId));
            await addColumnIfMissing('suppliers', 'request_id',
                () => m.addColumn(suppliers, suppliers.requestId));
            await addColumnIfMissing('expenses', 'request_id',
                () => m.addColumn(expenses, expenses.requestId));
            await addColumnIfMissing('customers', 'request_id',
                () => m.addColumn(customers, customers.requestId));
            await addColumnIfMissing('receivables', 'request_id',
                () => m.addColumn(receivables, receivables.requestId));
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS stock_movements_request_id_unique ON stock_movements (request_id)');
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS suppliers_request_id_unique ON suppliers (request_id)');
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS expenses_request_id_unique ON expenses (request_id)');
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS customers_request_id_unique ON customers (request_id)');
            await customStatement('CREATE UNIQUE INDEX IF NOT EXISTS receivables_request_id_unique ON receivables (request_id)');
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  static LazyDatabase _openDefaultConnection() {
    return LazyDatabase(() async {
      final dbFolder = await getApplicationDocumentsDirectory();
      final file = File(p.join(dbFolder.path, 'pos_warung_lite.sqlite'));
      await DatabaseRestoreRecovery.recover(
        databaseFile: file,
        temporaryFile: File('${file.path}.restore'),
        previousFile: File('${file.path}.pre-restore'),
      );
      return NativeDatabase.createInBackground(file);
    });
  }
}
