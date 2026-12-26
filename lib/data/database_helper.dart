import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/enums.dart';

/// مساعد قاعدة البيانات المحلية SQLite (الجداول السبعة + طابور المزامنة السحابية)
class DatabaseHelper {
  static const String _dbName = 'hoodie_shop.db';
  static const int _dbVersion = 3;
  static const Uuid _uuid = Uuid();

  Database? _database;
  Future<Database>? _initFuture;
  final String? customPath;
  final bool seedOnInit;

  /// يتم استدعاؤه بعد أي تعديل محلي لتحفيز المزامنة التلقائية إن توفر إنترنت
  void Function()? onLocalDataMutated;

  DatabaseHelper({this.customPath, this.seedOnInit = true});

  /// توليد معرف مزامنة فريد عالمياً UUID v4
  static String newSyncId() => _uuid.v4();

  /// مُنشئ خاص بالاختبارات لإنشاء قاعدة بيانات معزولة بدون بيانات أولية إلا إذا طُلبت
  factory DatabaseHelper.forTesting({
    String path = inMemoryDatabasePath,
    bool seedOnInit = false,
  }) {
    return DatabaseHelper(customPath: path, seedOnInit: seedOnInit);
  }

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    _initFuture ??= _initDatabase();
    try {
      _database = await _initFuture!;
      return _database!;
    } catch (e) {
      _initFuture = null;
      rethrow;
    }
  }

  Future<Database> _initDatabase() async {
    final String path;
    if (customPath != null) {
      path = customPath!;
    } else {
      final dbDir = await getDatabasesPath();
      path = p.join(dbDir, _dbName);
    }

    final db = await openDatabase(
      path,
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );

    if (seedOnInit) {
      await seedDataIfEmpty(db);
    }
    return db;
  }

  Future<void> _onCreate(Database db, int version) async {
    // 1. جدول المنتجات (الهوديز)
    await db.execute('''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT,
        name TEXT NOT NULL,
        color TEXT NOT NULL,
        image_path TEXT,
        image_url TEXT,
        cost_price REAL NOT NULL,
        selling_price REAL NOT NULL,
        qty_s INTEGER NOT NULL DEFAULT 0,
        qty_m INTEGER NOT NULL DEFAULT 0,
        qty_l INTEGER NOT NULL DEFAULT 0,
        qty_xl INTEGER NOT NULL DEFAULT 0,
        qty_xxl INTEGER NOT NULL DEFAULT 0,
        qty_xxxl INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 2. جدول حركات المخزون
    await db.execute('''
      CREATE TABLE stock_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL,
        product_color TEXT NOT NULL,
        size TEXT NOT NULL,
        quantity_change INTEGER NOT NULL,
        type TEXT NOT NULL,
        note TEXT NOT NULL,
        order_id INTEGER,
        created_at TEXT NOT NULL,
        FOREIGN KEY (product_id) REFERENCES products (id) ON DELETE CASCADE
      )
    ''');

    // 3. جدول الطلبات
    await db.execute('''
      CREATE TABLE orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT,
        customer_name TEXT NOT NULL,
        customer_phone TEXT NOT NULL,
        customer_address TEXT NOT NULL DEFAULT '',
        order_date TEXT NOT NULL,
        expected_delivery_date TEXT NOT NULL,
        total_price REAL NOT NULL DEFAULT 0,
        paid_amount REAL NOT NULL DEFAULT 0,
        notes TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 4. جدول قطع الطلب
    await db.execute('''
      CREATE TABLE order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT,
        order_id INTEGER NOT NULL,
        product_id INTEGER,
        product_name TEXT NOT NULL,
        product_color TEXT NOT NULL,
        size TEXT NOT NULL,
        quantity INTEGER NOT NULL,
        embroidery_description TEXT NOT NULL DEFAULT '',
        design_image_path TEXT,
        design_image_url TEXT,
        unit_price REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
        FOREIGN KEY (product_id) REFERENCES products (id) ON DELETE SET NULL
      )
    ''');

    // 5. جدول المبالغ الإضافية على الطلب
    await db.execute('''
      CREATE TABLE order_extras (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT,
        order_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        reason TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
      )
    ''');

    // 6. جدول الدفعات المالية للطلب
    await db.execute('''
      CREATE TABLE payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT,
        order_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        payment_date TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
      )
    ''');

    // 7. جدول الخط الزمني وسجل التغييرات للطلب
    await db.execute('''
      CREATE TABLE order_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT,
        order_id INTEGER NOT NULL,
        action_type TEXT NOT NULL,
        description TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
      )
    ''');

    // 8. جدول طابور المزامنة السحابية التلقائية (Outbox)
    await db.execute('''
      CREATE TABLE sync_outbox (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_type TEXT NOT NULL,
        entity_sync_id TEXT NOT NULL,
        local_id INTEGER,
        action TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        UNIQUE(entity_type, entity_sync_id)
      )
    ''');

    // فهارس لتسريع الاستعلامات والمزامنة
    await db.execute(
      'CREATE INDEX idx_order_items_order_id ON order_items(order_id)',
    );
    await db.execute(
      'CREATE INDEX idx_order_items_product_id ON order_items(product_id)',
    );
    await db.execute(
      'CREATE INDEX idx_stock_movements_product_id ON stock_movements(product_id)',
    );
    await db.execute('CREATE INDEX idx_orders_status ON orders(status)');
    await db.execute('CREATE INDEX idx_products_sync_id ON products(sync_id)');
    await db.execute('CREATE INDEX idx_orders_sync_id ON orders(sync_id)');
    await db.execute(
      'CREATE INDEX idx_stock_movements_sync_id ON stock_movements(sync_id)',
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _addColumnIfMissing(db, 'products', 'sync_id TEXT');
      await _addColumnIfMissing(db, 'products', 'image_url TEXT');
      await _addColumnIfMissing(db, 'stock_movements', 'sync_id TEXT');
      await _addColumnIfMissing(db, 'orders', 'sync_id TEXT');
      await _addColumnIfMissing(
        db,
        'orders',
        "customer_address TEXT NOT NULL DEFAULT ''",
      );
      await _addColumnIfMissing(db, 'order_items', 'sync_id TEXT');
      await _addColumnIfMissing(db, 'order_items', 'design_image_url TEXT');
      await _addColumnIfMissing(db, 'order_extras', 'sync_id TEXT');
      await _addColumnIfMissing(db, 'payments', 'sync_id TEXT');
      await _addColumnIfMissing(db, 'order_history', 'sync_id TEXT');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS sync_outbox (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          entity_type TEXT NOT NULL,
          entity_sync_id TEXT NOT NULL,
          local_id INTEGER,
          action TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          UNIQUE(entity_type, entity_sync_id)
        )
      ''');

      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_products_sync_id ON products(sync_id)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_orders_sync_id ON orders(sync_id)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_stock_movements_sync_id ON stock_movements(sync_id)',
      );

      // تعيين sync_id لجميع السجلات القديمة وإضافتها لطابور المزامنة
      await _backfillSyncIds(db);
    }
    if (oldVersion < 3) {
      await _addColumnIfMissing(
        db,
        'products',
        'qty_xxxl INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String columnDef,
  ) async {
    final colName = columnDef.split(' ').first;
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final exists = info.any((row) => row['name'] == colName);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $columnDef');
    }
  }

  Future<void> _backfillSyncIds(Database db) async {
    final nowIso = DateTime.now().toIso8601String();
    for (final table in [
      'products',
      'stock_movements',
      'orders',
      'order_items',
      'order_extras',
      'payments',
      'order_history',
    ]) {
      final rows = await db.query(
        table,
        where: "sync_id IS NULL OR sync_id = ''",
      );
      for (final row in rows) {
        final sid = newSyncId();
        final id = row['id'] as int;
        await db.update(table, {'sync_id': sid}, where: 'id = ?', whereArgs: [id]);
        if (table == 'products') {
          await enqueueSync(
            db,
            entityType: 'product',
            entitySyncId: sid,
            localId: id,
            action: 'upsert',
            updatedAt: (row['updated_at'] as String?) ?? nowIso,
          );
        } else if (table == 'orders') {
          await enqueueSync(
            db,
            entityType: 'order',
            entitySyncId: sid,
            localId: id,
            action: 'upsert',
            updatedAt: (row['updated_at'] as String?) ?? nowIso,
          );
        } else if (table == 'stock_movements') {
          await enqueueSync(
            db,
            entityType: 'stock_movement',
            entitySyncId: sid,
            localId: id,
            action: 'upsert',
            updatedAt: (row['created_at'] as String?) ?? nowIso,
          );
        }
      }
    }
  }

  /// إضافة أو تحديث عنصر في طابور المزامنة السحابية التلقائية
  Future<void> enqueueSync(
    DatabaseExecutor db, {
    required String entityType,
    required String entitySyncId,
    int? localId,
    required String action,
    String? updatedAt,
  }) async {
    await db.insert(
      'sync_outbox',
      {
        'entity_type': entityType,
        'entity_sync_id': entitySyncId,
        'local_id': localId,
        'action': action,
        'updated_at': updatedAt ?? DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// جلب sync_id لسجل محلي وإنشاؤه إذا لم يكن موجوداً
  Future<String> ensureSyncId(
    DatabaseExecutor db,
    String table,
    int localId,
  ) async {
    final rows = await db.query(
      table,
      columns: ['sync_id'],
      where: 'id = ?',
      whereArgs: [localId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      final existing = rows.first['sync_id'] as String?;
      if (existing != null && existing.isNotEmpty) return existing;
    }
    final sid = newSyncId();
    await db.update(table, {'sync_id': sid}, where: 'id = ?', whereArgs: [localId]);
    return sid;
  }

  /// عدد التعديلات المحلية التي بانتظار المزامنة عند توفر الإنترنت
  Future<int> getPendingSyncCount() async {
    final db = await database;
    return Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM sync_outbox'),
        ) ??
        0;
  }

  /// إشعار المستمعين بوجود تعديل محلي جديد
  void notifyLocalMutation() {
    onLocalDataMutated?.call();
  }

  /// تعبئة بيانات أولية تجريبية عند فتح التطبيق لأول مرة
  Future<void> seedDataIfEmpty(Database db) async {
    final prodCount = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM products'),
        ) ??
        0;
    final orderCount = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM orders'),
        ) ??
        0;

    if (prodCount > 0 || orderCount > 0) return;

    final now = DateTime.now();

    await db.transaction((txn) async {
      // إضافة منتجات (هوديز) متنوعة
      final p1Id = await txn.insert('products', {
        'name': 'هودي قطن ثقيل أوفرسايز',
        'color': 'أسود',
        'image_path': null,
        'cost_price': 65.0,
        'selling_price': 130.0,
        'qty_s': 4,
        'qty_m': 8,
        'qty_l': 2, // منخفض
        'qty_xl': 0, // نافد
        'qty_xxl': 5,
        'qty_xxxl': 2,
        'created_at': now.subtract(const Duration(days: 20)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      final p2Id = await txn.insert('products', {
        'name': 'هودي قطن ثقيل أوفرسايز',
        'color': 'بيج',
        'image_path': null,
        'cost_price': 65.0,
        'selling_price': 130.0,
        'qty_s': 6,
        'qty_m': 3, // منخفض عند الحد
        'qty_l': 7,
        'qty_xl': 4,
        'qty_xxl': 0, // نافد
        'qty_xxxl': 0, // نافد
        'created_at': now.subtract(const Duration(days: 18)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      final p3Id = await txn.insert('products', {
        'name': 'هودي كلاسيك مبطن فليس',
        'color': 'كحلي',
        'image_path': null,
        'cost_price': 55.0,
        'selling_price': 115.0,
        'qty_s': 5,
        'qty_m': 6,
        'qty_l': 9,
        'qty_xl': 2, // منخفض
        'qty_xxl': 1, // منخفض
        'qty_xxxl': 1, // منخفض
        'created_at': now.subtract(const Duration(days: 15)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      final p4Id = await txn.insert('products', {
        'name': 'هودي بسحاب (زيب هودي)',
        'color': 'رمادي',
        'image_path': null,
        'cost_price': 70.0,
        'selling_price': 145.0,
        'qty_s': 0, // نافد
        'qty_m': 5,
        'qty_l': 4,
        'qty_xl': 6,
        'qty_xxl': 3,
        'qty_xxxl': 2,
        'created_at': now.subtract(const Duration(days: 10)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      final p5Id = await txn.insert('products', {
        'name': 'هودي قطن فاخر',
        'color': 'زيتي',
        'image_path': null,
        'cost_price': 68.0,
        'selling_price': 135.0,
        'qty_s': 3,
        'qty_m': 7,
        'qty_l': 5,
        'qty_xl': 4,
        'qty_xxl': 2,
        'qty_xxxl': 1,
        'created_at': now.subtract(const Duration(days: 7)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      });

      // حركات مخزون أولية
      await txn.insert('stock_movements', {
        'product_id': p1Id,
        'product_name': 'هودي قطن ثقيل أوفرسايز',
        'product_color': 'أسود',
        'size': 'M',
        'quantity_change': 10,
        'type': StockMovementType.addition.dbValue,
        'note': 'وصول شحنة افتتاحية',
        'order_id': null,
        'created_at': now.subtract(const Duration(days: 20)).toIso8601String(),
      });
      await txn.insert('stock_movements', {
        'product_id': p2Id,
        'product_name': 'هودي قطن ثقيل أوفرسايز',
        'product_color': 'بيج',
        'size': 'L',
        'quantity_change': 8,
        'type': StockMovementType.addition.dbValue,
        'note': 'وصول شحنة جديدة',
        'order_id': null,
        'created_at': now.subtract(const Duration(days: 18)).toIso8601String(),
      });

      // طلب 1: قيد التطريز (متأخر ليظهر باللون الأحمر في الطلبات المستحقة)
      final o1Id = await txn.insert('orders', {
        'customer_name': 'أحمد خالد',
        'customer_phone': '0599123456',
        'customer_address': 'غزة - الرمال - شارع عمر المختار',
        'order_date': now.subtract(const Duration(days: 5)).toIso8601String(),
        'expected_delivery_date':
            now.subtract(const Duration(days: 1)).toIso8601String(),
        'total_price': 280.0,
        'paid_amount': 100.0,
        'notes': 'تطريز على الصدر والكم الأيمن',
        'status': OrderStatus.inEmbroidery.dbValue,
        'created_at': now.subtract(const Duration(days: 5)).toIso8601String(),
        'updated_at': now.subtract(const Duration(days: 4)).toIso8601String(),
      });
      await txn.insert('order_items', {
        'order_id': o1Id,
        'product_id': p1Id,
        'product_name': 'هودي قطن ثقيل أوفرسايز',
        'product_color': 'أسود',
        'size': 'L',
        'quantity': 2,
        'embroidery_description': 'شعار التاج الذهبي على الصدر + تاريخ على الكم',
        'design_image_path': null,
        'unit_price': 130.0,
        'unit_cost': 65.0,
      });
      await txn.insert('order_extras', {
        'order_id': o1Id,
        'amount': 20.0,
        'reason': 'تطريز إضافي على الكم',
        'created_at': now.subtract(const Duration(days: 4)).toIso8601String(),
      });
      await txn.insert('payments', {
        'order_id': o1Id,
        'amount': 100.0,
        'payment_date': now.subtract(const Duration(days: 5)).toIso8601String(),
        'note': 'عربون عند الطلب',
      });
      await txn.insert('order_history', {
        'order_id': o1Id,
        'action_type': OrderHistoryAction.created.dbValue,
        'description': 'تم إنشاء الطلب مع دفعة عربون 100',
        'created_at': now.subtract(const Duration(days: 5)).toIso8601String(),
      });
      await txn.insert('order_history', {
        'order_id': o1Id,
        'action_type': OrderHistoryAction.statusChanged.dbValue,
        'description': 'تم تغيير الحالة من جديد إلى قيد التطريز',
        'created_at': now.subtract(const Duration(days: 4)).toIso8601String(),
      });

      // طلب 2: جاهز للتسليم
      final o2Id = await txn.insert('orders', {
        'customer_name': 'سارة محمود',
        'customer_phone': '0598765432',
        'customer_address': 'خانيونس - البلد - قرب المسجد الكبير',
        'order_date': now.subtract(const Duration(days: 3)).toIso8601String(),
        'expected_delivery_date':
            now.add(const Duration(days: 1)).toIso8601String(),
        'total_price': 145.0,
        'paid_amount': 50.0,
        'notes': 'تغليف هدية',
        'status': OrderStatus.readyForDelivery.dbValue,
        'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      });
      await txn.insert('order_items', {
        'order_id': o2Id,
        'product_id': p4Id,
        'product_name': 'هودي بسحاب (زيب هودي)',
        'product_color': 'رمادي',
        'size': 'M',
        'quantity': 1,
        'embroidery_description': 'حرف S مع فراشة صغيرة باللون الوردي',
        'design_image_path': null,
        'unit_price': 145.0,
        'unit_cost': 70.0,
      });
      await txn.insert('payments', {
        'order_id': o2Id,
        'amount': 50.0,
        'payment_date': now.subtract(const Duration(days: 3)).toIso8601String(),
        'note': 'عربون أولي',
      });
      await txn.insert('order_history', {
        'order_id': o2Id,
        'action_type': OrderHistoryAction.created.dbValue,
        'description': 'تم إنشاء الطلب',
        'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
      });

      // طلب 3: مؤجل
      final o3Id = await txn.insert('orders', {
        'customer_name': 'يوسف عمر',
        'customer_phone': '0569112233',
        'customer_address': 'دير البلح - الشارع العام',
        'order_date': now.subtract(const Duration(days: 4)).toIso8601String(),
        'expected_delivery_date':
            now.add(const Duration(days: 5)).toIso8601String(),
        'total_price': 245.0,
        'paid_amount': 120.0,
        'notes': 'الزبون مسافر وطلب التأجيل',
        'status': OrderStatus.postponed.dbValue,
        'created_at': now.subtract(const Duration(days: 4)).toIso8601String(),
        'updated_at': now.subtract(const Duration(days: 1)).toIso8601String(),
      });
      await txn.insert('order_items', {
        'order_id': o3Id,
        'product_id': p2Id,
        'product_name': 'هودي قطن ثقيل أوفرسايز',
        'product_color': 'بيج',
        'size': 'L',
        'quantity': 1,
        'embroidery_description': 'عبارة خط عربي على الظهر',
        'design_image_path': null,
        'unit_price': 130.0,
        'unit_cost': 65.0,
      });
      await txn.insert('order_items', {
        'order_id': o3Id,
        'product_id': p3Id,
        'product_name': 'هودي كلاسيك مبطن فليس',
        'product_color': 'كحلي',
        'size': 'M',
        'quantity': 1,
        'embroidery_description': 'تطريز اسم يوسف على الصدر',
        'design_image_path': null,
        'unit_price': 115.0,
        'unit_cost': 55.0,
      });
      await txn.insert('payments', {
        'order_id': o3Id,
        'amount': 120.0,
        'payment_date': now.subtract(const Duration(days: 4)).toIso8601String(),
        'note': 'دفعة أولى',
      });
      await txn.insert('order_history', {
        'order_id': o3Id,
        'action_type': OrderHistoryAction.created.dbValue,
        'description': 'تم إنشاء الطلب',
        'created_at': now.subtract(const Duration(days: 4)).toIso8601String(),
      });
      await txn.insert('order_history', {
        'order_id': o3Id,
        'action_type': OrderHistoryAction.postponed.dbValue,
        'description': 'تأجيل التسليم لمدة 5 أيام — السبب: بناءً على طلب الزبون للسفر',
        'created_at': now.subtract(const Duration(days: 1)).toIso8601String(),
      });

      // طلب 4: تم التسليم (الشهر الحالي)
      final o4Id = await txn.insert('orders', {
        'customer_name': 'لينا حسن',
        'customer_phone': '0597554433',
        'customer_address': 'النصيرات - السوق',
        'order_date': now.subtract(const Duration(days: 12)).toIso8601String(),
        'expected_delivery_date':
            now.subtract(const Duration(days: 8)).toIso8601String(),
        'total_price': 270.0,
        'paid_amount': 270.0,
        'notes': '',
        'status': OrderStatus.delivered.dbValue,
        'created_at': now.subtract(const Duration(days: 12)).toIso8601String(),
        'updated_at': now.subtract(const Duration(days: 8)).toIso8601String(),
      });
      await txn.insert('order_items', {
        'order_id': o4Id,
        'product_id': p5Id,
        'product_name': 'هودي قطن فاخر',
        'product_color': 'زيتي',
        'size': 'M',
        'quantity': 2,
        'embroidery_description': 'تطريز وردة بسيطة',
        'design_image_path': null,
        'unit_price': 135.0,
        'unit_cost': 68.0,
      });
      await txn.insert('payments', {
        'order_id': o4Id,
        'amount': 270.0,
        'payment_date': now.subtract(const Duration(days: 8)).toIso8601String(),
        'note': 'دفع كامل عند الاستلام',
      });
      await txn.insert('order_history', {
        'order_id': o4Id,
        'action_type': OrderHistoryAction.created.dbValue,
        'description': 'تم إنشاء الطلب',
        'created_at': now.subtract(const Duration(days: 12)).toIso8601String(),
      });
      await txn.insert('order_history', {
        'order_id': o4Id,
        'action_type': OrderHistoryAction.statusChanged.dbValue,
        'description': 'تم تغيير الحالة إلى تم التسليم',
        'created_at': now.subtract(const Duration(days: 8)).toIso8601String(),
      });

      // طلب 5: تم التسليم (الشهر الماضي للرسم البياني)
      final lastMonth = DateTime(now.year, now.month - 1, 15);
      final o5Id = await txn.insert('orders', {
        'customer_name': 'كريم نصار',
        'customer_phone': '0592334455',
        'customer_address': 'رفح - تل السلطان',
        'order_date': lastMonth.toIso8601String(),
        'expected_delivery_date':
            lastMonth.add(const Duration(days: 4)).toIso8601String(),
        'total_price': 390.0,
        'paid_amount': 390.0,
        'notes': 'طلبية تخرج 3 قطع',
        'status': OrderStatus.delivered.dbValue,
        'created_at': lastMonth.toIso8601String(),
        'updated_at': lastMonth.add(const Duration(days: 4)).toIso8601String(),
      });
      await txn.insert('order_items', {
        'order_id': o5Id,
        'product_id': p1Id,
        'product_name': 'هودي قطن ثقيل أوفرسايز',
        'product_color': 'أسود',
        'size': 'M',
        'quantity': 3,
        'embroidery_description': 'شعار التخرج 2026',
        'design_image_path': null,
        'unit_price': 130.0,
        'unit_cost': 65.0,
      });
      await txn.insert('payments', {
        'order_id': o5Id,
        'amount': 390.0,
        'payment_date':
            lastMonth.add(const Duration(days: 4)).toIso8601String(),
        'note': 'تسديد كامل',
      });
      await txn.insert('order_history', {
        'order_id': o5Id,
        'action_type': OrderHistoryAction.created.dbValue,
        'description': 'تم إنشاء الطلب',
        'created_at': lastMonth.toIso8601String(),
      });

      // طلب 6: جديد
      final o6Id = await txn.insert('orders', {
        'customer_name': 'نور الدين صالح',
        'customer_phone': '0595887766',
        'customer_address': 'جباليا - شارع الترنس',
        'order_date': now.toIso8601String(),
        'expected_delivery_date':
            now.add(const Duration(days: 3)).toIso8601String(),
        'total_price': 130.0,
        'paid_amount': 0.0,
        'notes': 'بانتظار إرسال التصميم النهائي',
        'status': OrderStatus.newOrder.dbValue,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      });
      await txn.insert('order_items', {
        'order_id': o6Id,
        'product_id': p1Id,
        'product_name': 'هودي قطن ثقيل أوفرسايز',
        'product_color': 'أسود',
        'size': 'S',
        'quantity': 1,
        'embroidery_description': 'اسم على القبعة',
        'design_image_path': null,
        'unit_price': 130.0,
        'unit_cost': 65.0,
      });
      await txn.insert('order_history', {
        'order_id': o6Id,
        'action_type': OrderHistoryAction.created.dbValue,
        'description': 'تم إنشاء الطلب',
        'created_at': now.toIso8601String(),
      });
    });

    await _backfillSyncIds(db);
  }

  Future<void> close() async {
    _initFuture = null;
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }
}
