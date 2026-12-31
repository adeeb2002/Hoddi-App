import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// مساعد قاعدة البيانات المحلية SQLite (الجداول السبعة + طابور المزامنة السحابية)
class DatabaseHelper {
  static const String _dbName = 'hoodie_shop.db';
  static const int _dbVersion = 3;
  static const Uuid _uuid = Uuid();

  Database? _database;
  Future<Database>? _initFuture;
  final String? customPath;

  /// يتم استدعاؤه بعد أي تعديل محلي لتحفيز المزامنة التلقائية إن توفر إنترنت
  void Function()? onLocalDataMutated;

  DatabaseHelper({this.customPath});

  /// توليد معرف مزامنة فريد عالمياً UUID v4
  static String newSyncId() => _uuid.v4();

  /// مُنشئ خاص بالاختبارات لإنشاء قاعدة بيانات معزولة وفارغة
  factory DatabaseHelper.forTesting({
    String path = inMemoryDatabasePath,
  }) {
    return DatabaseHelper(customPath: path);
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

  Future<void> close() async {
    _initFuture = null;
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }
}
