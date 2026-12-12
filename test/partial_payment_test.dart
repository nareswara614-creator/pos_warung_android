import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';

import 'package:pos_warung_android/db/app_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('partial payment records only cash received and leaves the balance as receivable', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    const total = 125000;
    const paid = 50000;
    const remaining = total - paid;

    final transactionId = await db.into(db.transactions).insert(
      TransactionsCompanion.insert(
        invoiceCode: 'INV-PARTIAL-TEST',
        requestId: const Value('partial-payment-test'),
        totalAmount: const Value(total),
        paidAmount: const Value(paid),
        changeAmount: const Value(-remaining),
        paymentMethod: const Value('cash'),
      ),
    );

    await db.into(db.cashMovements).insert(
      CashMovementsCompanion.insert(
        movementType: 'in',
        category: 'Penjualan - cash',
        amount: paid,
        referenceType: const Value('transaction'),
        referenceId: Value(transactionId),
        requestId: const Value('partial-payment-test:cash'),
      ),
    );

    await db.into(db.receivables).insert(
      ReceivablesCompanion.insert(
        transactionId: Value(transactionId),
        invoiceCode: 'INV-PARTIAL-TEST',
        originalAmount: remaining,
        requestId: const Value('partial-payment-test:receivable'),
      ),
    );

    final movement = await db.select(db.cashMovements).getSingle();
    final receivable = await db.select(db.receivables).getSingle();
    final transaction = await db.select(db.transactions).getSingle();

    expect(movement.amount, paid);
    expect(receivable.originalAmount, remaining);
    expect(receivable.paidAmount, 0);
    expect(transaction.totalAmount, total);
    expect(transaction.paidAmount, paid);
    expect(transaction.changeAmount, -remaining);
  });
}
