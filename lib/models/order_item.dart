import 'enums.dart';

/// نموذج قطعة داخل الطلب (هودي + مقاس + كمية + وصف التطريز + صورة اختيارية + سعر الوحدة)
class OrderItem {
  final int? id;
  final String? syncId;
  final int? orderId;
  final int? productId;
  final String productName;
  final String productColor;
  final HoodieSize size;
  final int quantity;
  final String embroideryDescription;
  final String? designImagePath;
  final String? designImageUrl;
  final String? productImagePath;
  final String? productImageUrl;
  final double unitPrice;
  final double unitCost;

  const OrderItem({
    this.id,
    this.syncId,
    this.orderId,
    required this.productId,
    required this.productName,
    required this.productColor,
    required this.size,
    required this.quantity,
    this.embroideryDescription = '',
    this.designImagePath,
    this.designImageUrl,
    this.productImagePath,
    this.productImageUrl,
    required this.unitPrice,
    this.unitCost = 0,
  });

  /// أفضل صورة متاحة للعرض (صورة التصميم المرفقة، أو صورة الهودي نفسه)
  String? get bestDisplayImage {
    for (final candidate in [
      designImagePath,
      designImageUrl,
      productImagePath,
      productImageUrl,
    ]) {
      if (candidate != null && candidate.trim().isNotEmpty) {
        return candidate;
      }
    }
    return null;
  }

  /// المجموع الفرعي للقطعة
  double get lineTotal => unitPrice * quantity;

  /// التكلفة الفرعية للقطعة
  double get lineCost => unitCost * quantity;

  OrderItem copyWith({
    int? id,
    String? syncId,
    int? orderId,
    int? productId,
    String? productName,
    String? productColor,
    HoodieSize? size,
    int? quantity,
    String? embroideryDescription,
    String? designImagePath,
    String? designImageUrl,
    String? productImagePath,
    String? productImageUrl,
    bool clearDesignImage = false,
    double? unitPrice,
    double? unitCost,
  }) {
    return OrderItem(
      id: id ?? this.id,
      syncId: syncId ?? this.syncId,
      orderId: orderId ?? this.orderId,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      productColor: productColor ?? this.productColor,
      size: size ?? this.size,
      quantity: quantity ?? this.quantity,
      embroideryDescription:
          embroideryDescription ?? this.embroideryDescription,
      designImagePath: clearDesignImage
          ? null
          : (designImagePath ?? this.designImagePath),
      designImageUrl: clearDesignImage
          ? null
          : (designImageUrl ?? this.designImageUrl),
      productImagePath: productImagePath ?? this.productImagePath,
      productImageUrl: productImageUrl ?? this.productImageUrl,
      unitPrice: unitPrice ?? this.unitPrice,
      unitCost: unitCost ?? this.unitCost,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (syncId != null) 'sync_id': syncId,
      if (orderId != null) 'order_id': orderId,
      'product_id': productId,
      'product_name': productName,
      'product_color': productColor,
      'size': size.label,
      'quantity': quantity,
      'embroidery_description': embroideryDescription,
      'design_image_path': designImagePath,
      'design_image_url': designImageUrl,
      'unit_price': unitPrice,
      'unit_cost': unitCost,
    };
  }

  factory OrderItem.fromMap(Map<String, dynamic> map) {
    return OrderItem(
      id: (map['id'] as num?)?.toInt(),
      syncId: map['sync_id'] as String?,
      orderId: (map['order_id'] as num?)?.toInt(),
      productId: (map['product_id'] as num?)?.toInt(),
      productName: (map['product_name'] as String?) ?? '',
      productColor: (map['product_color'] as String?) ?? '',
      size: HoodieSize.fromString(map['size'] as String),
      quantity: (map['quantity'] as num).toInt(),
      embroideryDescription:
          (map['embroidery_description'] as String?) ?? '',
      designImagePath: map['design_image_path'] as String?,
      designImageUrl: map['design_image_url'] as String?,
      productImagePath: map['product_image_path'] as String?,
      productImageUrl: map['product_image_url'] as String?,
      unitPrice: (map['unit_price'] as num).toDouble(),
      unitCost: (map['unit_cost'] as num?)?.toDouble() ?? 0,
    );
  }
}
