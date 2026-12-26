/// نموذج دفعة مالية مسجلة على الطلب
class Payment {
  final int? id;
  final String? syncId;
  final int orderId;
  final double amount;
  final DateTime paymentDate;
  final String note;

  const Payment({
    this.id,
    this.syncId,
    required this.orderId,
    required this.amount,
    required this.paymentDate,
    this.note = '',
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (syncId != null) 'sync_id': syncId,
      'order_id': orderId,
      'amount': amount,
      'payment_date': paymentDate.toIso8601String(),
      'note': note,
    };
  }

  factory Payment.fromMap(Map<String, dynamic> map) {
    return Payment(
      id: (map['id'] as num?)?.toInt(),
      syncId: map['sync_id'] as String?,
      orderId: (map['order_id'] as num).toInt(),
      amount: (map['amount'] as num).toDouble(),
      paymentDate: DateTime.parse(map['payment_date'] as String),
      note: (map['note'] as String?) ?? '',
    );
  }
}
