import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_theme.dart';
import '../models/enums.dart';
import '../providers/orders_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/order_card.dart';
import 'order_details_screen.dart';

/// شاشة الطلبات المستحقة للتسليم (الطلبات النشطة مرتبة حسب موعد التسليم مع تمييز المتأخر بالأحمر)
class OrdersDueOutScreen extends ConsumerWidget {
  const OrdersDueOutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dueAsync = ref.watch(dueOutOrdersProvider);
    final currency = ref.watch(settingsProvider).currencySymbol;

    return Scaffold(
      appBar: AppBar(title: const Text('طلبات مستحقة التسليم')),
      body: dueAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطأ: $e')),
        data: (orders) {
          if (orders.isEmpty) {
            return const Center(
              child: Text('لا توجد طلبات نشطة بانتظار التسليم.'),
            );
          }

          final overdueCount = orders.where((o) => o.isOverdue).length;

          return Column(
            children: [
              if (overdueCount > 0)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.dangerColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppTheme.dangerColor.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.notification_important_outlined,
                        color: AppTheme.dangerColor,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'يوجد $overdueCount طلبات متأخرة عن موعد التسليم المحدد!',
                          style: const TextStyle(
                            color: AppTheme.dangerColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) {
                    final order = orders[i];
                    return OrderCard(
                      order: order,
                      currencySymbol: currency,
                      onTap: () {
                        if (order.id == null) return;
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                OrderDetailsScreen(orderId: order.id!),
                          ),
                        );
                      },
                      onLongPress: () async {
                        if (order.id == null) return;
                        final ok = await showConfirmDialog(
                          context,
                          title: 'نقل الطلب إلى طلب منتهي',
                          message:
                              'هل تريد نقل طلب "${order.customerName}" (#${order.id}) إلى الطلبات المنتهية (تم التسليم)؟',
                          confirmText: 'نقل إلى منتهي',
                          isDestructive: false,
                        );
                        if (!ok || !context.mounted) return;
                        final oldStatus = order.status;
                        await ref
                            .read(ordersProvider.notifier)
                            .changeStatus(order.id!, OrderStatus.delivered);
                        if (!context.mounted) return;
                        showUndoSnackBar(
                          context,
                          message:
                              'تم نقل الطلب #${order.id} إلى تم التسليم',
                          onUndo: () {
                            ref
                                .read(ordersProvider.notifier)
                                .changeStatus(order.id!, oldStatus);
                          },
                        );
                      },
                      onStatusSelected: (newStatus) async {
                        if (order.id == null) return;
                        if (newStatus == OrderStatus.cancelled) {
                          final ok = await showConfirmDialog(
                            context,
                            title: 'إلغاء الطلب',
                            message:
                                'تأكيد إلغاء طلب ${order.customerName} وإرجاع مخزونه؟',
                            confirmText: 'إلغاء الطلب',
                          );
                          if (!ok) return;
                          await ref
                              .read(ordersProvider.notifier)
                              .cancelOrder(order.id!);
                        } else {
                          await ref
                              .read(ordersProvider.notifier)
                              .changeStatus(order.id!, newStatus);
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
