import 'package:sqflite/sqflite.dart';

import '../models/enums.dart';
import '../models/product.dart';
import '../models/stock_movement.dart';
import 'database_helper.dart';

/// استثناء يُرمى عند محاولة حذف منتج مرتبط بطلبات نشطة
class ActiveOrdersLinkedException implements Exception {
  final int activeOrderCount;
  ActiveOrdersLinkedException(this.activeOrderCount);

  @override
  String toString() =>
      'لا يمكن حذف هذا المنتج لارتباطه بـ $activeOrderCount طلبات نشطة.';
}

/// عنصر يمثل مقاساً معيناً في قائمة النفاد أو القريب من النفاد
class ProductSizeAlert {
  final Product product;
  final HoodieSize size;
  final int quantity;

  const ProductSizeAlert({
    required this.product,
    required this.size,
    required this.quantity,
  });
}

/// مستودع إدارة المخزون والمنتجات وحركات المخزون باستخدام معاملات SQLite
class InventoryRepository {
  final DatabaseHelper _dbHelper;

  InventoryRepository(this._dbHelper);

  Future<List<Product>> getAllProducts() async {
    final db = await _dbHelper.database;
    final rows = await db.query('products', orderBy: 'updated_at DESC, id DESC');
    return rows.map(Product.fromMap).toList();
  }

  Future<Product?> getProductById(int id) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'products',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Product.fromMap(rows.first);
  }

  /// إضافة منتج جديد وتسجيل كمياته الافتتاحية في سجل حركات المخزون
  Future<int> addProduct(Product product) async {
    final db = await _dbHelper.database;
    final productId = await db.transaction((txn) async {
      final now = DateTime.now();
      final nowIso = now.toIso8601String();
      final syncId = product.syncId ?? DatabaseHelper.newSyncId();
      final toInsert = product.copyWith(
        syncId: syncId,
        createdAt: now,
        updatedAt: now,
      );
      final newId = await txn.insert('products', toInsert.toMap());

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'product',
        entitySyncId: syncId,
        localId: newId,
        action: 'upsert',
        updatedAt: nowIso,
      );

      for (final size in HoodieSize.values) {
        final qty = product.qtyForSize(size);
        if (qty > 0) {
          final movSyncId = DatabaseHelper.newSyncId();
          final movId = await txn.insert('stock_movements', {
            'sync_id': movSyncId,
            'product_id': newId,
            'product_name': product.name,
            'product_color': product.color,
            'size': size.label,
            'quantity_change': qty,
            'type': StockMovementType.addition.dbValue,
            'note': 'رصيد افتتاحي عند إضافة المنتج',
            'order_id': null,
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
      }
      return newId;
    });
    _dbHelper.notifyLocalMutation();
    return productId;
  }

  /// تعديل بيانات المنتج مع تسجيل أي فرق يدوي في الكميات بسجل المخزون
  Future<void> updateProduct(Product updated) async {
    if (updated.id == null) return;
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [updated.id],
        limit: 1,
      );
      if (existingRows.isEmpty) return;
      final old = Product.fromMap(existingRows.first);
      final now = DateTime.now();
      final nowIso = now.toIso8601String();
      final syncId =
          await _dbHelper.ensureSyncId(txn, 'products', updated.id!);

      // إذا تغيرت الصورة المحلية نمسح الرابط السحابي القديم ليتم رفع الجديدة
      final imageChanged = updated.imagePath != old.imagePath;
      final mapToUpdate = updated
          .copyWith(
            syncId: syncId,
            updatedAt: now,
          )
          .toMap();
      if (imageChanged) {
        mapToUpdate['image_url'] = null;
      }

      await txn.update(
        'products',
        mapToUpdate,
        where: 'id = ?',
        whereArgs: [updated.id],
      );

      await _dbHelper.enqueueSync(
        txn,
        entityType: 'product',
        entitySyncId: syncId,
        localId: updated.id,
        action: 'upsert',
        updatedAt: nowIso,
      );

      for (final size in HoodieSize.values) {
        final diff = updated.qtyForSize(size) - old.qtyForSize(size);
        if (diff != 0) {
          final movSyncId = DatabaseHelper.newSyncId();
          final movId = await txn.insert('stock_movements', {
            'sync_id': movSyncId,
            'product_id': updated.id,
            'product_name': updated.name,
            'product_color': updated.color,
            'size': size.label,
            'quantity_change': diff,
            'type': StockMovementType.manualAdjustment.dbValue,
            'note': 'تعديل من شاشة تحرير المنتج',
            'order_id': null,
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
      }
    });
    _dbHelper.notifyLocalMutation();
  }

  /// عدد الطلبات النشطة المرتبطة بمنتج معين
  Future<int> countActiveOrdersForProduct(int productId) async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      '''
      SELECT COUNT(DISTINCT o.id)
      FROM orders o
      INNER JOIN order_items oi ON oi.order_id = o.id
      WHERE oi.product_id = ?
        AND o.status NOT IN (?, ?)
      ''',
      [
        productId,
        OrderStatus.delivered.dbValue,
        OrderStatus.cancelled.dbValue,
      ],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// حذف منتج مع التحقق من عدم ارتباطه بطلبات نشطة
  Future<void> deleteProduct(int productId, {bool force = false}) async {
    final db = await _dbHelper.database;
    if (!force) {
      final activeCount = await countActiveOrdersForProduct(productId);
      if (activeCount > 0) {
        throw ActiveOrdersLinkedException(activeCount);
      }
    }
    await db.transaction((txn) async {
      final nowIso = DateTime.now().toIso8601String();
      final prodRows = await txn.query(
        'products',
        columns: ['sync_id'],
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      final prodSyncId = prodRows.isNotEmpty
          ? prodRows.first['sync_id'] as String?
          : null;

      final movRows = await txn.query(
        'stock_movements',
        columns: ['sync_id'],
        where: 'product_id = ?',
        whereArgs: [productId],
      );

      await txn.delete('products', where: 'id = ?', whereArgs: [productId]);

      if (prodSyncId != null && prodSyncId.isNotEmpty) {
        await _dbHelper.enqueueSync(
          txn,
          entityType: 'product',
          entitySyncId: prodSyncId,
          localId: productId,
          action: 'delete',
          updatedAt: nowIso,
        );
      }
      for (final m in movRows) {
        final mSyncId = m['sync_id'] as String?;
        if (mSyncId != null && mSyncId.isNotEmpty) {
          await _dbHelper.enqueueSync(
            txn,
            entityType: 'stock_movement',
            entitySyncId: mSyncId,
            action: 'delete',
            updatedAt: nowIso,
          );
        }
      }
    });
    _dbHelper.notifyLocalMutation();
  }

  /// زيادة المخزون لمقاس معين مع تسجيل الحركة والملاحظة
  Future<void> addStock({
    required int productId,
    required HoodieSize size,
    required int quantity,
    String note = 'وصول شحنة جديدة',
  }) async {
    if (quantity <= 0) return;
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final product = Product.fromMap(rows.first);
      final prodSyncId =
          await _dbHelper.ensureSyncId(txn, 'products', productId);
      final newQty = product.qtyForSize(size) + quantity;
      final col = Product.columnForSize(size);
      final now = DateTime.now().toIso8601String();

      await txn.update(
        'products',
        {col: newQty, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [productId],
      );
      await _dbHelper.enqueueSync(
        txn,
        entityType: 'product',
        entitySyncId: prodSyncId,
        localId: productId,
        action: 'upsert',
        updatedAt: now,
      );

      final movSyncId = DatabaseHelper.newSyncId();
      final movId = await txn.insert('stock_movements', {
        'sync_id': movSyncId,
        'product_id': productId,
        'product_name': product.name,
        'product_color': product.color,
        'size': size.label,
        'quantity_change': quantity,
        'type': StockMovementType.addition.dbValue,
        'note': note.trim().isEmpty ? 'وصول شحنة جديدة' : note.trim(),
        'order_id': null,
        'created_at': now,
      });
      await _dbHelper.enqueueSync(
        txn,
        entityType: 'stock_movement',
        entitySyncId: movSyncId,
        localId: movId,
        action: 'upsert',
        updatedAt: now,
      );
    });
    _dbHelper.notifyLocalMutation();
  }

  /// تعديل سريع (+ / -) لكمية مقاس معين
  Future<bool> adjustStockQuick({
    required int productId,
    required HoodieSize size,
    required int delta,
    String? customNote,
  }) async {
    if (delta == 0) return false;
    final db = await _dbHelper.database;
    final changed = await db.transaction((txn) async {
      final rows = await txn.query(
        'products',
        where: 'id = ?',
        whereArgs: [productId],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final product = Product.fromMap(rows.first);
      final prodSyncId =
          await _dbHelper.ensureSyncId(txn, 'products', productId);
      final current = product.qtyForSize(size);
      final next = current + delta;

      // منع النزول تحت الصفر في التعديل اليدوي السريع
      if (delta < 0 && current <= 0) return false;
      final clampedNext = next < 0 ? 0 : next;
      final actualDelta = clampedNext - current;
      if (actualDelta == 0) return false;

      final col = Product.columnForSize(size);
      final now = DateTime.now().toIso8601String();

      await txn.update(
        'products',
        {col: clampedNext, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [productId],
      );
      await _dbHelper.enqueueSync(
        txn,
        entityType: 'product',
        entitySyncId: prodSyncId,
        localId: productId,
        action: 'upsert',
        updatedAt: now,
      );

      final movSyncId = DatabaseHelper.newSyncId();
      final movId = await txn.insert('stock_movements', {
        'sync_id': movSyncId,
        'product_id': productId,
        'product_name': product.name,
        'product_color': product.color,
        'size': size.label,
        'quantity_change': actualDelta,
        'type': StockMovementType.manualAdjustment.dbValue,
        'note': customNote ??
            (actualDelta > 0 ? 'زيادة يدوية سريعة' : 'خصم يدوي سريع'),
        'order_id': null,
        'created_at': now,
      });
      await _dbHelper.enqueueSync(
        txn,
        entityType: 'stock_movement',
        entitySyncId: movSyncId,
        localId: movId,
        action: 'upsert',
        updatedAt: now,
      );
      return true;
    });
    if (changed) _dbHelper.notifyLocalMutation();
    return changed;
  }

  /// جلب سجل حركات المخزون مع فلترة اختيارية
  Future<List<StockMovement>> getStockMovements({
    int? productId,
    StockMovementType? type,
  }) async {
    final db = await _dbHelper.database;
    final whereParts = <String>[];
    final args = <dynamic>[];

    if (productId != null) {
      whereParts.add('product_id = ?');
      args.add(productId);
    }
    if (type != null) {
      whereParts.add('type = ?');
      args.add(type.dbValue);
    }

    final rows = await db.query(
      'stock_movements',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(StockMovement.fromMap).toList();
  }

  /// قائمة المقاسات النافدة (كمية <= 0)
  Future<List<ProductSizeAlert>> getSoldOutSizes() async {
    final products = await getAllProducts();
    final alerts = <ProductSizeAlert>[];
    for (final p in products) {
      for (final size in HoodieSize.values) {
        final q = p.qtyForSize(size);
        if (q <= 0) {
          alerts.add(ProductSizeAlert(product: p, size: size, quantity: q));
        }
      }
    }
    return alerts;
  }

  /// قائمة المقاسات القريبة من النفاد (0 < الكمية <= الحد الأدنى)
  Future<List<ProductSizeAlert>> getLowStockSizes(int threshold) async {
    final products = await getAllProducts();
    final alerts = <ProductSizeAlert>[];
    for (final p in products) {
      for (final size in HoodieSize.values) {
        final q = p.qtyForSize(size);
        if (q > 0 && q <= threshold) {
          alerts.add(ProductSizeAlert(product: p, size: size, quantity: q));
        }
      }
    }
    return alerts;
  }
}
