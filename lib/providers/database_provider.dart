import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup_service.dart';
import '../data/database_helper.dart';
import '../data/export_service.dart';
import '../data/inventory_repository.dart';
import '../data/order_repository.dart';

/// مزود قاعدة البيانات المحلية الوحيد في التطبيق
final databaseHelperProvider = Provider<DatabaseHelper>((ref) {
  final helper = DatabaseHelper();
  ref.onDispose(() {
    helper.close();
  });
  return helper;
});

/// مزود مستودع المخزون
final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  return InventoryRepository(ref.watch(databaseHelperProvider));
});

/// مزود مستودع الطلبات
final orderRepositoryProvider = Provider<OrderRepository>((ref) {
  return OrderRepository(ref.watch(databaseHelperProvider));
});

/// مزود خدمة النسخ الاحتياطي المحلي
final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(ref.watch(databaseHelperProvider));
});

/// مزود خدمة تصدير التقارير (PDF و CSV)
final exportServiceProvider = Provider<ExportService>((ref) {
  return ExportService();
});
