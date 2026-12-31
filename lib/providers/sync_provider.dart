import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/firebase_sync_service.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'inventory_provider.dart';
import 'orders_provider.dart';
import 'settings_provider.dart';

/// مزود حالة المزامنة التلقائية مع Firebase + ImgBB (يعمل تلقائياً بدون طلب تسجيل دخول)
class SyncStatusNotifier extends StateNotifier<SyncStatusState> {
  final Ref _ref;
  late final FirebaseSyncService _service;

  SyncStatusNotifier(this._ref, {bool autoStart = true}) : super(const SyncStatusState()) {
    final dbHelper = _ref.read(databaseHelperProvider);
    final settings = _ref.read(settingsProvider);

    _service = FirebaseSyncService(
      dbHelper,
      shopId: _resolveShopId(settings.shopId),
      enabled: settings.cloudSyncEnabled,
      onStatusChanged: (next) {
        if (mounted) state = next;
      },
      onRemoteDataApplied: _invalidateDataProviders,
    );

    if (autoStart) {
      _service.start();
    }

    _ref.listen(settingsProvider, (prev, next) {
      if (prev?.shopId != next.shopId ||
          prev?.cloudSyncEnabled != next.cloudSyncEnabled) {
        _service.updateConfig(
          shopId: _resolveShopId(next.shopId),
          enabled: next.cloudSyncEnabled,
        );
      }
    });
  }

  String _resolveShopId(String configuredShopId) {
    final trimmed = configuredShopId.trim();
    if (trimmed.isEmpty || trimmed == 'main_shop') {
      return 'hoodie_shop_main';
    }
    return trimmed;
  }

  void _invalidateDataProviders() {
    _ref.invalidate(productsProvider);
    _ref.invalidate(ordersProvider);
    _ref.invalidate(orderDetailsProvider);
    _ref.invalidate(stockMovementsProvider);
    _ref.invalidate(soldOutSizesProvider);
    _ref.invalidate(lowStockSizesProvider);
    _ref.invalidate(dashboardStatsProvider);
  }

  Future<void> syncNow({bool forceAttempt = false}) =>
      _service.syncNow(forceAttempt: forceAttempt);

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }
}

final syncStatusProvider =
    StateNotifierProvider<SyncStatusNotifier, SyncStatusState>(
  (ref) => SyncStatusNotifier(ref),
);
