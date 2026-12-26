import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';

/// مزود إدارة إعدادات التطبيق (الحد الأدنى للمخزون، رمز العملة، الوضع الداكن)
class SettingsNotifier extends StateNotifier<AppSettings> {
  static const _keyThreshold = 'low_stock_threshold';
  static const _keyCurrency = 'currency_symbol';
  static const _keyDarkMode = 'is_dark_mode';
  static const _keyShopId = 'cloud_shop_id';
  static const _keyCloudSync = 'cloud_sync_enabled';

  SettingsNotifier() : super(const AppSettings()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final storedShopId = prefs.getString(_keyShopId);
    final normalizedShopId =
        (storedShopId == null || storedShopId.trim().isEmpty || storedShopId == 'main_shop')
            ? 'hoodie_shop_main'
            : storedShopId.trim();
    state = AppSettings(
      lowStockThreshold: prefs.getInt(_keyThreshold) ?? 3,
      currencySymbol: prefs.getString(_keyCurrency) ?? '₪',
      isDarkMode: prefs.getBool(_keyDarkMode) ?? false,
      shopId: normalizedShopId,
      cloudSyncEnabled: prefs.getBool(_keyCloudSync) ?? true,
    );
  }

  Future<void> setLowStockThreshold(int value) async {
    final safeVal = value < 0 ? 0 : value;
    state = state.copyWith(lowStockThreshold: safeVal);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyThreshold, safeVal);
  }

  Future<void> setCurrencySymbol(String symbol) async {
    final cleaned = symbol.trim().isEmpty ? '₪' : symbol.trim();
    state = state.copyWith(currencySymbol: cleaned);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCurrency, cleaned);
  }

  Future<void> setDarkMode(bool enabled) async {
    state = state.copyWith(isDarkMode: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyDarkMode, enabled);
  }

  Future<void> setShopId(String shopId) async {
    final cleaned =
        (shopId.trim().isEmpty || shopId.trim() == 'main_shop')
            ? 'hoodie_shop_main'
            : shopId.trim();
    state = state.copyWith(shopId: cleaned);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyShopId, cleaned);
  }

  Future<void> setCloudSyncEnabled(bool enabled) async {
    state = state.copyWith(cloudSyncEnabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCloudSync, enabled);
  }

  Future<void> applyImportedSettings(AppSettings settings) async {
    state = settings;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyThreshold, settings.lowStockThreshold);
    await prefs.setString(_keyCurrency, settings.currencySymbol);
    await prefs.setBool(_keyDarkMode, settings.isDarkMode);
    await prefs.setString(_keyShopId, settings.shopId);
    await prefs.setBool(_keyCloudSync, settings.cloudSyncEnabled);
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>(
  (ref) => SettingsNotifier(),
);
