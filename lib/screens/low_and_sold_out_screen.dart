import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_theme.dart';
import '../data/inventory_repository.dart';
import '../providers/inventory_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/add_stock_dialog.dart';

/// شاشة عرض المقاسات النافدة (صفر) والمقاسات القريبة من النفاد مع زر تعبئة فوري
class LowAndSoldOutScreen extends ConsumerStatefulWidget {
  final bool initialShowSoldOut;

  const LowAndSoldOutScreen({super.key, required this.initialShowSoldOut});

  @override
  ConsumerState<LowAndSoldOutScreen> createState() =>
      _LowAndSoldOutScreenState();
}

class _LowAndSoldOutScreenState extends ConsumerState<LowAndSoldOutScreen> {
  late bool _showSoldOut;

  @override
  void initState() {
    super.initState();
    _showSoldOut = widget.initialShowSoldOut;
  }

  @override
  Widget build(BuildContext context) {
    final soldOutAsync = ref.watch(soldOutSizesProvider);
    final lowAsync = ref.watch(lowStockSizesProvider);
    final threshold = ref.watch(settingsProvider).lowStockThreshold;

    final activeAsync = _showSoldOut ? soldOutAsync : lowAsync;

    return Scaffold(
      appBar: AppBar(
        title: Text(_showSoldOut ? 'القطع النافدة (0)' : 'مخزون قريب النفاد'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.error_outline),
                  label: Text(
                    'نافد (${soldOutAsync.valueOrNull?.length ?? 0})',
                  ),
                ),
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.warning_amber_rounded),
                  label: Text(
                    'منخفض ≤$threshold (${lowAsync.valueOrNull?.length ?? 0})',
                  ),
                ),
              ],
              selected: {_showSoldOut},
              onSelectionChanged: (s) =>
                  setState(() => _showSoldOut = s.first),
            ),
          ),
          Expanded(
            child: activeAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('خطأ: $e')),
              data: (List<ProductSizeAlert> alerts) {
                if (alerts.isEmpty) {
                  return Center(
                    child: Text(
                      _showSoldOut
                          ? 'ممتاز! لا توجد أي مقاسات نافدة حالياً.'
                          : 'لا توجد مقاسات منخفضة المخزون حالياً.',
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: alerts.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final alert = alerts[i];
                    final color = _showSoldOut
                        ? AppTheme.dangerColor
                        : AppTheme.warningColor;

                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: color.withValues(alpha: 0.14),
                          child: Text(
                            alert.size.label,
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        title: Text(
                          '${alert.product.name} (${alert.product.color})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          'المتبقي: ${alert.quantity} قطعة',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () async {
                            final res = await showAddStockDialog(
                              context,
                              product: alert.product,
                              size: alert.size,
                            );
                            if (res == null || alert.product.id == null) return;
                            await ref.read(productsProvider.notifier).addStock(
                                  productId: alert.product.id!,
                                  size: alert.size,
                                  quantity: res.quantity,
                                  note: res.note,
                                );
                          },
                          child: const Text('إضافة كمية'),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
