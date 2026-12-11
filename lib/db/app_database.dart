import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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
  IntColumn get totalAmount => integer().withDefault(const Constant(0))();
  IntColumn get paidAmount => integer().withDefault(const Constant(0))();
  IntColumn get changeAmount => integer().withDefault(const Constant(0))();
  IntColumn get discountAmount => integer().withDefault(const Constant(0))();
  BoolColumn get isCancelled => boolean().withDefault(const Constant(false))();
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
  IntColumn get costPrice => integer().withDefault(const Constant(0))();
  IntColumn get subtotal => integer().withDefault(const Constant(0))();
}

class StockMovements extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('store_01'))();
  IntColumn get productId => integer().references(Products, #id)();
  IntColumn get quantityChange => integer()();
  TextColumn get reason => text()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(tables: [
  Products,
  Transactions,
  TransactionItems,
  StockMovements,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openDefaultConnection());

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(stockMovements);
          }
          if (from < 3) {
            await m.addColumn(transactions, transactions.discountAmount);
            await m.addColumn(transactions, transactions.isCancelled);
            await m.addColumn(transactionItems, transactionItems.costPrice);
          }
        },
      );

  static LazyDatabase _openDefaultConnection() {
    return LazyDatabase(() async {
      final dbFolder = await getApplicationDocumentsDirectory();
      final file = File(p.join(dbFolder.path, 'pos_warung_lite.sqlite'));
      return NativeDatabase.createInBackground(file);
    });
  }
}
