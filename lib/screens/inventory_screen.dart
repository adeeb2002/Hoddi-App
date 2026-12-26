import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_theme.dart';
import '../core/hoodie_colors.dart';
import '../data/inventory_repository.dart';
import '../models/enums.dart';
import '../models/product.dart';
import '../providers/inventory_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/add_stock_dialog.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/product_card.dart';
import 'low_and_sold_out_screen.dart';
import 'product_form_screen.dart';
import 'stock_movements_screen.dart';

/// شاشة إدارة المخزون (عرض الهوديز، البحث، الفلترة، التعديل السريع، الإضافة)
class InventoryScreen extends ConsumerWidget {
  const InventoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(filteredProductsProvider);
    final colors = ref.watch(availableColorsProvider);
    final selectedColor = ref.watch(inventoryColorFilterProvider);
    final selectedSize = ref.watch(inventorySizeFilterProvider);
    final settings = ref.watch(settingsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة المخزون'),
        actions: [
          IconButton(
            tooltip: 'المقاسات النافدة',
            icon: const Icon(
              Icons.production_quantity_limits,
              color: AppTheme.dangerColor,
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    const LowAndSoldOutScreen(initialShowSoldOut: true),
              ),
            ),
          ),
          IconButton(
            tooltip: 'قريب النفاد',
            icon: const Icon(
              Icons.warning_amber_rounded,
              color: AppTheme.warningColor,
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    const LowAndSoldOutScreen(initialShowSoldOut: false),
              ),
            ),
          ),
          IconButton(
            tooltip: 'سجل حركات المخزون',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const StockMovementsScreen(),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_product_fab',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ProductFormScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('منتج جديد'),
      ),
      body: Column(
        children: [
          // شريط البحث والفلترة باللون والمقاس
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                TextField(
                  onChanged: (v) =>
                      ref.read(inventorySearchProvider.notifier).state = v,
                  decoration: const InputDecoration(
                    hintText: 'ابحث باسم الموديل أو اللون...',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      // فلتر اللون
                      DropdownButton<String?>(
                        value: colors.contains(selectedColor)
                            ? selectedColor
                            : null,
                        hint: const Text('كل الألوان'),
                        underline: const SizedBox.shrink(),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('كل الألوان'),
                          ),
                          ...colors.map(
                            (c) {
                              final resolved = HoodieColors.resolve(c);
                              return DropdownMenuItem<String?>(
                                value: c,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 14,
                                      height: 14,
                                      decoration: BoxDecoration(
                                        color: resolved ??
                                            Theme.of(context)
                                                .colorScheme
                                                .surfaceContainerHighest,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: Colors.black
                                              .withValues(alpha: 0.2),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(c),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                        onChanged: (val) => ref
                            .read(inventoryColorFilterProvider.notifier)
                            .state = val,
                      ),
                      const SizedBox(width: 12),
                      // شرائح فلترة المقاسات المتوفرة
                      ChoiceChip(
                        label: const Text('كل المقاسات'),
                        selected: selectedSize == null,
                        onSelected: (_) => ref
                            .read(inventorySizeFilterProvider.notifier)
                            .state = null,
                      ),
                      const SizedBox(width: 6),
                      ...HoodieSize.values.map(
                        (s) => Padding(
                          padding: const EdgeInsetsDirectional.only(end: 6),
                          child: ChoiceChip(
                            label: Text(s.label),
                            selected: selectedSize == s,
                            onSelected: (selected) => ref
                                .read(inventorySizeFilterProvider.notifier)
                                .state = selected ? s : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // قائمة المنتجات
          Expanded(
            child: productsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('خطأ: $err')),
              data: (products) {
                if (products.isEmpty) {
                  return const Center(
                    child: Text('لا توجد منتجات مطابقة للبحث.'),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () =>
                      ref.read(productsProvider.notifier).refresh(),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                    itemCount: products.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (ctx, index) {
                      final product = products[index];
                      return ProductCard(
                        product: product,
                        lowStockThreshold: settings.lowStockThreshold,
                        currencySymbol: settings.currencySymbol,
                        onEdit: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ProductFormScreen(product: product),
                          ),
                        ),
                        onDelete: () => _handleDeleteProduct(
                          context,
                          ref,
                          product,
                        ),
                        onAddStock: (size) => _handleAddStock(
                          context,
                          ref,
                          product,
                          size,
                        ),
                        onQuickAdjust: (size, delta) => _handleQuickAdjust(
                          context,
                          ref,
                          product,
                          size,
                          delta,
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleAddStock(
    BuildContext context,
    WidgetRef ref,
    Product product,
    HoodieSize size,
  ) async {
    final res = await showAddStockDialog(context, product: product, size: size);
    if (res == null || product.id == null) return;
    await ref.read(productsProvider.notifier).addStock(
          productId: product.id!,
          size: size,
          quantity: res.quantity,
          note: res.note,
        );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تمت إضافة ${res.quantity} قطعة لمقاس ${size.label}',
        ),
      ),
    );
  }

  Future<void> _handleQuickAdjust(
    BuildContext context,
    WidgetRef ref,
    Product product,
    HoodieSize size,
    int delta,
  ) async {
    if (product.id == null) return;
    final ok = await ref.read(productsProvider.notifier).adjustStockQuick(
          productId: product.id!,
          size: size,
          delta: delta,
        );
    if (!ok || !context.mounted) return;
    showUndoSnackBar(
      context,
      message: delta > 0
          ? 'تمت زيادة 1 قطعة (${product.name} - ${size.label})'
          : 'تم إنقاص 1 قطعة (${product.name} - ${size.label})',
      onUndo: () {
        ref.read(productsProvider.notifier).adjustStockQuick(
              productId: product.id!,
              size: size,
              delta: -delta,
              customNote: 'تراجع عن التعديل السريع',
            );
      },
    );
  }

  Future<void> _handleDeleteProduct(
    BuildContext context,
    WidgetRef ref,
    Product product,
  ) async {
    if (product.id == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'حذف المنتج',
      message:
          'هل أنت متأكد من حذف "${product.name} (${product.color})"؟\nسيتم حذف سجل حركات المخزون الخاص به.',
      confirmText: 'حذف',
    );
    if (!confirmed || !context.mounted) return;

    try {
      await ref.read(productsProvider.notifier).deleteProduct(product.id!);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حذف المنتج بنجاح')),
      );
    } on ActiveOrdersLinkedException catch (e) {
      if (!context.mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.block, color: Colors.red),
              SizedBox(width: 8),
              Expanded(child: Text('الحذف غير مسموح')),
            ],
          ),
          content: Text(
            '${e.toString()}\nيرجى تسليم أو إلغاء الطلبات النشطة المرتبطة به أولاً.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('حسناً'),
            ),
          ],
        ),
      );
    }
  }
}
