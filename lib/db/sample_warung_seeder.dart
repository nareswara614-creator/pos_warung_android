import 'app_database.dart';

class SampleWarungSeeder {
  static Future<void> seedIfEmpty(AppDatabase db, {String storeId = 'store_01'}) async {
    final existing = await (db.select(db.products)
          ..where((p) => p.storeId.equals(storeId)))
        .get();
    if (existing.isNotEmpty) return;

    await db.batch((b) {
      b.insertAll(db.products, [
        ProductsCompanion.insert(
          storeId: Value(storeId),
          barcode: const Value('8998866200318'),
          name: 'Indomie Goreng Original',
          sellPrice: const Value(3500),
          costPrice: const Value(2900),
          stock: const Value(100),
        ),
        ProductsCompanion.insert(
          storeId: Value(storeId),
          barcode: const Value('8992761136017'),
          name: 'Aqua Botol 600ml',
          sellPrice: const Value(4000),
          costPrice: const Value(2800),
          stock: const Value(60),
        ),
        ProductsCompanion.insert(
          storeId: Value(storeId),
          barcode: const Value('8996001301210'),
          name: 'Kopi Kapal Api Special',
          sellPrice: const Value(16500),
          costPrice: const Value(14500),
          stock: const Value(30),
        ),
        ProductsCompanion.insert(
          storeId: Value(storeId),
          barcode: const Value('8993175534215'),
          name: 'Gula Pasir 1kg',
          sellPrice: const Value(18000),
          costPrice: const Value(16200),
          stock: const Value(40),
        ),
      ]);
    });
  }
}
