import 'package:flutter_test/flutter_test.dart';
import 'package:pos_warung_android/features/reports/report_calculations.dart';

void main() {
  group('receivedPaymentAmount', () {
    test('counts only money actually received for a partial payment', () {
      expect(receivedPaymentAmount(totalAmount: 100000, paidAmount: 40000), 40000);
    });

    test('caps overpayment at the sale total', () {
      expect(receivedPaymentAmount(totalAmount: 100000, paidAmount: 120000), 100000);
    });

    test('does not report negative or zero totals as received', () {
      expect(receivedPaymentAmount(totalAmount: 0, paidAmount: 500), 0);
      expect(receivedPaymentAmount(totalAmount: 100000, paidAmount: -500), 0);
    });
  });

  group('outstandingReceivableAmount', () {
    test('returns the unpaid balance', () {
      expect(outstandingReceivableAmount(totalAmount: 100000, paidAmount: 40000), 60000);
    });

    test('never returns a negative balance', () {
      expect(outstandingReceivableAmount(totalAmount: 100000, paidAmount: 120000), 0);
    });
  });

  group('outstandingPayableAmount', () {
    test('returns the unpaid supplier balance', () {
      expect(outstandingPayableAmount(totalAmount: 100000, paidAmount: 40000), 60000);
    });

    test('excludes cancelled purchases from outstanding payables', () {
      expect(outstandingPayableAmount(
        totalAmount: 100000,
        paidAmount: 20000,
        cancelled: true,
      ), 0);
    });

    test('clamps invalid paid amounts and non-positive totals', () {
      expect(outstandingPayableAmount(totalAmount: 100000, paidAmount: 120000), 0);
      expect(outstandingPayableAmount(totalAmount: 0, paidAmount: 0), 0);
    });
  });

  group('effectiveReceivableBalance', () {
    test('uses the reduced invoice amount after a return', () {
      expect(effectiveReceivableBalance(
        transactionTotalAmount: 100000,
        paidAmount: 30000,
        adjustedOriginalAmount: 70000,
      ), 40000);
    });

    test('does not show a negative balance when return makes invoice fully paid', () {
      expect(effectiveReceivableBalance(
        transactionTotalAmount: 100000,
        paidAmount: 50000,
        adjustedOriginalAmount: 45000,
      ), 0);
    });

    test('falls back to original transaction total when no adjusted amount exists', () {
      expect(effectiveReceivableBalance(
        transactionTotalAmount: 100000,
        paidAmount: 25000,
      ), 75000);
    });

    test('excludes cancelled receivables from outstanding balances', () {
      expect(effectiveReceivableBalance(
        transactionTotalAmount: 100000,
        paidAmount: 20000,
        cancelled: true,
      ), 0);
    });
  });

  group('allocateReturnRefund', () {
    test('reduces outstanding receivable before returning cash', () {
      final allocation = allocateReturnRefund(refundAmount: 80000, receivableBalance: 70000);
      expect(allocation.receivableReduction, 70000);
      expect(allocation.cashRefund, 10000);
    });

    test('uses the full return value to reduce debt when it is still outstanding', () {
      final allocation = allocateReturnRefund(refundAmount: 30000, receivableBalance: 60000);
      expect(allocation.receivableReduction, 30000);
      expect(allocation.cashRefund, 0);
    });

    test('returns cash when the sale has no outstanding receivable', () {
      final allocation = allocateReturnRefund(refundAmount: 25000, receivableBalance: 0);
      expect(allocation.receivableReduction, 0);
      expect(allocation.cashRefund, 25000);
    });
  });

  group('refundAfterDiscount', () {
    test('allocates a proportional discount to returned goods', () {
      expect(refundAfterDiscount(
        originalSubtotal: 100000,
        discountAmount: 10000,
        returnedGross: 50000,
      ), 45000);
    });

    test('rounds a half-unit discount allocation upward', () {
      expect(refundAfterDiscount(
        originalSubtotal: 100000,
        discountAmount: 1,
        returnedGross: 50000,
      ), 49999);
    });

    test('does not over-allocate discount due to floating point precision', () {
      const subtotal = 9007199254740993;
      const returnedGross = 4503599627370496;
      expect(refundAfterDiscount(
        originalSubtotal: subtotal,
        discountAmount: 1,
        returnedGross: returnedGross,
      ), returnedGross);
    });

    test('supports full returns and caps invalid returned gross', () {
      expect(refundAfterDiscount(
        originalSubtotal: 100000,
        discountAmount: 10000,
        returnedGross: 100000,
      ), 90000);
      expect(refundAfterDiscount(
        originalSubtotal: 100000,
        discountAmount: 10000,
        returnedGross: 120000,
      ), 90000);
    });

    test('clamps negative discount and handles zero subtotal safely', () {
      expect(refundAfterDiscount(
        originalSubtotal: 100000,
        discountAmount: -10000,
        returnedGross: 50000,
      ), 50000);
      expect(refundAfterDiscount(
        originalSubtotal: 0,
        discountAmount: 10000,
        returnedGross: 50000,
      ), 0);
    });
  });

  group('incrementalRefundAfterDiscount', () {
    test('makes split partial refunds equal the cumulative refund entitlement', () {
      final first = incrementalRefundAfterDiscount(
        originalSubtotal: 3,
        discountAmount: 1,
        previouslyReturnedGross: 0,
        currentReturnedGross: 1,
        previouslyRefundedAmount: 0,
      );
      final second = incrementalRefundAfterDiscount(
        originalSubtotal: 3,
        discountAmount: 1,
        previouslyReturnedGross: 1,
        currentReturnedGross: 2,
        previouslyRefundedAmount: first,
      );
      expect(first + second, 2);
      expect(first + second, refundAfterDiscount(
        originalSubtotal: 3,
        discountAmount: 1,
        returnedGross: 3,
      ));
    });

    test('preserves the exact final refund across one-unit partial returns', () {
      for (var subtotal = 1; subtotal <= 30; subtotal++) {
        for (var discount = 0; discount <= subtotal; discount++) {
          var returnedGross = 0;
          var refunded = 0;
          while (returnedGross < subtotal) {
            final nextRefund = incrementalRefundAfterDiscount(
              originalSubtotal: subtotal,
              discountAmount: discount,
              previouslyReturnedGross: returnedGross,
              currentReturnedGross: 1,
              previouslyRefundedAmount: refunded,
            );
            returnedGross += 1;
            refunded += nextRefund;
          }
          expect(
            refunded,
            refundAfterDiscount(
              originalSubtotal: subtotal,
              discountAmount: discount,
              returnedGross: subtotal,
            ),
            reason: 'subtotal=$subtotal discount=$discount',
          );
        }
      }
    });

    test('does not refund more than the current returned goods value', () {
      expect(incrementalRefundAfterDiscount(
        originalSubtotal: 100000,
        discountAmount: 10000,
        previouslyReturnedGross: 50000,
        currentReturnedGross: 10000,
        previouslyRefundedAmount: 45000,
      ), 9000);
    });
  });
}
