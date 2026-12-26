import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/enums.dart';
import '../models/order.dart';
import '../providers/database_provider.dart';
import '../providers/orders_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/order_card.dart';
import '../widgets/sync_status_badge.dart';
import 'order_details_screen.dart';
import 'order_form_screen.dart';
import 'orders_due_out_screen.dart';

/// شاشة الطلبات مع التبويبات الستة والبحث والسحب لتغيير الحالة
class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(searchedOrdersProvider);
    final currency = ref.watch(settingsProvider).currencySymbol;

    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('إدارة الطلبات'),
          actions: [
            const SyncStatusBadge(),
            IconButton(
              tooltip: 'طلبات مستحقة التسليم',
              icon: const Icon(Icons.schedule_send_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const OrdersDueOutScreen()),
              ),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'النشطة'),
              Tab(text: 'جاهز للتسليم'),
              Tab(text: 'مؤجل'),
              Tab(text: 'تم التسليم'),
              Tab(text: 'ملغي'),
              Tab(text: 'الكل'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          heroTag: 'add_order_fab',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const OrderFormScreen()),
          ),
          icon: const Icon(Icons.add_shopping_cart_rounded),
          label: const Text('طلب جديد'),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                onChanged: (v) =>
                    ref.read(ordersSearchProvider.notifier).state = v,
                decoration: const InputDecoration(
                  hintText: 'ابحث باسم الزبون، الهاتف، العنوان، أو رقم الطلب...',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            Expanded(
              child: ordersAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, _) => Center(child: Text('خطأ: $err')),
                data: (orders) {
                  return TabBarView(
                    children: [
                      _OrdersListView(
                        orders:
                            orders.where((o) => o.status.isActive).toList(),
                        currency: currency,
                      ),
                      _OrdersListView(
                        orders: orders
                            .where(
                              (o) =>
                                  o.status == OrderStatus.readyForDelivery,
                            )
                            .toList(),
                        currency: currency,
                      ),
                      _OrdersListView(
                        orders: orders
                            .where((o) => o.status == OrderStatus.postponed)
                            .toList(),
                        currency: currency,
                      ),
                      _OrdersListView(
                        orders: orders
                            .where((o) => o.status == OrderStatus.delivered)
                            .toList(),
                        currency: currency,
                      ),
                      _OrdersListView(
                        orders: orders
                            .where((o) => o.status == OrderStatus.cancelled)
                            .toList(),
                        currency: currency,
                      ),
                      _OrdersListView(orders: orders, currency: currency),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrdersListView extends ConsumerWidget {
  final List<ShopOrder> orders;
  final String currency;

  const _OrdersListView({
    required this.orders,
    required this.currency,
  });

  OrderStatus? _nextSwipeStatus(OrderStatus current) {
    switch (current) {
      case OrderStatus.newOrder:
        return OrderStatus.inEmbroidery;
      case OrderStatus.inEmbroidery:
        return OrderStatus.readyForDelivery;
      case OrderStatus.readyForDelivery:
      case OrderStatus.postponed:
        return OrderStatus.delivered;
      case OrderStatus.delivered:
      case OrderStatus.cancelled:
        return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (orders.isEmpty) {
      return const Center(child: Text('لا توجد طلبات في هذا التبويب.'));
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(ordersProvider.notifier).refresh(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
        itemCount: orders.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (ctx, i) {
          final order = orders[i];
          final nextStatus = _nextSwipeStatus(order.status);

          return Dismissible(
            key: ValueKey('order_${order.id}_${order.status.dbValue}'),
            direction: nextStatus != null
                ? DismissDirection.startToEnd
                : DismissDirection.none,
            background: Container(
              alignment: AlignmentDirectional.centerStart,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: Colors.teal,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    'نقل إلى: ${nextStatus?.arabicLabel ?? ''}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            confirmDismiss: (_) async {
              if (nextStatus == null || order.id == null) return false;
              await _changeStatusWithFeedback(
                context,
                ref,
                order,
                nextStatus,
              );
              return false; // القائمة تتحدث تلقائياً من Riverpod
            },
            child: OrderCard(
              order: order,
              currencySymbol: currency,
              onTap: () {
                if (order.id == null) return;
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => OrderDetailsScreen(orderId: order.id!),
                  ),
                );
              },
              onLongPress: () => _handleLongPressToDelivered(
                context,
                ref,
                order,
              ),
              onStatusSelected: (newStatus) => _changeStatusWithFeedback(
                context,
                ref,
                order,
                newStatus,
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _changeStatusWithFeedback(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
    OrderStatus newStatus,
  ) async {
    if (order.id == null || order.status == newStatus) return;

    if (newStatus == OrderStatus.cancelled) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'تأكيد إلغاء الطلب',
        message:
            'هل تريد إلغاء طلب ${order.customerName}؟\nسيتم إرجاع جميع القطع إلى المخزون تلقائياً.',
        confirmText: 'إلغاء الطلب',
      );
      if (!confirmed) return;
      await ref.read(ordersProvider.notifier).cancelOrder(order.id!);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إلغاء الطلب وإرجاع المخزون')),
      );
      return;
    }

    if (order.status == OrderStatus.cancelled && newStatus.hasStockDeducted) {
      final details =
          await ref.read(orderRepositoryProvider).getOrderDetails(order.id!);
      if (details != null && context.mounted) {
        final shortages = await ref
            .read(orderRepositoryProvider)
            .checkStockAvailability(details.items);
        if (shortages.isNotEmpty && context.mounted) {
          final proceed =
              await showStockShortageWarningDialog(context, shortages);
          if (!proceed) return;
        }
      }
    }

    final oldStatus = order.status;
    await ref.read(ordersProvider.notifier).changeStatus(order.id!, newStatus);
    if (!context.mounted) return;
    showUndoSnackBar(
      context,
      message: 'تم تغيير حالة الطلب #${order.id} إلى "${newStatus.arabicLabel}"',
      onUndo: () {
        ref.read(ordersProvider.notifier).changeStatus(order.id!, oldStatus);
      },
    );
  }

  /// عند الضغط المطول على الطلب تظهر نافذة لنقله إلى طلب منتهي (تم التسليم)
  Future<void> _handleLongPressToDelivered(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
  ) async {
    if (order.id == null) return;
    if (order.status == OrderStatus.delivered) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('هذا الطلب منتهي (تم التسليم) بالفعل'),
        ),
      );
      return;
    }

    final confirmed = await showConfirmDialog(
      context,
      title: 'نقل الطلب إلى طلب منتهي',
      message:
          'هل تريد نقل طلب "${order.customerName}" (#${order.id}) إلى الطلبات المنتهية (تم التسليم)؟',
      confirmText: 'نقل إلى منتهي',
      isDestructive: false,
    );
    if (!confirmed || !context.mounted) return;

    await _changeStatusWithFeedback(
      context,
      ref,
      order,
      OrderStatus.delivered,
    );
  }
}
