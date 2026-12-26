// التعدادات الأساسية للتطبيق (المقاسات، حالات الطلب، أنواع حركات المخزون، وسجل الطلب)

/// مقاسات الهوديز المتوفرة
enum HoodieSize {
  s('S'),
  m('M'),
  l('L'),
  xl('XL'),
  xxl('XXL'),
  xxxl('XXXL');

  final String label;
  const HoodieSize(this.label);

  static HoodieSize fromString(String value) {
    return HoodieSize.values.firstWhere(
      (e) => e.label.toUpperCase() == value.trim().toUpperCase(),
      orElse: () => HoodieSize.m,
    );
  }
}

/// أنواع حركات المخزون
enum StockMovementType {
  addition('addition', 'إضافة مخزون'),
  orderDeduction('order_deduction', 'خصم طلب'),
  cancellationReturn('cancellation_return', 'إرجاع بسبب إلغاء'),
  editAdjustment('edit_adjustment', 'تعديل طلب'),
  deletionReturn('deletion_return', 'إرجاع بسبب حذف'),
  manualAdjustment('manual_adjustment', 'تعديل يدوي');

  final String dbValue;
  final String arabicLabel;
  const StockMovementType(this.dbValue, this.arabicLabel);

  static StockMovementType fromDb(String value) {
    return StockMovementType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => StockMovementType.manualAdjustment,
    );
  }
}

/// حالات الطلب
enum OrderStatus {
  newOrder('new', 'جديد'),
  inEmbroidery('in_embroidery', 'قيد التطريز'),
  readyForDelivery('ready_for_delivery', 'جاهز للتسليم'),
  delivered('delivered', 'تم التسليم'),
  postponed('postponed', 'مؤجل'),
  cancelled('cancelled', 'ملغي');

  final String dbValue;
  final String arabicLabel;
  const OrderStatus(this.dbValue, this.arabicLabel);

  /// هل الطلب نشط (غير مسلم وغير ملغي)
  bool get isActive =>
      this != OrderStatus.delivered && this != OrderStatus.cancelled;

  /// هل تم خصم مخزونه (أي غير ملغي)
  bool get hasStockDeducted => this != OrderStatus.cancelled;

  static OrderStatus fromDb(String value) {
    return OrderStatus.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => OrderStatus.newOrder,
    );
  }
}

/// أنواع الأحداث في سجل تاريخ الطلب
enum OrderHistoryAction {
  created('created', 'إنشاء الطلب'),
  edited('edited', 'تعديل الطلب'),
  itemAdded('item_added', 'إضافة قطع'),
  extraAdded('extra_added', 'إضافة مبلغ إضافي'),
  paymentRecorded('payment_recorded', 'تسجيل دفعة'),
  postponed('postponed', 'تأجيل الطلب'),
  statusChanged('status_changed', 'تغيير الحالة'),
  cancelled('cancelled', 'إلغاء الطلب');

  final String dbValue;
  final String arabicLabel;
  const OrderHistoryAction(this.dbValue, this.arabicLabel);

  static OrderHistoryAction fromDb(String value) {
    return OrderHistoryAction.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => OrderHistoryAction.edited,
    );
  }
}
