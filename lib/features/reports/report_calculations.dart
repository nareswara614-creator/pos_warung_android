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

/// Calculates a proportional refund after allocating the original sale discount.
int refundAfterDiscount({
  required int originalSubtotal,
  required int discountAmount,
  required int returnedGross,
}) {
  if (originalSubtotal <= 0 || returnedGross <= 0) return 0;
  final gross = returnedGross.clamp(0, originalSubtotal).toInt();
  final discount = discountAmount.clamp(0, originalSubtotal).toInt();
  final allocatedDiscount = (discount * gross / originalSubtotal).round();
  return (gross - allocatedDiscount).clamp(0, gross).toInt();
}
