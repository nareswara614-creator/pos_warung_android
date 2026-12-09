import 'package:drift/drift.dart';
import 'app_database.dart';

class SampleWarungSeeder {
  final AppDatabase db;

  SampleWarungSeeder(this.db);

  Future<void> seedIfEmpty({String storeId = 'STORE_1'}) async {
    final existingProducts = await (db.select(db.products)
          ..where((p) => p.storeId.equals(storeId)))
        .get();
    if (existingProducts.isNotEmpty) return;

    final now = DateTime.now();
    const indomieId = 'PRD_INDOMIE_GRG';
    const kopiId = 'PRD_KOPI_SCH';
    const gulaId = 'PRD_GULA_KG';
    const bundleId = 'PRD_PAKET_HEMAT';

    await db.transaction(() async {
      await db.batch((b) {
  b.insertAll(db.products, [
          ProductsCompanion.insert(
            id: indomieId,
            storeId: storeId,
            sku: 'IDM-001',
            barcode: const Value('89686010011'),
            name: 'Indomie Goreng Original',
            baseStock: const Value(120),
            hppPerBaseUnit: 2800,
            sellPricePerBaseUnit: 3500,
            isBundle: const Value(false),
            updatedAt: now,
          ),
          ProductsCompanion.insert(
            id: kopiId,
            storeId: storeId,
            sku: 'KPI-002',
            barcode: const Value('89910020022'),
            name: 'Kopi Sachet Kapal Api',
            baseStock: const Value(80),
            hppPerBaseUnit: 1200,
            sellPricePerBaseUnit: 2000,
            isBundle: const Value(false),
            updatedAt: now,
          ),
          ProductsCompanion.insert(
            id: gulaId,
            storeId: storeId,
            sku: 'GLA-003',
            barcode: const Value('89930030033'),
            name: 'Gula Pasir Curah (per 100g)',
            baseStock: const Value(250),
            hppPerBaseUnit: 1500,
            sellPricePerBaseUnit: 1900,
            isBundle: const Value(false),
            updatedAt: now,
          ),
          ProductsCompanion.insert(
            id: bundleId,
            storeId: storeId,
            sku: 'PKT-004',
            name: 'Paket Sarapan (2 Mie + 1 Kopi)',
            baseStock: const Value(20),
            hppPerBaseUnit: 6800,
            sellPricePerBaseUnit: 8500,
            isBundle: const Value(true),
            updatedAt: now,
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );

      await db.batch((b) {
  b.insertAll(db.productUnits, [
          ProductUnitsCompanion.insert(
            id: 'UNT_INDOMIE_DUS',
            productId: indomieId,
            unitName: 'Dus',
            multiplierToBase: 40,
            sellPrice: 132000,
            barcode: const Value('89686010099'),
          ),
          ProductUnitsCompanion.insert(
            id: 'UNT_KOPI_RENCENG',
            productId: kopiId,
            unitName: 'Renceng',
            multiplierToBase: 10,
            sellPrice: 18500,
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );

      await db.batch((b) {
  b.insertAll(db.productBundles, [
        [
          ProductBundlesCompanion.insert(
            id: 'BND_1_MIE',
            bundleProductId: bundleId,
            componentProductId: indomieId,
            componentBaseQty: 2,
          ),
          ProductBundlesCompanion.insert(
            id: 'BND_2_KOPI',
            bundleProductId: bundleId,
            componentProductId: kopiId,
            componentBaseQty: 1,
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );

      await db.batch((b) {
  b.insertAll(db.customers, [
          CustomersCompanion.insert(
            id: 'CUST_01',
            storeId: storeId,
            name: 'Bu Siti',
            whatsappNumber: '6281234567890',
            loyaltyPoints: const Value(25),
            debtBalance: const Value(45000),
            updatedAt: now,
          ),
          CustomersCompanion.insert(
            id: 'CUST_02',
            storeId: storeId,
            name: 'Pak Hendra',
            whatsappNumber: '6285678901234',
            loyaltyPoints: const Value(12),
            debtBalance: const Value(0),
            updatedAt: now,
          ),
        ],
        mode: InsertMode.insertOrIgnore,
      );

      await db.into(db.vouchers).insert(
        VouchersCompanion.insert(
          id: 'VCH_INIT_1',
          storeId: storeId,
          code: 'HEMAT5K',
          title: 'Potongan Belanja Rp5.000',
          discountAmount: 5000,
          minPurchase: const Value(20000),
          pointsCost: const Value(5),
          isActive: const Value(true),
          updatedAt: now,
        ),
        mode: InsertMode.insertOrIgnore,
      );

      await db.into(db.auditLogs).insert(
        AuditLogsCompanion.insert(
          id: 'AUD_SEED_${now.millisecondsSinceEpoch}',
          storeId: storeId,
          actorId: 'USR_01',
          actorName: 'Admin / Kasir Utama',
          actionType: 'SEED_DEMO_DATA',
          description: 'Memuat data contoh warung untuk pengujian offline',
          createdAt: now,
          updatedAt: now,
        ),
        mode: InsertMode.insertOrIgnore,
      );
    });
  }
}
