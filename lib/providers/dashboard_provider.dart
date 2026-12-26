import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/order_repository.dart';
import 'database_provider.dart';
import 'settings_provider.dart';

/// مزود إحصائيات لوحة التحكم الرئيسية
final dashboardStatsProvider = FutureProvider<DashboardStats>((ref) async {
  final threshold = ref.watch(settingsProvider).lowStockThreshold;
  return ref.watch(orderRepositoryProvider).getDashboardStats(threshold);
});
