import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../db/app_database.dart';

class BackupImportResult {
  final int importedProducts;
  final int importedCustomers;
  final int importedVouchers;
  final int importedShifts;
  final int importedTransactions;
  final int importedAuditLogs;

  const BackupImportResult({
    this.importedProducts = 0,
    this.importedCustomers = 0,
    this.importedVouchers = 0,
    this.importedShifts = 0,
    this.importedTransactions = 0,
    this.importedAuditLogs = 0,
  });

  int get totalRecords =>
      importedProducts +
      importedCustomers +
      importedVouchers +
      importedShifts +
      importedTransactions +
      importedAuditLogs;
}

class BackupFileService {
  final AppDatabase db;

  BackupFileService(this.db);

  Future<File> exportAndShareBackup({String? storeId}) async {
    final productsRows = await (storeId == null
            ? db.select(db.products)
            : (db.select(db.products)..where((t) => t.storeId.equals(storeId))))
        .get();
    final unitsRows = await db.select(db.productUnits).get();
    final bundlesRows = await db.select(db.productBundles).get();
    final customersRows = await (storeId == null
            ? db.select(db.customers)
            : (db.select(db.customers)..where((t) => t.storeId.equals(storeId))))
        .get();
    final vouchersRows = await (storeId == null
            ? db.select(db.vouchers)
            : (db.select(db.vouchers)..where((t) => t.storeId.equals(storeId))))
        .get();
    final shiftsRows = await (storeId == null
            ? db.select(db.shifts)
            : (db.select(db.shifts)..where((t) => t.storeId.equals(storeId))))
        .get();
    final txRows = await (storeId == null
            ? db.select(db.transactions)
            : (db.select(db.transactions)
              ..where((t) => t.storeId.equals(storeId))))
        .get();
    final txItemsRows = await db.select(db.transactionItems).get();
    final auditRows = await (storeId == null
            ? db.select(db.auditLogs)
            : (db.select(db.auditLogs)
              ..where((t) => t.storeId.equals(storeId))))
        .get();

    final bundle = {
      'schema_version': db.schemaVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'store_filter': storeId ?? 'ALL',
      'data': {
        'products': productsRows
            .map((r) => {
                  'id': r.id,
                  'store_id': r.storeId,
                  'sku': r.sku,
                  'barcode': r.barcode,
                  'name': r.name,
                  'base_stock': r.baseStock,
                  'hpp_per_base_unit': r.hppPerBaseUnit,
                  'sell_price_per_base_unit': r.sellPricePerBaseUnit,
                  'is_bundle': r.isBundle,
                  'updated_at': r.updatedAt.millisecondsSinceEpoch,
                })
            .toList(),
        'product_units': unitsRows
            .map((r) => {
                  'id': r.id,
                  'product_id': r.productId,
                  'unit_name': r.unitName,
                  'multiplier_to_base': r.multiplierToBase,
                  'sell_price': r.sellPrice,
                  'barcode': r.barcode,
                })
            .toList(),
        'product_bundles': bundlesRows
            .map((r) => {
                  'id': r.id,
                  'bundle_product_id': r.bundleProductId,
                  'component_product_id': r.componentProductId,
                  'component_base_qty': r.componentBaseQty,
                })
            .toList(),
        'customers': customersRows
            .map((r) => {
                  'id': r.id,
                  'store_id': r.storeId,
                  'name': r.name,
                  'whatsapp_number': r.whatsappNumber,
                  'loyalty_points': r.loyaltyPoints,
                  'debt_balance': r.debtBalance,
                  'updated_at': r.updatedAt.millisecondsSinceEpoch,
                })
            .toList(),
        'vouchers': vouchersRows
            .map((r) => {
                  'id': r.id,
                  'store_id': r.storeId,
                  'code': r.code,
                  'title': r.title,
                  'discount_amount': r.discountAmount,
                  'min_purchase': r.minPurchase,
                  'points_cost': r.pointsCost,
                  'is_active': r.isActive,
                  'updated_at': r.updatedAt.millisecondsSinceEpoch,
                })
            .toList(),
        'shifts': shiftsRows
            .map((r) => {
                  'id': r.id,
                  'store_id': r.storeId,
                  'cashier_id': r.cashierId,
                  'cashier_name': r.cashierName,
                  'opening_cash': r.openingCash,
                  'expected_cash': r.expectedCash,
                  'actual_cash': r.actualCash,
                  'cash_variance': r.cashVariance,
                  'opened_at': r.openedAt.millisecondsSinceEpoch,
                  'closed_at': r.closedAt?.millisecondsSinceEpoch,
                  'updated_at': r.updatedAt.millisecondsSinceEpoch,
                })
            .toList(),
        'transactions': txRows
            .map((r) => {
                  'id': r.id,
                  'store_id': r.storeId,
                  'shift_id': r.shiftId,
                  'cashier_id': r.cashierId,
                  'customer_id': r.customerId,
                  'payment_method': r.paymentMethod.name,
                  'subtotal': r.subtotal,
                  'discount_amount': r.discountAmount,
                  'total_amount': r.totalAmount,
                  'paid_amount': r.paidAmount,
                  'change_amount': r.changeAmount,
                  'points_earned': r.pointsEarned,
                  'points_redeemed': r.pointsRedeemed,
                  'created_at': r.createdAt.millisecondsSinceEpoch,
                })
            .toList(),
        'transaction_items': txItemsRows
            .map((r) => {
                  'id': r.id,
                  'transaction_id': r.transactionId,
                  'product_id': r.productId,
                  'product_name': r.productName,
                  'unit_name': r.unitName,
                  'unit_qty': r.unitQty,
                  'multiplier_to_base': r.multiplierToBase,
                  'unit_sell_price': r.unitSellPrice,
                  'line_total': r.lineTotal,
                })
            .toList(),
        'audit_logs': auditRows
            .map((r) => {
                  'id': r.id,
                  'store_id': r.storeId,
                  'actor_id': r.actorId,
                  'actor_name': r.actorName,
                  'action_type': r.actionType,
                  'description': r.description,
                  'created_at': r.createdAt.millisecondsSinceEpoch,
                })
            .toList(),
      },
    };

    final dir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(dir.path, 'backups'));
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }

    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final scope = storeId ?? 'ALL';
    final file = File(p.join(backupDir.path, 'pos_backup_${scope}_$stamp.json'));
    await file.writeAsString(jsonEncode(bundle), encoding: utf8);

    await Share.shareXFiles(
      [XFile(file.path)],
      subject: 'Backup POS Warung ($scope)',
      text: 'File backup data POS warung ($stamp). Kirim lewat Bluetooth atau simpan ke perangkat lain.',
    );

    return file;
  }

  Future<BackupImportResult> importFromFile(File backupFile) async {
    final rawText = await backupFile.readAsString(encoding: utf8);
    final decoded = jsonDecode(rawText) as Map<String, dynamic>;
    final data = (decoded['data'] as Map<String, dynamic>? ?? {});

    int prodCount = 0;
    int custCount = 0;
    int voucherCount = 0;
    int shiftCount = 0;
    int txCount = 0;
    int auditCount = 0;

    await db.transaction(() async {
      for (final item in (data['products'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        final updatedMs = (m['updated_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        await db.into(db.products).insert(
              ProductsCompanion.insert(
                id: m['id'] as String,
                storeId: m['store_id'] as String,
                sku: m['sku'] as String,
                barcode: Value(m['barcode'] as String?),
                name: m['name'] as String,
                baseStock: Value((m['base_stock'] as num?)?.toInt() ?? 0),
                hppPerBaseUnit: (m['hpp_per_base_unit'] as num?)?.toInt() ?? 0,
                sellPricePerBaseUnit:
                    (m['sell_price_per_base_unit'] as num?)?.toInt() ?? 0,
                isBundle: Value((m['is_bundle'] as bool?) ?? false),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedMs),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
        prodCount++;
      }

      for (final item in (data['product_units'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        await db.into(db.productUnits).insert(
              ProductUnitsCompanion.insert(
                id: m['id'] as String,
                productId: m['product_id'] as String,
                unitName: m['unit_name'] as String,
                multiplierToBase: (m['multiplier_to_base'] as num).toInt(),
                sellPrice: (m['sell_price'] as num).toInt(),
                barcode: Value(m['barcode'] as String?),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final item in (data['product_bundles'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        await db.into(db.productBundles).insert(
              ProductBundlesCompanion.insert(
                id: m['id'] as String,
                bundleProductId: m['bundle_product_id'] as String,
                componentProductId: m['component_product_id'] as String,
                componentBaseQty: (m['component_base_qty'] as num).toInt(),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final item in (data['customers'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        final updatedMs = (m['updated_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        await db.into(db.customers).insert(
              CustomersCompanion.insert(
                id: m['id'] as String,
                storeId: m['store_id'] as String,
                name: m['name'] as String,
                whatsappNumber: m['whatsapp_number'] as String,
                loyaltyPoints:
                    Value((m['loyalty_points'] as num?)?.toInt() ?? 0),
                debtBalance: Value((m['debt_balance'] as num?)?.toInt() ?? 0),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedMs),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
        custCount++;
      }

      for (final item in (data['vouchers'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        final updatedMs = (m['updated_at'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        await db.into(db.vouchers).insert(
              VouchersCompanion.insert(
                id: m['id'] as String,
                storeId: m['store_id'] as String,
                code: m['code'] as String,
                title: m['title'] as String,
                discountAmount: (m['discount_amount'] as num).toInt(),
                minPurchase: Value((m['min_purchase'] as num?)?.toInt() ?? 0),
                pointsCost: Value((m['points_cost'] as num?)?.toInt() ?? 0),
                isActive: Value((m['is_active'] as bool?) ?? true),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedMs),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
        voucherCount++;
      }

      for (final item in (data['shifts'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        final openedMs = (m['opened_at'] as num).toInt();
        final closedMs = (m['closed_at'] as num?)?.toInt();
        final updatedMs = (m['updated_at'] as num?)?.toInt() ?? openedMs;
        await db.into(db.shifts).insert(
              ShiftsCompanion.insert(
                id: m['id'] as String,
                storeId: m['store_id'] as String,
                cashierId: m['cashier_id'] as String,
                cashierName: m['cashier_name'] as String,
                openingCash: (m['opening_cash'] as num).toInt(),
                expectedCash:
                    Value((m['expected_cash'] as num?)?.toInt() ?? 0),
                actualCash: Value((m['actual_cash'] as num?)?.toInt()),
                cashVariance: Value((m['cash_variance'] as num?)?.toInt()),
                openedAt: DateTime.fromMillisecondsSinceEpoch(openedMs),
                closedAt: Value(
                  closedMs != null
                      ? DateTime.fromMillisecondsSinceEpoch(closedMs)
                      : null,
                ),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(updatedMs),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
        shiftCount++;
      }

      for (final item in (data['transactions'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        final createdMs = (m['created_at'] as num).toInt();
        final methodName = (m['payment_method'] as String?) ?? 'cash';
        final method = PaymentMethod.values.firstWhere(
          (e) => e.name == methodName,
          orElse: () => PaymentMethod.cash,
        );
        await db.into(db.transactions).insert(
              TransactionsCompanion.insert(
                id: m['id'] as String,
                storeId: m['store_id'] as String,
                shiftId: m['shift_id'] as String,
                cashierId: m['cashier_id'] as String,
                customerId: Value(m['customer_id'] as String?),
                paymentMethod: method,
                subtotal: (m['subtotal'] as num).toInt(),
                discountAmount:
                    Value((m['discount_amount'] as num?)?.toInt() ?? 0),
                totalAmount: (m['total_amount'] as num).toInt(),
                paidAmount: (m['paid_amount'] as num).toInt(),
                changeAmount: Value((m['change_amount'] as num?)?.toInt() ?? 0),
                pointsEarned: Value((m['points_earned'] as num?)?.toInt() ?? 0),
                pointsRedeemed:
                    Value((m['points_redeemed'] as num?)?.toInt() ?? 0),
                createdAt: DateTime.fromMillisecondsSinceEpoch(createdMs),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
        txCount++;
      }

      for (final item in (data['transaction_items'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        await db.into(db.transactionItems).insert(
              TransactionItemsCompanion.insert(
                id: m['id'] as String,
                transactionId: m['transaction_id'] as String,
                productId: m['product_id'] as String,
                productName: m['product_name'] as String,
                unitName: m['unit_name'] as String,
                unitQty: (m['unit_qty'] as num).toInt(),
                multiplierToBase: (m['multiplier_to_base'] as num).toInt(),
                unitSellPrice: (m['unit_sell_price'] as num).toInt(),
                lineTotal: (m['line_total'] as num).toInt(),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
      }

      for (final item in (data['audit_logs'] as List<dynamic>? ?? [])) {
        final m = item as Map<String, dynamic>;
        final createdMs = (m['created_at'] as num).toInt();
        await db.into(db.auditLogs).insert(
              AuditLogsCompanion.insert(
                id: m['id'] as String,
                storeId: m['store_id'] as String,
                actorId: m['actor_id'] as String,
                actorName: m['actor_name'] as String,
                actionType: m['action_type'] as String,
                description: m['description'] as String,
                createdAt: DateTime.fromMillisecondsSinceEpoch(createdMs),
                isSynced: const Value(true),
              ),
              mode: InsertMode.insertOrReplace,
            );
        auditCount++;
      }
    });

    return BackupImportResult(
      importedProducts: prodCount,
      importedCustomers: custCount,
      importedVouchers: voucherCount,
      importedShifts: shiftCount,
      importedTransactions: txCount,
      importedAuditLogs: auditCount,
    );
  }
}
