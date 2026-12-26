import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/enums.dart';
import '../providers/inventory_provider.dart';

/// شاشة سجل حركات المخزون (الإضافات، خصم الطلبات، الإرجاع، التعديلات اليدوية)
class StockMovementsScreen extends ConsumerStatefulWidget {
  const StockMovementsScreen({super.key});

  @override
  ConsumerState<StockMovementsScreen> createState() =>
      _StockMovementsScreenState();
}

class _StockMovementsScreenState extends ConsumerState<StockMovementsScreen> {
  StockMovementType? _selectedType;

  @override
  Widget build(BuildContext context) {
    final movementsAsync = ref.watch(stockMovementsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('سجل حركات المخزون')),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('الكل'),
                  selected: _selectedType == null,
                  onSelected: (_) => setState(() => _selectedType = null),
                ),
                const SizedBox(width: 8),
                ...StockMovementType.values.map(
                  (t) => Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(t.arabicLabel),
                      selected: _selectedType == t,
                      onSelected: (sel) =>
                          setState(() => _selectedType = sel ? t : null),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: movementsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('خطأ: $err')),
              data: (movements) {
                final filtered = _selectedType == null
                    ? movements
                    : movements.where((m) => m.type == _selectedType).toList();

                if (filtered.isEmpty) {
                  return const Center(
                    child: Text('لا توجد حركات مسجلة ضمن هذا التصنيف.'),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, i) {
                    final m = filtered[i];
                    final isPositive = m.quantityChange >= 0;
                    final color = isPositive
                        ? AppTheme.successColor
                        : AppTheme.dangerColor;

                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: color.withValues(alpha: 0.14),
                          child: Text(
                            isPositive
                                ? '+${m.quantityChange}'
                                : '${m.quantityChange}',
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        title: Text(
                          '${m.productName} (${m.productColor}) • مقاس ${m.size.label}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${m.type.arabicLabel}: ${m.note}'),
                            Text(
                              AppFormatters.dateTime(m.createdAt),
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ],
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
