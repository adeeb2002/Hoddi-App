/// نموذج إعدادات التطبيق
class AppSettings {
  final int lowStockThreshold;
  final String currencySymbol;
  final bool isDarkMode;
  final String shopId;
  final bool cloudSyncEnabled;

  const AppSettings({
    this.lowStockThreshold = 3,
    this.currencySymbol = '₪',
    this.isDarkMode = false,
    this.shopId = 'hoodie_shop_main',
    this.cloudSyncEnabled = true,
  });

  AppSettings copyWith({
    int? lowStockThreshold,
    String? currencySymbol,
    bool? isDarkMode,
    String? shopId,
    bool? cloudSyncEnabled,
  }) {
    return AppSettings(
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      currencySymbol: currencySymbol ?? this.currencySymbol,
      isDarkMode: isDarkMode ?? this.isDarkMode,
      shopId: shopId ?? this.shopId,
      cloudSyncEnabled: cloudSyncEnabled ?? this.cloudSyncEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'lowStockThreshold': lowStockThreshold,
    'currencySymbol': currencySymbol,
    'isDarkMode': isDarkMode,
    'shopId': shopId,
    'cloudSyncEnabled': cloudSyncEnabled,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      lowStockThreshold: (json['lowStockThreshold'] as num?)?.toInt() ?? 3,
      currencySymbol: (json['currencySymbol'] as String?) ?? '₪',
      isDarkMode: (json['isDarkMode'] as bool?) ?? false,
      shopId: (json['shopId'] as String?) ?? 'hoodie_shop_main',
      cloudSyncEnabled: (json['cloudSyncEnabled'] as bool?) ?? true,
    );
  }
}
