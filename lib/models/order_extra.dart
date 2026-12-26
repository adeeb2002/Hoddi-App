/// نموذج مبلغ إضافي على الطلب (مثل تطريز إضافي أو توصيل)
class OrderExtra {
  final int? id;
  final String? syncId;
  final int orderId;
  final double amount;
  final String reason;
  final DateTime createdAt;

  const OrderExtra({
    this.id,
    this.syncId,
    required this.orderId,
    required this.amount,
    required this.reason,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (syncId != null) 'sync_id': syncId,
      'order_id': orderId,
      'amount': amount,
      'reason': reason,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory OrderExtra.fromMap(Map<String, dynamic> map) {
    return OrderExtra(
      id: (map['id'] as num?)?.toInt(),
      syncId: map['sync_id'] as String?,
      orderId: (map['order_id'] as num).toInt(),
      amount: (map['amount'] as num).toDouble(),
      reason: (map['reason'] as String?) ?? '',
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
