/// Pure financial calculations shared by reports and return processing.
int receivedPaymentAmount({
  required int totalAmount,
  required int paidAmount,
}) {
  if (totalAmount <= 0) return 0;
  return paidAmount.clamp(0, totalAmount).toInt();
}

/// Returns the unpaid portion without allowing negative receivables.
int outstandingReceivableAmount({
  required int totalAmount,
  required int paidAmount,
}) {
  if (totalAmount <= 0) return 0;
  return (totalAmount - paidAmount).clamp(0, totalAmount).toInt();
}

/// Returns the unpaid supplier balance, excluding cancelled purchases.
int outstandingPayableAmount({
  required int totalAmount,
  required int paidAmount,
  bool cancelled = false,
}) {
  if (cancelled || totalAmount <= 0) return 0;
  return (totalAmount - paidAmount).clamp(0, totalAmount).toInt();
}

/// Calculates a proportional refund after allocating the original sale discount.
///
/// BigInt keeps the allocation deterministic for large transaction values and
/// avoids floating-point rounding errors when splitting a discount.
int refundAfterDiscount({
  required int originalSubtotal,
  required int discountAmount,
  required int returnedGross,
}) {
  if (originalSubtotal <= 0 || returnedGross <= 0) return 0;
  final gross = returnedGross.clamp(0, originalSubtotal).toInt();
  final discount = discountAmount.clamp(0, originalSubtotal).toInt();
  final denominator = BigInt.from(originalSubtotal) * BigInt.two;
  final numerator = BigInt.from(discount) * BigInt.from(gross) * BigInt.two +
      BigInt.from(originalSubtotal);
  final allocatedDiscount = (numerator ~/ denominator).toInt();
  return (gross - allocatedDiscount).clamp(0, gross).toInt();
}


/// Computes the remaining balance using the adjusted receivable amount when present.
/// A return may reduce the invoice balance after the original transaction was paid.
int effectiveReceivableBalance({
  required int transactionTotalAmount,
  required int paidAmount,
  int? adjustedOriginalAmount,
  bool cancelled = false,
}) {
  if (cancelled) return 0;
  final amount = adjustedOriginalAmount ?? transactionTotalAmount;
  if (amount <= 0) return 0;
  return (amount - paidAmount).clamp(0, amount).toInt();
}

/// Splits a return refund between reducing the unpaid receivable and cash paid back.
/// Outstanding debt is reduced first; only the excess is a cash refund.
({int receivableReduction, int cashRefund}) allocateReturnRefund({
  required int refundAmount,
  required int receivableBalance,
}) {
  final refund = refundAmount.clamp(0, 1 << 62).toInt();
  final balance = receivableBalance.clamp(0, 1 << 62).toInt();
  final reduction = refund < balance ? refund : balance;
  return (
    receivableReduction: reduction,
    cashRefund: refund - reduction,
  );
}

/// Calculates the additional refund for this return, based on the cumulative
/// returned value. This makes the final refund independent of how many
/// separate partial-return operations were used.
int incrementalRefundAfterDiscount({
  required int originalSubtotal,
  required int discountAmount,
  required int previouslyReturnedGross,
  required int currentReturnedGross,
  required int previouslyRefundedAmount,
}) {
  final cumulativeGross = previouslyReturnedGross + currentReturnedGross;
  final cumulativeEntitlement = refundAfterDiscount(
    originalSubtotal: originalSubtotal,
    discountAmount: discountAmount,
    returnedGross: cumulativeGross,
  );
  return (cumulativeEntitlement - previouslyRefundedAmount)
      .clamp(0, currentReturnedGross)
      .toInt();
}
