import 'enums.dart';

/// نموذج المنتج (الهودي) مع الكميات حسب كل مقاس
class Product {
  final int? id;
  final String? syncId;
  final String name;
  final String color;
  final String? imagePath;
  final String? imageUrl;
  final double costPrice;
  final double sellingPrice;
  final int qtyS;
  final int qtyM;
  final int qtyL;
  final int qtyXL;
  final int qtyXXL;
  final int qtyXXXL;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Product({
    this.id,
    this.syncId,
    required this.name,
    required this.color,
    this.imagePath,
    this.imageUrl,
    required this.costPrice,
    required this.sellingPrice,
    this.qtyS = 0,
    this.qtyM = 0,
    this.qtyL = 0,
    this.qtyXL = 0,
    this.qtyXXL = 0,
    this.qtyXXXL = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  /// أفضل مصدر متاح للصورة (محلي ثم سحابي)
  String? get bestImageSource {
    if (imagePath != null && imagePath!.trim().isNotEmpty) return imagePath;
    if (imageUrl != null && imageUrl!.trim().isNotEmpty) return imageUrl;
    return null;
  }

  /// إجمالي القطع المتبقية لهذا الموديل
  int get totalQty => qtyS + qtyM + qtyL + qtyXL + qtyXXL + qtyXXXL;

  /// إرجاع الكمية لمقاس محدد
  int qtyForSize(HoodieSize size) {
    switch (size) {
      case HoodieSize.s:
        return qtyS;
      case HoodieSize.m:
        return qtyM;
      case HoodieSize.l:
        return qtyL;
      case HoodieSize.xl:
        return qtyXL;
      case HoodieSize.xxl:
        return qtyXXL;
      case HoodieSize.xxxl:
        return qtyXXXL;
    }
  }

  /// إرجاع خريطة لجميع المقاسات وكمياتها
  Map<HoodieSize, int> get sizeQuantities => {
    HoodieSize.s: qtyS,
    HoodieSize.m: qtyM,
    HoodieSize.l: qtyL,
    HoodieSize.xl: qtyXL,
    HoodieSize.xxl: qtyXXL,
    HoodieSize.xxxl: qtyXXXL,
  };

  /// إنشاء نسخة معدلة لمقاس معين
  Product copyWithSizeQty(HoodieSize size, int newQty) {
    switch (size) {
      case HoodieSize.s:
        return copyWith(qtyS: newQty);
      case HoodieSize.m:
        return copyWith(qtyM: newQty);
      case HoodieSize.l:
        return copyWith(qtyL: newQty);
      case HoodieSize.xl:
        return copyWith(qtyXL: newQty);
      case HoodieSize.xxl:
        return copyWith(qtyXXL: newQty);
      case HoodieSize.xxxl:
        return copyWith(qtyXXXL: newQty);
    }
  }

  /// اسم العمود في قاعدة البيانات حسب المقاس
  static String columnForSize(HoodieSize size) {
    switch (size) {
      case HoodieSize.s:
        return 'qty_s';
      case HoodieSize.m:
        return 'qty_m';
      case HoodieSize.l:
        return 'qty_l';
      case HoodieSize.xl:
        return 'qty_xl';
      case HoodieSize.xxl:
        return 'qty_xxl';
      case HoodieSize.xxxl:
        return 'qty_xxxl';
    }
  }

  Product copyWith({
    int? id,
    String? syncId,
    String? name,
    String? color,
    String? imagePath,
    String? imageUrl,
    bool clearImagePath = false,
    double? costPrice,
    double? sellingPrice,
    int? qtyS,
    int? qtyM,
    int? qtyL,
    int? qtyXL,
    int? qtyXXL,
    int? qtyXXXL,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Product(
      id: id ?? this.id,
      syncId: syncId ?? this.syncId,
      name: name ?? this.name,
      color: color ?? this.color,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      imageUrl: clearImagePath ? null : (imageUrl ?? this.imageUrl),
      costPrice: costPrice ?? this.costPrice,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      qtyS: qtyS ?? this.qtyS,
      qtyM: qtyM ?? this.qtyM,
      qtyL: qtyL ?? this.qtyL,
      qtyXL: qtyXL ?? this.qtyXL,
      qtyXXL: qtyXXL ?? this.qtyXXL,
      qtyXXXL: qtyXXXL ?? this.qtyXXXL,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      if (syncId != null) 'sync_id': syncId,
      'name': name,
      'color': color,
      'image_path': imagePath,
      'image_url': imageUrl,
      'cost_price': costPrice,
      'selling_price': sellingPrice,
      'qty_s': qtyS,
      'qty_m': qtyM,
      'qty_l': qtyL,
      'qty_xl': qtyXL,
      'qty_xxl': qtyXXL,
      'qty_xxxl': qtyXXXL,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  factory Product.fromMap(Map<String, dynamic> map) {
    return Product(
      id: (map['id'] as num?)?.toInt(),
      syncId: map['sync_id'] as String?,
      name: map['name'] as String,
      color: map['color'] as String,
      imagePath: map['image_path'] as String?,
      imageUrl: map['image_url'] as String?,
      costPrice: (map['cost_price'] as num).toDouble(),
      sellingPrice: (map['selling_price'] as num).toDouble(),
      qtyS: (map['qty_s'] as num?)?.toInt() ?? 0,
      qtyM: (map['qty_m'] as num?)?.toInt() ?? 0,
      qtyL: (map['qty_l'] as num?)?.toInt() ?? 0,
      qtyXL: (map['qty_xl'] as num?)?.toInt() ?? 0,
      qtyXXL: (map['qty_xxl'] as num?)?.toInt() ?? 0,
      qtyXXXL: (map['qty_xxxl'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
