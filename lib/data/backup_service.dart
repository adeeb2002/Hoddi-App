import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/app_settings.dart';
import 'database_helper.dart';

/// خدمة النسخ الاحتياطي المحلي (تصدير واستيراد JSON بالكامل بدون إنترنت)
class BackupService {
  final DatabaseHelper _dbHelper;

  BackupService(this._dbHelper);

  static const int _backupVersion = 1;

  /// تصدير جميع الجداول والإعدادات إلى ملف JSON محلي وإرجاع مسار الملف
  Future<File> exportToJsonFile(AppSettings settings) async {
    final jsonString = await buildBackupJson(settings);
    final docsDir = await getApplicationDocumentsDirectory();
    final backupDir = Directory(p.join(docsDir.path, 'backups'));
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }

    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final file = File(p.join(backupDir.path, 'hoodie_backup_$stamp.json'));
    await file.writeAsString(jsonString, flush: true);
    return file;
  }

  /// بناء نص JSON للنسخة الاحتياطية (مفيد أيضاً للاختبار المباشر)
  Future<String> buildBackupJson(AppSettings settings) async {
    final db = await _dbHelper.database;
    final data = {
      'backup_version': _backupVersion,
      'exported_at': DateTime.now().toIso8601String(),
      'settings': settings.toJson(),
      'tables': {
        'products': await db.query('products'),
        'stock_movements': await db.query('stock_movements'),
        'orders': await db.query('orders'),
        'order_items': await db.query('order_items'),
        'order_extras': await db.query('order_extras'),
        'payments': await db.query('payments'),
        'order_history': await db.query('order_history'),
      },
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// استيراد نسخة احتياطية من ملف JSON واستبدال البيانات الحالية داخل معاملة واحدة
  Future<AppSettings?> importFromJsonFile(File file) async {
    final content = await file.readAsString();
    return restoreFromBackupJson(content);
  }

  /// استعادة البيانات من نص JSON مع التحقق من البنية
  Future<AppSettings?> restoreFromBackupJson(String jsonString) async {
    final dynamic decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('ملف النسخة الاحتياطية غير صالح.');
    }
    final tables = decoded['tables'];
    if (tables is! Map<String, dynamic>) {
      throw const FormatException('بنية الجداول مفقودة في الملف.');
    }

    const expectedTables = [
      'products',
      'stock_movements',
      'orders',
      'order_items',
      'order_extras',
      'payments',
      'order_history',
    ];
    for (final name in expectedTables) {
      if (tables[name] != null && tables[name] is! List) {
        throw FormatException('جدول $name تالف في النسخة الاحتياطية.');
      }
    }

    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      // تعطيل فحص المفاتيح مؤقتاً أو الحذف بالترتيب العكسي
      await txn.delete('sync_outbox');
      await txn.delete('order_history');
      await txn.delete('payments');
      await txn.delete('order_extras');
      await txn.delete('order_items');
      await txn.delete('orders');
      await txn.delete('stock_movements');
      await txn.delete('products');

      for (final table in expectedTables) {
        final rows = (tables[table] as List?) ?? [];
        for (final row in rows) {
          final map = row is Map<String, dynamic>
              ? Map<String, dynamic>.from(row)
              : row is Map
                  ? Map<String, dynamic>.from(row)
                  : null;
          if (map == null) continue;
          map['sync_id'] ??= DatabaseHelper.newSyncId();
          await txn.insert(table, map);
          final sid = map['sync_id'] as String;
          if (table == 'products') {
            await _dbHelper.enqueueSync(
              txn,
              entityType: 'product',
              entitySyncId: sid,
              localId: (map['id'] as num?)?.toInt(),
              action: 'upsert',
              updatedAt: map['updated_at'] as String?,
            );
          } else if (table == 'orders') {
            await _dbHelper.enqueueSync(
              txn,
              entityType: 'order',
              entitySyncId: sid,
              localId: (map['id'] as num?)?.toInt(),
              action: 'upsert',
              updatedAt: map['updated_at'] as String?,
            );
          } else if (table == 'stock_movements') {
            await _dbHelper.enqueueSync(
              txn,
              entityType: 'stock_movement',
              entitySyncId: sid,
              localId: (map['id'] as num?)?.toInt(),
              action: 'upsert',
              updatedAt: map['created_at'] as String?,
            );
          }
        }
      }
    });
    _dbHelper.notifyLocalMutation();

    final rawSettings = decoded['settings'];
    if (rawSettings is Map<String, dynamic>) {
      return AppSettings.fromJson(rawSettings);
    }
    return null;
  }
}
