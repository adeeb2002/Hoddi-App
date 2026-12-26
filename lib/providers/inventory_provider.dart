import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/inventory_repository.dart';
import '../models/enums.dart';
import '../models/product.dart';
import '../models/stock_movement.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'settings_provider.dart';

/// نص البحث في المخزون
final inventorySearchProvider = StateProvider<String>((ref) => '');

/// فلتر اللون المختار في المخزون (null يعني الكل)
final inventoryColorFilterProvider = StateProvider<String?>((ref) => null);

/// فلتر المقاس المتوفر في المخزون (null يعني الكل)
final inventorySizeFilterProvider = StateProvider<HoodieSize?>((ref) => null);

/// مزود قائمة المنتجات مع عمليات الإضافة والتعديل والحذف وتحديث المخزون
class ProductsNotifier extends AsyncNotifier<List<Product>> {
  @override
  Future<List<Product>> build() async {
    final repo = ref.watch(inventoryRepositoryProvider);
    return repo.getAllProducts();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(inventoryRepositoryProvider).getAllProducts(),
    );
    _invalidateRelated();
  }

  void _invalidateRelated() {
    ref.invalidate(stockMovementsProvider);
    ref.invalidate(soldOutSizesProvider);
    ref.invalidate(lowStockSizesProvider);
    ref.invalidate(dashboardStatsProvider);
  }

  Future<void> addProduct(Product product) async {
    await ref.read(inventoryRepositoryProvider).addProduct(product);
    await refresh();
  }

  Future<void> updateProduct(Product product) async {
    await ref.read(inventoryRepositoryProvider).updateProduct(product);
    await refresh();
  }

  Future<void> deleteProduct(int productId, {bool force = false}) async {
    await ref
        .read(inventoryRepositoryProvider)
        .deleteProduct(productId, force: force);
    await refresh();
  }

  Future<void> addStock({
    required int productId,
    required HoodieSize size,
    required int quantity,
    required String note,
  }) async {
    await ref.read(inventoryRepositoryProvider).addStock(
          productId: productId,
          size: size,
          quantity: quantity,
          note: note,
        );
    await refresh();
  }

  Future<bool> adjustStockQuick({
    required int productId,
    required HoodieSize size,
    required int delta,
    String? customNote,
  }) async {
    final changed = await ref.read(inventoryRepositoryProvider).adjustStockQuick(
          productId: productId,
          size: size,
          delta: delta,
          customNote: customNote,
        );
    if (changed) {
      await refresh();
    }
    return changed;
  }
}

final productsProvider =
    AsyncNotifierProvider<ProductsNotifier, List<Product>>(
  ProductsNotifier.new,
);

/// قائمة الألوان المتاحة في المخزون للفلترة
final availableColorsProvider = Provider<List<String>>((ref) {
  final products = ref.watch(productsProvider).valueOrNull ?? [];
  final colors = products.map((p) => p.color.trim()).where((c) => c.isNotEmpty).toSet().toList();
  colors.sort();
  return colors;
});

/// المنتجات المصفاة حسب البحث واللون والمقاس
final filteredProductsProvider = Provider<AsyncValue<List<Product>>>((ref) {
  final productsAsync = ref.watch(productsProvider);
  final query = ref.watch(inventorySearchProvider).trim().toLowerCase();
  final colorFilter = ref.watch(inventoryColorFilterProvider);
  final sizeFilter = ref.watch(inventorySizeFilterProvider);

  return productsAsync.whenData((products) {
    return products.where((p) {
      if (query.isNotEmpty) {
        final matchName = p.name.toLowerCase().contains(query);
        final matchColor = p.color.toLowerCase().contains(query);
        if (!matchName && !matchColor) return false;
      }
      if (colorFilter != null && p.color.trim() != colorFilter) {
        return false;
      }
      if (sizeFilter != null && p.qtyForSize(sizeFilter) <= 0) {
        return false;
      }
      return true;
    }).toList();
  });
});

/// مزود سجل حركات المخزون
final stockMovementsProvider = FutureProvider<List<StockMovement>>((ref) async {
  return ref.watch(inventoryRepositoryProvider).getStockMovements();
});

/// مزود المقاسات النافدة
final soldOutSizesProvider = FutureProvider<List<ProductSizeAlert>>((ref) async {
  return ref.watch(inventoryRepositoryProvider).getSoldOutSizes();
});

/// مزود المقاسات القريبة من النفاد حسب الحد الأدنى في الإعدادات
final lowStockSizesProvider = FutureProvider<List<ProductSizeAlert>>((ref) async {
  final threshold = ref.watch(settingsProvider).lowStockThreshold;
  return ref.watch(inventoryRepositoryProvider).getLowStockSizes(threshold);
});
