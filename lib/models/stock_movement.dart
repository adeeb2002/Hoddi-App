import 'enums.dart';

/// نموذج حركة المخزون (إضافة، خصم، إرجاع، أو تعديل يدوي)
class StockMovement {
  final int? id;
  final String? syncId;
  final int productId;
  final String productName;
  final String productColor;
  final HoodieSize size;
  final int quantityChange; // موجب للإضافة/الإرجاع، سالب للخصم
  final StockMovementType type;
  final String note;
  final int? orderId;
  final DateTime createdAt;

  const StockMovement({
    this.id,
    this.syncId,
    required this.productId,
    required this.productName,
    required this.productColor,
    required this.size,
    required this.quantityChange,
    required this.type,
    required this.note,
    this.orderId,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (syncId != null) 'sync_id': syncId,
      'product_id': productId,
      'product_name': productName,
      'product_color': productColor,
      'size': size.label,
      'quantity_change': quantityChange,
      'type': type.dbValue,
      'note': note,
      'order_id': orderId,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory StockMovement.fromMap(Map<String, dynamic> map) {
    return StockMovement(
      id: (map['id'] as num?)?.toInt(),
      syncId: map['sync_id'] as String?,
      productId: (map['product_id'] as num).toInt(),
      productName: (map['product_name'] as String?) ?? '',
      productColor: (map['product_color'] as String?) ?? '',
      size: HoodieSize.fromString(map['size'] as String),
      quantityChange: (map['quantity_change'] as num).toInt(),
      type: StockMovementType.fromDb(map['type'] as String),
      note: (map['note'] as String?) ?? '',
      orderId: (map['order_id'] as num?)?.toInt(),
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
