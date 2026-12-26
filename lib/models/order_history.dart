import 'enums.dart';

/// نموذج سجل التغييرات للطلب (الخط الزمني والتأجيلات)
class OrderHistoryEntry {
  final int? id;
  final String? syncId;
  final int orderId;
  final OrderHistoryAction actionType;
  final String description;
  final DateTime createdAt;

  const OrderHistoryEntry({
    this.id,
    this.syncId,
    required this.orderId,
    required this.actionType,
    required this.description,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (syncId != null) 'sync_id': syncId,
      'order_id': orderId,
      'action_type': actionType.dbValue,
      'description': description,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory OrderHistoryEntry.fromMap(Map<String, dynamic> map) {
    return OrderHistoryEntry(
      id: (map['id'] as num?)?.toInt(),
      syncId: map['sync_id'] as String?,
      orderId: (map['order_id'] as num).toInt(),
      actionType: OrderHistoryAction.fromDb(map['action_type'] as String),
      description: (map['description'] as String?) ?? '',
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
