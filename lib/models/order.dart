import 'enums.dart';
import 'order_extra.dart';
import 'order_history.dart';
import 'order_item.dart';
import 'payment.dart';

/// نموذج الطلب الرئيسي
class ShopOrder {
  final int? id;
  final String? syncId;
  final String customerName;
  final String customerPhone;
  final String customerAddress;
  final DateTime orderDate;
  final DateTime expectedDeliveryDate;
  final double totalPrice;
  final double paidAmount;
  final String notes;
  final OrderStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// عدد القطع الإجمالي للعرض السريع في القائمة (يُحسب عند الاستعلام)
  final int totalPieces;

  /// مسار صورة الهودي/التصميم المرفقة بالطلب للعرض السريع في القائمة
  final String? previewImagePath;

  /// رابط الصورة السحابية المرفقة بالطلب (عند المزامنة من جهاز آخر)
  final String? previewImageUrl;

  /// ملخص سريع لقطع الطلب للعرض في بطاقة الطلب
  final String itemsSummary;

  const ShopOrder({
    this.id,
    this.syncId,
    required this.customerName,
    required this.customerPhone,
    this.customerAddress = '',
    required this.orderDate,
    required this.expectedDeliveryDate,
    required this.totalPrice,
    required this.paidAmount,
    this.notes = '',
    this.status = OrderStatus.newOrder,
    required this.createdAt,
    required this.updatedAt,
    this.totalPieces = 0,
    this.previewImagePath,
    this.previewImageUrl,
    this.itemsSummary = '',
  });

  /// أفضل مصدر متاح لصورة الطلب (محلي ثم سحابي)
  String? get bestPreviewImage {
    if (previewImagePath != null && previewImagePath!.trim().isNotEmpty) {
      return previewImagePath;
    }
    if (previewImageUrl != null && previewImageUrl!.trim().isNotEmpty) {
      return previewImageUrl;
    }
    return null;
  }

  /// المبلغ المتبقي على الزبون
  double get remainingBalance => totalPrice - paidAmount;

  /// هل الطلب متأخر عن موعد التسليم؟
  bool get isOverdue {
    if (!status.isActive) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(
      expectedDeliveryDate.year,
      expectedDeliveryDate.month,
      expectedDeliveryDate.day,
    );
    return due.isBefore(today);
  }

  ShopOrder copyWith({
    int? id,
    String? syncId,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    DateTime? orderDate,
    DateTime? expectedDeliveryDate,
    double? totalPrice,
    double? paidAmount,
    String? notes,
    OrderStatus? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? totalPieces,
    String? previewImagePath,
    String? previewImageUrl,
    String? itemsSummary,
  }) {
    return ShopOrder(
      id: id ?? this.id,
      syncId: syncId ?? this.syncId,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      customerAddress: customerAddress ?? this.customerAddress,
      orderDate: orderDate ?? this.orderDate,
      expectedDeliveryDate: expectedDeliveryDate ?? this.expectedDeliveryDate,
      totalPrice: totalPrice ?? this.totalPrice,
      paidAmount: paidAmount ?? this.paidAmount,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      totalPieces: totalPieces ?? this.totalPieces,
      previewImagePath: previewImagePath ?? this.previewImagePath,
      previewImageUrl: previewImageUrl ?? this.previewImageUrl,
      itemsSummary: itemsSummary ?? this.itemsSummary,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (syncId != null) 'sync_id': syncId,
      'customer_name': customerName,
      'customer_phone': customerPhone,
      'customer_address': customerAddress,
      'order_date': orderDate.toIso8601String(),
      'expected_delivery_date': expectedDeliveryDate.toIso8601String(),
      'total_price': totalPrice,
      'paid_amount': paidAmount,
      'notes': notes,
      'status': status.dbValue,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory ShopOrder.fromMap(Map<String, dynamic> map) {
    return ShopOrder(
      id: (map['id'] as num?)?.toInt(),
      syncId: map['sync_id'] as String?,
      customerName: (map['customer_name'] as String?) ?? '',
      customerPhone: (map['customer_phone'] as String?) ?? '',
      customerAddress: (map['customer_address'] as String?) ?? '',
      orderDate: DateTime.parse(map['order_date'] as String),
      expectedDeliveryDate: DateTime.parse(
        map['expected_delivery_date'] as String,
      ),
      totalPrice: (map['total_price'] as num?)?.toDouble() ?? 0,
      paidAmount: (map['paid_amount'] as num?)?.toDouble() ?? 0,
      notes: (map['notes'] as String?) ?? '',
      status: OrderStatus.fromDb(map['status'] as String),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      totalPieces: (map['total_pieces'] as num?)?.toInt() ?? 0,
      previewImagePath: map['preview_image_path'] as String?,
      previewImageUrl: map['preview_image_url'] as String?,
      itemsSummary: (map['items_summary'] as String?) ?? '',
    );
  }
}

/// التفاصيل الكاملة للطلب شاملة القطع والإضافات والدفعات والخط الزمني
class OrderDetails {
  final ShopOrder order;
  final List<OrderItem> items;
  final List<OrderExtra> extras;
  final List<Payment> payments;
  final List<OrderHistoryEntry> history;

  const OrderDetails({
    required this.order,
    required this.items,
    required this.extras,
    required this.payments,
    required this.history,
  });

  double get itemsTotal =>
      items.fold(0.0, (sum, item) => sum + item.lineTotal);

  double get extrasTotal =>
      extras.fold(0.0, (sum, extra) => sum + extra.amount);

  double get totalCost =>
      items.fold(0.0, (sum, item) => sum + item.lineCost);

  double get approximateProfit => (itemsTotal + extrasTotal) - totalCost;

  /// سجل التأجيلات السابقة فقط
  List<OrderHistoryEntry> get postponements => history
      .where((entry) => entry.actionType == OrderHistoryAction.postponed)
      .toList();
}
