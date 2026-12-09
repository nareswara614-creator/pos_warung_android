import 'package:drift/drift.dart';

export 'package:drift/drift.dart' show Value, OrderingTerm;

part 'app_database.g.dart';

enum UserRole { owner, cashier }

enum PaymentMethod { cash, qris, transfer, hutang }

class Products extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('default_store'))();
  TextColumn get sku => text().nullable()();
  TextColumn get barcode => text().nullable()();
  TextColumn get name => text()();
  TextColumn get category => text().withDefault(const Constant('Umum'))();
  IntColumn get basePrice => integer().withDefault(const Constant(0))();
  IntColumn get costPrice => integer().withDefault(const Constant(0))();
  IntColumn get hppPerBaseUnit => integer().withDefault(const Constant(0))();
  IntColumn get sellPricePerBaseUnit => integer().withDefault(const Constant(0))();
  IntColumn get baseStock => integer().withDefault(const Constant(0))();
  BoolColumn get isBundle => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class ProductUnits extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get productId =>
      integer().references(Products, #id, onDelete: KeyAction.cascade)();
  TextColumn get unitName => text()();
  IntColumn get multiplier => integer().withDefault(const Constant(1))();
  IntColumn get multiplierToBase => integer().withDefault(const Constant(1))();
  IntColumn get price => integer().withDefault(const Constant(0))();
  IntColumn get sellPrice => integer().withDefault(const Constant(0))();
  TextColumn get barcode => text().nullable()();
}

class ProductBundles extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get bundleProductId =>
      integer().references(Products, #id, onDelete: KeyAction.cascade)();
  IntColumn get componentProductId =>
      integer().references(Products, #id, onDelete: KeyAction.cascade)();
  IntColumn get quantity => integer().withDefault(const Constant(1))();
  IntColumn get componentBaseQty => integer().withDefault(const Constant(1))();
}

class Customers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('default_store'))();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get whatsappNumber => text().nullable()();
  IntColumn get debtBalance => integer().withDefault(const Constant(0))();
  IntColumn get points => integer().withDefault(const Constant(0))();
  IntColumn get loyaltyPoints => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class Vouchers extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('default_store'))();
  TextColumn get code => text().unique()();
  TextColumn get title => text().withDefault(const Constant('Voucher'))();
  IntColumn get discountAmount => integer().withDefault(const Constant(0))();
  IntColumn get discountPercent => integer().withDefault(const Constant(0))();
  IntColumn get minPurchase => integer().withDefault(const Constant(0))();
  IntColumn get pointsCost => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class Shifts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('default_store'))();
  TextColumn get cashierId => text().nullable()();
  TextColumn get cashierName => text()();
  IntColumn get openingCash => integer().withDefault(const Constant(0))();
  IntColumn get expectedCash => integer().withDefault(const Constant(0))();
  IntColumn get actualCash => integer().nullable()();
  IntColumn get cashVariance => integer().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get openedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get closedAt => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('default_store'))();
  TextColumn get cashierId => text().nullable()();
  TextColumn get invoiceCode => text()();
  IntColumn get customerId => integer().nullable().references(Customers, #id)();
  IntColumn get shiftId => integer().nullable().references(Shifts, #id)();
  IntColumn get subtotal => integer().withDefault(const Constant(0))();
  IntColumn get discountAmount => integer().withDefault(const Constant(0))();
  IntColumn get totalAmount => integer().withDefault(const Constant(0))();
  IntColumn get paidAmount => integer().withDefault(const Constant(0))();
  IntColumn get changeAmount => integer().withDefault(const Constant(0))();
  IntColumn get pointsEarned => integer().withDefault(const Constant(0))();
  IntColumn get pointsRedeemed => integer().withDefault(const Constant(0))();
  IntColumn get paymentMethod =>
      intEnum<PaymentMethod>().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

class TransactionItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get transactionId =>
      integer().references(Transactions, #id, onDelete: KeyAction.cascade)();
  IntColumn get productId => integer().references(Products, #id)();
  TextColumn get productName => text()();
  TextColumn get unitName => text().withDefault(const Constant('pcs'))();
  IntColumn get qty => integer().withDefault(const Constant(1))();
  IntColumn get unitQty => integer().withDefault(const Constant(1))();
  IntColumn get multiplierToBase => integer().withDefault(const Constant(1))();
  IntColumn get unitPrice => integer().withDefault(const Constant(0))();
  IntColumn get unitSellPrice => integer().withDefault(const Constant(0))();
  IntColumn get subtotal => integer().withDefault(const Constant(0))();
  IntColumn get lineTotal => integer().withDefault(const Constant(0))();
}

class AuditLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get storeId => text().withDefault(const Constant('default_store'))();
  TextColumn get actorId => text().nullable()();
  TextColumn get actorName => text().withDefault(const Constant('system'))();
  TextColumn get actor => text().withDefault(const Constant('system'))();
  TextColumn get action => text().withDefault(const Constant(''))();
  TextColumn get actionType => text().withDefault(const Constant(''))();
  TextColumn get detail => text().nullable()();
  TextColumn get description => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(tables: [
  Products,
  ProductUnits,
  ProductBundles,
  Customers,
  Vouchers,
  Shifts,
  Transactions,
  TransactionItems,
  AuditLogs,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openDefaultConnection());

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openDefaultConnection() {
    throw UnsupportedError(
      'Sediakan QueryExecutor (NativeDatabase) pada implementasi koneksi lokal.',
    );
  }
}
