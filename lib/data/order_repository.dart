import 'package:sqflite/sqflite.dart';

import '../core/formatters.dart';
import '../models/enums.dart';
import '../models/order.dart';
import '../models/order_extra.dart';
import '../models/order_history.dart';
import '../models/order_item.dart';
import '../models/payment.dart';
import '../models/product.dart';
import 'database_helper.dart';

/// نقص مخزون لمنتج ومقاس محددين عند إنشاء أو تعديل طلب
class StockShortage {
  final int productId;
  final String productName;
  final String productColor;
  final HoodieSize size;
  final int availableQty;
  final int requestedQty;

  const StockShortage({
    required this.productId,
    required this.productName,
    required this.productColor,
    required this.size,
    required this.availableQty,
    required this.requestedQty,
  });
}

/// نقطة بيانات مبيعات شهرية للرسم البياني
class MonthlySalesPoint {
  final int year;
  final int month;
  final double totalSales;

  const MonthlySalesPoint({
    required this.year,
    required this.month,
    required this.totalSales,
  });
}

/// إحصائيات الشاشة الرئيسية (لوحة التحكم)
class DashboardStats {
  final int totalStockPieces;
  final Map<HoodieSize, int> stockBySize;
  final int soldOutSizesCount;
  final int lowStockSizesCount;
  final int activeOrdersCount;
  final double activeOrdersTotal;
  final int awaitingDeliveryCount;
  final int overdueOrdersCount;
  final int postponedOrdersCount;
  final int deliveredOrdersCount;
  final double deliveredOrdersTotal;
  final double allNonCancelledTotal;
  final double outstandingBalances;
  final double deliveredApproximateProfit;
  final List<MonthlySalesPoint> monthlySales;

  const DashboardStats({
    required this.totalStockPieces,
    required this.stockBySize,
    required this.soldOutSizesCount,
    required this.lowStockSizesCount,
    required this.activeOrdersCount,
    required this.activeOrdersTotal,
    required this.awaitingDeliveryCount,
    required this.overdueOrdersCount,
    required this.postponedOrdersCount,
    required this.deliveredOrdersCount,
    required this.deliveredOrdersTotal,
    required this.allNonCancelledTotal,
    required this.outstandingBalances,
    required this.deliveredApproximateProfit,
    required this.monthlySales,
  });
}

/// مفتاح فريد لتجميع الكميات حسب المنتج والمقاس
class _ProductSizeKey {
  final int productId;
  final HoodieSize size;

  const _ProductSizeKey(this.productId, this.size);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ProductSizeKey &&
          productId == other.productId &&
          size == other.size;

  @override
  int get hashCode => Object.hash(productId, size);
}

/// مستودع الطلبات والعمليات المالية والتأجيلات مع معاملات SQLite الآمنة للمخزون
class OrderRepository {
  final DatabaseHelper _dbHelper;

  OrderRepository(this._dbHelper);

  static const String _orderSelectPrefix = '''
      SELECT o.*,
        COALESCE((SELECT SUM(oi.quantity) FROM order_items oi WHERE oi.order_id = o.id), 0) AS total_pieces,
        COALESCE(
          (SELECT oi.design_image_path FROM order_items oi WHERE oi.order_id = o.id AND oi.design_image_path IS NOT NULL AND oi.design_image_path != '' ORDER BY oi.id ASC LIMIT 1),
          (SELECT p.image_path FROM order_items oi INNER JOIN products p ON p.id = oi.product_id WHERE oi.order_id = o.id AND p.image_path IS NOT NULL AND p.image_path != '' ORDER BY oi.id ASC LIMIT 1)
        ) AS preview_image_path,
        COALESCE(
          (SELECT oi.design_image_url FROM order_items oi WHERE oi.order_id = o.id AND oi.design_image_url IS NOT NULL AND oi.design_image_url != '' ORDER BY oi.id ASC LIMIT 1),
          (SELECT p.image_url FROM order_items oi INNER JOIN products p ON p.id = oi.product_id WHERE oi.order_id = o.id AND p.image_url IS NOT NULL AND p.image_url != '' ORDER BY oi.id ASC LIMIT 1)
        ) AS preview_image_url,
        COALESCE(
          (SELECT GROUP_CONCAT(oi.product_name || ' (' || oi.product_color || ' - ' || oi.size || ')', '، ') FROM order_items oi WHERE oi.order_id = o.id),
          ''
        ) AS items_summary
      FROM orders o
  ''';

  /// جلب جميع الطلبات مع مجموع عدد القطع وصورة الهودي المرفقة لكل طلب
  Future<List<ShopOrder>> getAllOrders() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('''
      $_orderSelectPrefix
      ORDER BY o.created_at DESC, o.id DESC
    ''');
    return rows.map(ShopOrder.fromMap).toList();
  }

  /// جلب التفاصيل الكاملة لطلب محدد
  Future<OrderDetails?> getOrderDetails(int orderId) async {
    final db = await _dbHelper.database;
    final orderRows = await db.rawQuery(
      '''
      $_orderSelectPrefix
      WHERE o.id = ?
      LIMIT 1
      ''',
      [orderId],
    );
    if (orderRows.isEmpty) return null;

    final itemsRows = await db.rawQuery(
      '''
      SELECT oi.*, p.image_path AS product_image_path, p.image_url AS product_image_url
      FROM order_items oi
      LEFT JOIN products p ON p.id = oi.product_id
      WHERE oi.order_id = ?
      ORDER BY oi.id ASC
      ''',
      [orderId],
    );
    final extrasRows = await db.query(
      'order_extras',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'created_at ASC, id ASC',
    );
    final paymentsRows = await db.query(
      'payments',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'payment_date DESC, id DESC',
    );
    final historyRows = await db.query(
      'order_history',
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'created_at DESC, id DESC',
    );

    return OrderDetails(
      order: ShopOrder.fromMap(orderRows.first),
      items: itemsRows.map(OrderItem.fromMap).toList(),
      extras: extrasRows.map(OrderExtra.fromMap).toList(),
      payments: paymentsRows.map(Payment.fromMap).toList(),
      history: historyRows.map(OrderHistoryEntry.fromMap).toList(),
    );
  }

  /// التحقق من توفر الكميات المطلوبة في المخزون قبل الحفظ
  /// عند تعديل طلب قائم، يتم احتساب الفرق الصافي فقط مقارنة بكميات الطلب الحالية
  Future<List<StockShortage>> checkStockAvailability(
    List<OrderItem> requestedItems, {
    int? existingOrderId,
  }) async {
    final db = await _dbHelper.database;

    // تجميع المطلوب حسب (productId, size)
    final Map<_ProductSizeKey, int> neededMap = {};
    for (final item in requestedItems) {
      if (item.productId == null) continue;
      final key = _ProductSizeKey(item.productId!, item.size);
      neededMap[key] = (neededMap[key] ?? 0) + item.quantity;
    }

    // طرح الكميات المحجوزة مسبقاً لنفس الطلب إذا كان غير ملغي
    if (existingOrderId != null) {
      final orderRows = await db.query(
        'orders',
        columns: ['status'],
        where: 'id = ?',
        whereArgs: [existingOrderId],
        limit: 1,
      );
      if (orderRows.isNotEmpty) {
        final status = OrderStatus.fromDb(orderRows.first['status'] as String);
        if (status.hasStockDeducted) {
          final existingItemsRows = await db.query(
            'order_items',
            where: 'order_id = ?',
            whereArgs: [existingOrderId],
          );
          for (final row in existingItemsRows) {
            final item = OrderItem.fromMap(row);
            if (item.productId == null) continue;
            final key = _ProductSizeKey(item.productId!, item.size);
            if (neededMap.containsKey(key)) {
              neededMap[key] = neededMap[key]! - item.quantity;
            }
          }
        }
      }
    }

    final shortages = <StockShortage>[];
    for (final entry in neededMap.entries) {
      if (entry.value <= 0) continue;
      final prodRows = await db.query(
        'products',
        where: 'id = ?',
        whereArgs: [entry.key.productId],
        limit: 1,
      );
      if (prodRows.isEmpty) continue;
      final product = Product.fromMap(prodRows.first);
      final available = product.qtyForSize(entry.key.size);
      if (entry.value > available) {
        shortages.add(
          StockShortage(
            productId: product.id!,
            productName: product.name,
            productColor: product.color,
            size: entry.key.size,
            availableQty: available,
            requestedQty: entry.value,
          ),
        );
      }
    }
    return shortages;
  }

  /// 1. إنشاء طلب جديد مع خصم المخزون وتسجيل العربون والخط الزمني في معاملة واحدة
  Future<int> createOrder({
    required String customerName,
    required String customerPhone,
    String customerAddress = '',
    required DateTime orderDate,
    required DateTime expectedDeliveryDate,
    required List<OrderItem> items,
    double initialDeposit = 0,
    String notes = '',
    OrderStatus status = OrderStatus.newOrder,
  }) async {
    final db = await _dbHelper.database;
    final createdId = await db.transaction((txn) async {
      final now = DateTime.now();
      final nowIso = now.toIso8601String();
      final orderSyncId = DatabaseHelper.newSyncId();
      final totalPrice = items.fold<double>(0, (s, i) => s + i.lineTotal);
      final paid = initialDeposit > 0 ? initialDeposit : 0.0;

      final orderId = await txn.insert('orders', {
        'sync_id': orderSyncId,
        'customer_name': customerName.trim(),
        'customer_phone': customerPhone.trim(),
        'customer_address': customerAddress.trim(),
        'order_date': orderDate.toIso8601String(),
        'expected_delivery_date': expectedDeliveryDate.toIso8601String(),
        'total_price': totalPrice,
        'paid_amount': paid,
        'notes': notes.trim(),
        'status': status.dbValue,
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      for (final item in items) {
        // جلب تكلفة المنتج الحالية إذا لم تكن ممررة
        double unitCost = item.unitCost;
        if (unitCost == 0 && item.productId != null) {
          final prodRows = await txn.query(
            'products',
            columns: ['cost_price'],
            where: 'id = ?',
            whereArgs: [item.productId],
            limit: 1,
          );
          if (prodRows.isNotEmpty) {
            unitCost = (prodRows.first['cost_price'] as num).toDouble();
          }
        }

        await txn.insert(
          'order_items',
          item
              .copyWith(
                syncId: item.syncId ?? DatabaseHelper.newSyncId(),
                orderId: orderId,
                unitCost: unitCost,
              )
              .toMap(),
        );

        if (status.hasStockDeducted && item.productId != null) {
          await _applyStockDeltaInTxn(
            txn: txn,
            productId: item.productId!,
            size: item.size,
            delta: -item.quantity,
            movementType: StockMovementType.orderDeduction,
            note: 'خصم طلب #$orderId - ${customerName.trim()}',
            orderId: orderId,
            now: now,
          );
        }
      }

      if (paid > 0) {
        await txn.insert('payments', {
          'sync_id': DatabaseHelper.newSyncId(),
          'order_id': orderId,
          'amount': paid,
          'payment_date': orderDate.toIso8601String(),
          'note': 'عربون عند إنشاء الطلب',
        });
      }

      final summary = paid > 0
          ? 'تم إنشاء الطلب (${items.length} أصناف) مع عربون $paid'
          : 'تم إنشاء الطلب (${items.length} أصناف)';
      await _addHistoryInTxn(
        txn: txn,
        orderId: orderId,
        action: OrderHistoryAction.created,
        description: summary,
        now: now,
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'order',
        entitySyncId: orderSyncId,
        localId: orderId,
        action: 'upsert',
        updatedAt: nowIso,
      );

      return orderId;
    });
    _dbHelper.notifyLocalMutation();
    return createdId;
  }

  /// 2. تعديل طلب قائم وإعادة احتساب المخزون تلقائياً (إرجاع القديم وخصم الجديد بالصافي)
  /// يتيح أيضاً تعديل السعر الإجمالي والدفعات المالية مباشرة عند الحاجة
  Future<void> updateOrder({
    required int orderId,
    required String customerName,
    required String customerPhone,
    String? customerAddress,
    required DateTime orderDate,
    required DateTime expectedDeliveryDate,
    required List<OrderItem> newItems,
    required String notes,
    double? customTotalPrice,
    List<Payment>? updatedPayments,
  }) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final orderRows = await txn.query(
        'orders',
        where: 'id = ?',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) return;
      final existingOrder = ShopOrder.fromMap(orderRows.first);
      final orderSyncId =
          await _dbHelper.ensureSyncId(txn, 'orders', orderId);
      final now = DateTime.now();
      final nowIso = now.toIso8601String();

      final oldItemsRows = await txn.query(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [orderId],
      );
      final oldItems = oldItemsRows.map(OrderItem.fromMap).toList();

      // إذا كان الطلب غير ملغي، نعيد احتساب فرق المخزون الصافي لكل (منتج + مقاس)
      if (existingOrder.status.hasStockDeducted) {
        final Map<_ProductSizeKey, int> deltaMap = {};
        // إرجاع القديم (+)
        for (final oldItem in oldItems) {
          if (oldItem.productId == null) continue;
          final key = _ProductSizeKey(oldItem.productId!, oldItem.size);
          deltaMap[key] = (deltaMap[key] ?? 0) + oldItem.quantity;
        }
        // خصم الجديد (-)
        for (final newItem in newItems) {
          if (newItem.productId == null) continue;
          final key = _ProductSizeKey(newItem.productId!, newItem.size);
          deltaMap[key] = (deltaMap[key] ?? 0) - newItem.quantity;
        }

        for (final entry in deltaMap.entries) {
          if (entry.value == 0) continue;
          await _applyStockDeltaInTxn(
            txn: txn,
            productId: entry.key.productId,
            size: entry.key.size,
            delta: entry.value,
            movementType: StockMovementType.editAdjustment,
            note: entry.value > 0
                ? 'إرجاع مخزون بعد تعديل الطلب #$orderId'
                : 'خصم مخزون بعد تعديل الطلب #$orderId',
            orderId: orderId,
            now: now,
          );
        }
      }

      // استبدال قطع الطلب
      await txn.delete(
        'order_items',
        where: 'order_id = ?',
        whereArgs: [orderId],
      );
      for (final item in newItems) {
        double unitCost = item.unitCost;
        if (unitCost == 0 && item.productId != null) {
          final prodRows = await txn.query(
            'products',
            columns: ['cost_price'],
            where: 'id = ?',
            whereArgs: [item.productId],
            limit: 1,
          );
          if (prodRows.isNotEmpty) {
            unitCost = (prodRows.first['cost_price'] as num).toDouble();
          }
        }
        await txn.insert(
          'order_items',
          item
              .copyWith(
                id: null,
                syncId: item.syncId ?? DatabaseHelper.newSyncId(),
                orderId: orderId,
                unitCost: unitCost,
              )
              .toMap(),
        );
      }

      // تحديث الدفعات المالية إذا تم تعديلها من شاشة تعديل الطلب
      double finalPaidAmount = existingOrder.paidAmount;
      if (updatedPayments != null) {
        await txn.delete(
          'payments',
          where: 'order_id = ?',
          whereArgs: [orderId],
        );
        finalPaidAmount = 0;
        for (final p in updatedPayments) {
          if (p.amount <= 0) continue;
          finalPaidAmount += p.amount;
          await txn.insert('payments', {
            'sync_id': p.syncId ?? DatabaseHelper.newSyncId(),
            'order_id': orderId,
            'amount': p.amount,
            'payment_date': p.paymentDate.toIso8601String(),
            'note': p.note.trim(),
          });
        }
      }

      // إعادة احتساب السعر الإجمالي (أو استخدام السعر المخصص المعدل يدوياً)
      final extrasSumResult = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS total FROM order_extras WHERE order_id = ?',
        [orderId],
      );
      final extrasTotal =
          (extrasSumResult.first['total'] as num?)?.toDouble() ?? 0.0;
      final itemsTotal = newItems.fold<double>(0, (s, i) => s + i.lineTotal);
      final finalTotalPrice = customTotalPrice ?? (itemsTotal + extrasTotal);

      await txn.update(
        'orders',
        {
          'customer_name': customerName.trim(),
          'customer_phone': customerPhone.trim(),
          'customer_address':
              (customerAddress ?? existingOrder.customerAddress).trim(),
          'order_date': orderDate.toIso8601String(),
          'expected_delivery_date': expectedDeliveryDate.toIso8601String(),
          'total_price': finalTotalPrice,
          'paid_amount': finalPaidAmount,
          'notes': notes.trim(),
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      final descParts = <String>[
        'تم تعديل تفاصيل وقطع الطلب وإعادة احتساب المخزون',
      ];
      if (customTotalPrice != null &&
          (customTotalPrice - existingOrder.totalPrice).abs() > 0.009) {
        descParts.add(
          'تعديل السعر إلى ${finalTotalPrice.toStringAsFixed(0)}',
        );
      }
      if (updatedPayments != null &&
          (finalPaidAmount - existingOrder.paidAmount).abs() > 0.009) {
        descParts.add(
          'تعديل الدفعات (المدفوع: ${finalPaidAmount.toStringAsFixed(0)}، المتبقي: ${(finalTotalPrice - finalPaidAmount).toStringAsFixed(0)})',
        );
      }

      await _addHistoryInTxn(
        txn: txn,
        orderId: orderId,
        action: OrderHistoryAction.edited,
        description: descParts.join(' • '),
        now: now,
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'order',
        entitySyncId: orderSyncId,
        localId: orderId,
        action: 'upsert',
        updatedAt: nowIso,
      );
    });
    _dbHelper.notifyLocalMutation();
  }

  /// 3. إضافة قطع جديدة لطلب قائم مع خصم المخزون وتحديث الإجمالي
  Future<void> addItemsToOrder({
    required int orderId,
    required List<OrderItem> newItems,
  }) async {
    if (newItems.isEmpty) return;
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final orderRows = await txn.query(
        'orders',
        where: 'id = ?',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) return;
      final order = ShopOrder.fromMap(orderRows.first);
      final orderSyncId =
          await _dbHelper.ensureSyncId(txn, 'orders', orderId);
      final now = DateTime.now();
      final nowIso = now.toIso8601String();

      double addedTotal = 0;
      int addedPieces = 0;

      for (final item in newItems) {
        double unitCost = item.unitCost;
        if (unitCost == 0 && item.productId != null) {
          final prodRows = await txn.query(
            'products',
            columns: ['cost_price'],
            where: 'id = ?',
            whereArgs: [item.productId],
            limit: 1,
          );
          if (prodRows.isNotEmpty) {
            unitCost = (prodRows.first['cost_price'] as num).toDouble();
          }
        }

        await txn.insert(
          'order_items',
          item
              .copyWith(
                id: null,
                syncId: item.syncId ?? DatabaseHelper.newSyncId(),
                orderId: orderId,
                unitCost: unitCost,
              )
              .toMap(),
        );

        addedTotal += item.lineTotal;
        addedPieces += item.quantity;

        if (order.status.hasStockDeducted && item.productId != null) {
          await _applyStockDeltaInTxn(
            txn: txn,
            productId: item.productId!,
            size: item.size,
            delta: -item.quantity,
            movementType: StockMovementType.orderDeduction,
            note: 'إضافة قطع على الطلب #$orderId',
            orderId: orderId,
            now: now,
          );
        }
      }

      await txn.update(
        'orders',
        {
          'total_price': order.totalPrice + addedTotal,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      await _addHistoryInTxn(
        txn: txn,
        orderId: orderId,
        action: OrderHistoryAction.itemAdded,
        description: 'تمت إضافة $addedPieces قطعة بقيمة $addedTotal',
        now: now,
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'order',
        entitySyncId: orderSyncId,
        localId: orderId,
        action: 'upsert',
        updatedAt: nowIso,
      );
    });
    _dbHelper.notifyLocalMutation();
  }

  /// 4. إضافة مبلغ إضافي على سعر الطلب (مثل تطريز إضافي أو توصيل)
  Future<void> addExtraCharge({
    required int orderId,
    required double amount,
    required String reason,
  }) async {
    if (amount <= 0) return;
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final orderRows = await txn.query(
        'orders',
        where: 'id = ?',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) return;
      final order = ShopOrder.fromMap(orderRows.first);
      final orderSyncId =
          await _dbHelper.ensureSyncId(txn, 'orders', orderId);
      final now = DateTime.now();
      final nowIso = now.toIso8601String();

      await txn.insert('order_extras', {
        'sync_id': DatabaseHelper.newSyncId(),
        'order_id': orderId,
        'amount': amount,
        'reason': reason.trim(),
        'created_at': nowIso,
      });

      await txn.update(
        'orders',
        {
          'total_price': order.totalPrice + amount,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      await _addHistoryInTxn(
        txn: txn,
        orderId: orderId,
        action: OrderHistoryAction.extraAdded,
        description: 'إضافة مبلغ إضافي ($amount) — السبب: ${reason.trim()}',
        now: now,
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'order',
        entitySyncId: orderSyncId,
        localId: orderId,
        action: 'upsert',
        updatedAt: nowIso,
      );
    });
    _dbHelper.notifyLocalMutation();
  }

  /// 5. تسجيل دفعة مالية جديدة على الطلب وتحديث المتبقي
  Future<void> recordPayment({
    required int orderId,
    required double amount,
    required DateTime paymentDate,
    String note = '',
  }) async {
    if (amount <= 0) return;
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final orderRows = await txn.query(
        'orders',
        where: 'id = ?',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) return;
      final order = ShopOrder.fromMap(orderRows.first);
      final orderSyncId =
          await _dbHelper.ensureSyncId(txn, 'orders', orderId);
      final now = DateTime.now();
      final nowIso = now.toIso8601String();

      await txn.insert('payments', {
        'sync_id': DatabaseHelper.newSyncId(),
        'order_id': orderId,
        'amount': amount,
        'payment_date': paymentDate.toIso8601String(),
        'note': note.trim(),
      });

      await txn.update(
        'orders',
        {
          'paid_amount': order.paidAmount + amount,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      final noteSuffix = note.trim().isEmpty ? '' : ' (${note.trim()})';
      await _addHistoryInTxn(
        txn: txn,
        orderId: orderId,
        action: OrderHistoryAction.paymentRecorded,
        description:
            'تسجيل دفعة بقيمة $amount بتاريخ ${AppFormatters.date(paymentDate)}$noteSuffix',
        now: now,
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'order',
        entitySyncId: orderSyncId,
        localId: orderId,
        action: 'upsert',
        updatedAt: nowIso,
      );
    });
    _dbHelper.notifyLocalMutation();
  }

  /// 6. تأجيل الطلب إلى موعد تسليم جديد مع حفظ السبب والتاريخ السابق في السجل
  Future<void> postponeOrder({
    required int orderId,
    required DateTime newDeliveryDate,
    required String reason,
  }) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final orderRows = await txn.query(
        'orders',
        where: 'id = ?',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) return;
      final order = ShopOrder.fromMap(orderRows.first);
      final orderSyncId =
          await _dbHelper.ensureSyncId(txn, 'orders', orderId);
      final now = DateTime.now();
      final nowIso = now.toIso8601String();

      if (!order.status.hasStockDeducted) {
        // في حال إرجاع طلب ملغي إلى مؤجل يتم خصم مخزونه مجدداً
        final itemsRows = await txn.query(
          'order_items',
          where: 'order_id = ?',
          whereArgs: [orderId],
        );
        for (final row in itemsRows) {
          final item = OrderItem.fromMap(row);
          if (item.productId != null) {
            await _applyStockDeltaInTxn(
              txn: txn,
              productId: item.productId!,
              size: item.size,
              delta: -item.quantity,
              movementType: StockMovementType.orderDeduction,
              note: 'إعادة خصم بعد تفعيل الطلب المؤجل #$orderId',
              orderId: orderId,
              now: now,
            );
          }
        }
      }

      await txn.update(
        'orders',
        {
          'expected_delivery_date': newDeliveryDate.toIso8601String(),
          'status': OrderStatus.postponed.dbValue,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      final oldDateStr = AppFormatters.date(order.expectedDeliveryDate);
      final newDateStr = AppFormatters.date(newDeliveryDate);
      await _addHistoryInTxn(
        txn: txn,
        orderId: orderId,
        action: OrderHistoryAction.postponed,
        description:
            'تأجيل الموعد من $oldDateStr إلى $newDateStr — السبب: ${reason.trim()}',
        now: now,
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'order',
        entitySyncId: orderSyncId,
        localId: orderId,
        action: 'upsert',
        updatedAt: nowIso,
      );
    });
    _dbHelper.notifyLocalMutation();
  }

  /// 7. إلغاء الطلب وإرجاع كامل الكميات إلى المخزون تلقائياً
  Future<void> cancelOrder(int orderId, {String reason = ''}) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      await _cancelOrderInTxn(txn, orderId, reason: reason);
    });
    _dbHelper.notifyLocalMutation();
  }

  Future<void> _cancelOrderInTxn(
    Transaction txn,
    int orderId, {
    String reason = '',
  }) async {
    final orderRows = await txn.query(
      'orders',
      where: 'id = ?',
      whereArgs: [orderId],
      limit: 1,
    );
    if (orderRows.isEmpty) return;
    final order = ShopOrder.fromMap(orderRows.first);
    if (order.status == OrderStatus.cancelled) return;
    final orderSyncId = await _dbHelper.ensureSyncId(txn, 'orders', orderId);

    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final itemsRows = await txn.query(
      'order_items',
      where: 'order_id = ?',
      whereArgs: [orderId],
    );

    for (final row in itemsRows) {
      final item = OrderItem.fromMap(row);
      if (item.productId != null) {
        await _applyStockDeltaInTxn(
          txn: txn,
          productId: item.productId!,
          size: item.size,
          delta: item.quantity,
          movementType: StockMovementType.cancellationReturn,
          note: 'إرجاع مخزون بسبب إلغاء الطلب #$orderId',
          orderId: orderId,
          now: now,
        );
      }
    }

    await txn.update(
      'orders',
      {
        'status': OrderStatus.cancelled.dbValue,
        'updated_at': nowIso,
      },
      where: 'id = ?',
      whereArgs: [orderId],
    );

    final reasonText =
        reason.trim().isEmpty ? '' : ' — السبب: ${reason.trim()}';
    await _addHistoryInTxn(
      txn: txn,
      orderId: orderId,
      action: OrderHistoryAction.cancelled,
      description: 'تم إلغاء الطلب وإرجاع القطع إلى المخزون$reasonText',
      now: now,
    );

    await _dbHelper.enqueueSync(
      txn,
      entityType: 'order',
      entitySyncId: orderSyncId,
      localId: orderId,
      action: 'upsert',
      updatedAt: nowIso,
    );
  }

  /// 8. حذف الطلب نهائياً مع إرجاع المخزون إذا لم يكن مسلماً أو ملغياً
  Future<void> deleteOrder(int orderId) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final orderRows = await txn.query(
        'orders',
        where: 'id = ?',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) return;
      final order = ShopOrder.fromMap(orderRows.first);
      final orderSyncId = order.syncId;
      final now = DateTime.now();
      final nowIso = now.toIso8601String();

      if (order.status != OrderStatus.delivered &&
          order.status != OrderStatus.cancelled) {
        final itemsRows = await txn.query(
          'order_items',
          where: 'order_id = ?',
          whereArgs: [orderId],
        );
        for (final row in itemsRows) {
          final item = OrderItem.fromMap(row);
          if (item.productId != null) {
            await _applyStockDeltaInTxn(
              txn: txn,
              productId: item.productId!,
              size: item.size,
              delta: item.quantity,
              movementType: StockMovementType.deletionReturn,
              note: 'إرجاع مخزون بسبب حذف الطلب #$orderId',
              orderId: null,
              now: now,
            );
          }
        }
      }

      await txn.delete('orders', where: 'id = ?', whereArgs: [orderId]);

      if (orderSyncId != null && orderSyncId.isNotEmpty) {
        await _dbHelper.enqueueSync(
          txn,
          entityType: 'order',
          entitySyncId: orderSyncId,
          localId: orderId,
          action: 'delete',
          updatedAt: nowIso,
        );
      }
    });
    _dbHelper.notifyLocalMutation();
  }

  /// 9. تغيير حالة الطلب (مع التعامل التلقائي مع الإلغاء أو فك الإلغاء)
  Future<void> changeStatus(int orderId, OrderStatus newStatus) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      if (newStatus == OrderStatus.cancelled) {
        await _cancelOrderInTxn(txn, orderId);
        return;
      }

      final orderRows = await txn.query(
        'orders',
        where: 'id = ?',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) return;
      final order = ShopOrder.fromMap(orderRows.first);
      if (order.status == newStatus) return;
      final orderSyncId =
          await _dbHelper.ensureSyncId(txn, 'orders', orderId);
      final now = DateTime.now();
      final nowIso = now.toIso8601String();

      // إذا كان الطلب ملغياً سابقاً وتمت إعادته لحالة نشطة أو مسلمة، يتم خصم المخزون مجدداً
      if (!order.status.hasStockDeducted && newStatus.hasStockDeducted) {
        final itemsRows = await txn.query(
          'order_items',
          where: 'order_id = ?',
          whereArgs: [orderId],
        );
        for (final row in itemsRows) {
          final item = OrderItem.fromMap(row);
          if (item.productId != null) {
            await _applyStockDeltaInTxn(
              txn: txn,
              productId: item.productId!,
              size: item.size,
              delta: -item.quantity,
              movementType: StockMovementType.orderDeduction,
              note: 'إعادة خصم مخزون بعد استعادة الطلب #$orderId',
              orderId: orderId,
              now: now,
            );
          }
        }
      }

      await txn.update(
        'orders',
        {
          'status': newStatus.dbValue,
          'updated_at': nowIso,
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      await _addHistoryInTxn(
        txn: txn,
        orderId: orderId,
        action: OrderHistoryAction.statusChanged,
        description:
            'تغيير الحالة من "${order.status.arabicLabel}" إلى "${newStatus.arabicLabel}"',
        now: now,
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'order',
        entitySyncId: orderSyncId,
        localId: orderId,
        action: 'upsert',
        updatedAt: nowIso,
      );
    });
    _dbHelper.notifyLocalMutation();
  }

  /// تطبيق تغيير كمية المخزون لمقاس محدد وتسجيل الحركة داخل نفس المعاملة
  Future<void> _applyStockDeltaInTxn({
    required Transaction txn,
    required int productId,
    required HoodieSize size,
    required int delta,
    required StockMovementType movementType,
    required String note,
    required int? orderId,
    required DateTime now,
  }) async {
    if (delta == 0) return;
    final prodRows = await txn.query(
      'products',
      where: 'id = ?',
      whereArgs: [productId],
      limit: 1,
    );
    if (prodRows.isEmpty) return;
    final product = Product.fromMap(prodRows.first);
    final prodSyncId =
        await _dbHelper.ensureSyncId(txn, 'products', productId);
    final newQty = product.qtyForSize(size) + delta;
    final col = Product.columnForSize(size);
    final nowIso = now.toIso8601String();

    await txn.update(
      'products',
      {col: newQty, 'updated_at': nowIso},
      where: 'id = ?',
      whereArgs: [productId],
    );
    await _dbHelper.enqueueSync(
      txn,
      entityType: 'product',
      entitySyncId: prodSyncId,
      localId: productId,
      action: 'upsert',
      updatedAt: nowIso,
    );

    final movSyncId = DatabaseHelper.newSyncId();
    final movId = await txn.insert('stock_movements', {
      'sync_id': movSyncId,
      'product_id': productId,
      'product_name': product.name,
      'product_color': product.color,
      'size': size.label,
      'quantity_change': delta,
      'type': movementType.dbValue,
      'note': note,
      'order_id': orderId,
      'created_at': nowIso,
    });
    await _dbHelper.enqueueSync(
      txn,
      entityType: 'stock_movement',
      entitySyncId: movSyncId,
      localId: movId,
      action: 'upsert',
      updatedAt: nowIso,
    );
  }

  Future<void> _addHistoryInTxn({
    required Transaction txn,
    required int orderId,
    required OrderHistoryAction action,
    required String description,
    required DateTime now,
  }) async {
    await txn.insert('order_history', {
      'sync_id': DatabaseHelper.newSyncId(),
      'order_id': orderId,
      'action_type': action.dbValue,
      'description': description,
      'created_at': now.toIso8601String(),
    });
  }

  /// حساب إحصائيات لوحة التحكم الشاملة
  Future<DashboardStats> getDashboardStats(int lowStockThreshold) async {
    final db = await _dbHelper.database;

    // 1. إحصائيات المخزون
    final productRows = await db.query('products');
    final products = productRows.map(Product.fromMap).toList();

    final Map<HoodieSize, int> bySize = {
      for (final s in HoodieSize.values) s: 0,
    };
    int totalPieces = 0;
    int soldOutCount = 0;
    int lowCount = 0;

    for (final p in products) {
      for (final s in HoodieSize.values) {
        final q = p.qtyForSize(s);
        final positiveQ = q > 0 ? q : 0;
        bySize[s] = bySize[s]! + positiveQ;
        totalPieces += positiveQ;
        if (q <= 0) {
          soldOutCount++;
        } else if (q <= lowStockThreshold) {
          lowCount++;
        }
      }
    }

    // 2. إحصائيات الطلبات
    final orders = await getAllOrders();
    int activeCount = 0;
    double activeTotal = 0;
    int awaitingCount = 0;
    int overdueCount = 0;
    int postponedCount = 0;
    int deliveredCount = 0;
    double deliveredTotal = 0;
    double allNonCancelledTotal = 0;
    double outstanding = 0;

    final Map<String, double> monthlyMap = {};

    for (final o in orders) {
      if (o.status == OrderStatus.cancelled) continue;

      allNonCancelledTotal += o.totalPrice;
      final rem = o.remainingBalance > 0 ? o.remainingBalance : 0.0;
      outstanding += rem;

      if (o.status.isActive) {
        activeCount++;
        activeTotal += o.totalPrice;
        if (o.status == OrderStatus.readyForDelivery || o.isOverdue) {
          awaitingCount++;
        }
        if (o.isOverdue) {
          overdueCount++;
        }
        if (o.status == OrderStatus.postponed) {
          postponedCount++;
        }
      } else if (o.status == OrderStatus.delivered) {
        deliveredCount++;
        deliveredTotal += o.totalPrice;
      }

      // تجميع المبيعات الشهرية حسب تاريخ الطلب
      final ymKey =
          '${o.orderDate.year}-${o.orderDate.month.toString().padLeft(2, '0')}';
      monthlyMap[ymKey] = (monthlyMap[ymKey] ?? 0) + o.totalPrice;
    }

    // 3. حساب الربح التقريبي للطلبات المسلمة (سعر البيع + الإضافات - التكلفة)
    final deliveredCostRows = await db.rawQuery(
      '''
      SELECT COALESCE(SUM(oi.unit_cost * oi.quantity), 0) AS total_cost
      FROM order_items oi
      INNER JOIN orders o ON o.id = oi.order_id
      WHERE o.status = ?
      ''',
      [OrderStatus.delivered.dbValue],
    );
    final deliveredCost =
        (deliveredCostRows.first['total_cost'] as num?)?.toDouble() ?? 0.0;
    final deliveredProfit = deliveredTotal - deliveredCost;

    // 4. تجهيز آخر 6 أشهر للرسم البياني
    final now = DateTime.now();
    final monthlySales = <MonthlySalesPoint>[];
    for (int i = 5; i >= 0; i--) {
      final dt = DateTime(now.year, now.month - i, 1);
      final key = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
      monthlySales.add(
        MonthlySalesPoint(
          year: dt.year,
          month: dt.month,
          totalSales: monthlyMap[key] ?? 0.0,
        ),
      );
    }

    return DashboardStats(
      totalStockPieces: totalPieces,
      stockBySize: bySize,
      soldOutSizesCount: soldOutCount,
      lowStockSizesCount: lowCount,
      activeOrdersCount: activeCount,
      activeOrdersTotal: activeTotal,
      awaitingDeliveryCount: awaitingCount,
      overdueOrdersCount: overdueCount,
      postponedOrdersCount: postponedCount,
      deliveredOrdersCount: deliveredCount,
      deliveredOrdersTotal: deliveredTotal,
      allNonCancelledTotal: allNonCancelledTotal,
      outstandingBalances: outstanding,
      deliveredApproximateProfit: deliveredProfit,
      monthlySales: monthlySales,
    );
  }
}
