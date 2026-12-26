import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/enums.dart';
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/payment.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'inventory_provider.dart';

/// نص البحث في الطلبات (بالاسم أو رقم الهاتف)
final ordersSearchProvider = StateProvider<String>((ref) => '');

/// مزود قائمة الطلبات وجميع العمليات المرتبطة بها
class OrdersNotifier extends AsyncNotifier<List<ShopOrder>> {
  @override
  Future<List<ShopOrder>> build() async {
    return ref.watch(orderRepositoryProvider).getAllOrders();
  }

  Future<void> refresh({int? updatedOrderId}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(orderRepositoryProvider).getAllOrders(),
    );
    if (updatedOrderId != null) {
      ref.invalidate(orderDetailsProvider(updatedOrderId));
    }
    // تحديث المخزون ولوحة التحكم بعد أي عملية تؤثر على الطلبات أو المخزون
    ref.invalidate(productsProvider);
    ref.invalidate(stockMovementsProvider);
    ref.invalidate(soldOutSizesProvider);
    ref.invalidate(lowStockSizesProvider);
    ref.invalidate(dashboardStatsProvider);
  }

  Future<int> createOrder({
    required String customerName,
    required String customerPhone,
    String customerAddress = '',
    required DateTime orderDate,
    required DateTime expectedDeliveryDate,
    required List<OrderItem> items,
    double initialDeposit = 0,
    String notes = '',
  }) async {
    final id = await ref.read(orderRepositoryProvider).createOrder(
          customerName: customerName,
          customerPhone: customerPhone,
          customerAddress: customerAddress,
          orderDate: orderDate,
          expectedDeliveryDate: expectedDeliveryDate,
          items: items,
          initialDeposit: initialDeposit,
          notes: notes,
        );
    await refresh(updatedOrderId: id);
    return id;
  }

  Future<void> updateOrder({
    required int orderId,
    required String customerName,
    required String customerPhone,
    String? customerAddress,
    required DateTime orderDate,
    required DateTime expectedDeliveryDate,
    required List<OrderItem> newItems,
    required String notes,
    double? customTotalPrice,
    List<Payment>? updatedPayments,
  }) async {
    await ref.read(orderRepositoryProvider).updateOrder(
          orderId: orderId,
          customerName: customerName,
          customerPhone: customerPhone,
          customerAddress: customerAddress,
          orderDate: orderDate,
          expectedDeliveryDate: expectedDeliveryDate,
          newItems: newItems,
          notes: notes,
          customTotalPrice: customTotalPrice,
          updatedPayments: updatedPayments,
        );
    await refresh(updatedOrderId: orderId);
  }

  Future<void> addItemsToOrder({
    required int orderId,
    required List<OrderItem> newItems,
  }) async {
    await ref.read(orderRepositoryProvider).addItemsToOrder(
          orderId: orderId,
          newItems: newItems,
        );
    await refresh(updatedOrderId: orderId);
  }

  Future<void> addExtraCharge({
    required int orderId,
    required double amount,
    required String reason,
  }) async {
    await ref.read(orderRepositoryProvider).addExtraCharge(
          orderId: orderId,
          amount: amount,
          reason: reason,
        );
    await refresh(updatedOrderId: orderId);
  }

  Future<void> recordPayment({
    required int orderId,
    required double amount,
    required DateTime paymentDate,
    String note = '',
  }) async {
    await ref.read(orderRepositoryProvider).recordPayment(
          orderId: orderId,
          amount: amount,
          paymentDate: paymentDate,
          note: note,
        );
    await refresh(updatedOrderId: orderId);
  }

  Future<void> postponeOrder({
    required int orderId,
    required DateTime newDeliveryDate,
    required String reason,
  }) async {
    await ref.read(orderRepositoryProvider).postponeOrder(
          orderId: orderId,
          newDeliveryDate: newDeliveryDate,
          reason: reason,
        );
    await refresh(updatedOrderId: orderId);
  }

  Future<void> cancelOrder(int orderId, {String reason = ''}) async {
    await ref.read(orderRepositoryProvider).cancelOrder(orderId, reason: reason);
    await refresh(updatedOrderId: orderId);
  }

  Future<void> changeStatus(int orderId, OrderStatus newStatus) async {
    await ref.read(orderRepositoryProvider).changeStatus(orderId, newStatus);
    await refresh(updatedOrderId: orderId);
  }

  Future<void> deleteOrder(int orderId) async {
    await ref.read(orderRepositoryProvider).deleteOrder(orderId);
    await refresh();
  }
}

final ordersProvider = AsyncNotifierProvider<OrdersNotifier, List<ShopOrder>>(
  OrdersNotifier.new,
);

/// مزود تفاصيل طلب محدد
final orderDetailsProvider =
    FutureProvider.family<OrderDetails?, int>((ref, orderId) async {
  return ref.watch(orderRepositoryProvider).getOrderDetails(orderId);
});

/// الطلبات المصفاة حسب البحث النصي (الاسم أو الهاتف أو العنوان أو رقم الطلب)
final searchedOrdersProvider = Provider<AsyncValue<List<ShopOrder>>>((ref) {
  final ordersAsync = ref.watch(ordersProvider);
  final query = ref.watch(ordersSearchProvider).trim().toLowerCase();

  return ordersAsync.whenData((orders) {
    if (query.isEmpty) return orders;
    return orders.where((o) {
      return o.customerName.toLowerCase().contains(query) ||
          o.customerPhone.toLowerCase().contains(query) ||
          o.customerAddress.toLowerCase().contains(query) ||
          '${o.id ?? ''}'.contains(query);
    }).toList();
  });
});

/// الطلبات المستحقة للتسليم (الطلبات النشطة مرتبة تصاعدياً حسب موعد التسليم)
final dueOutOrdersProvider = Provider<AsyncValue<List<ShopOrder>>>((ref) {
  final ordersAsync = ref.watch(ordersProvider);
  return ordersAsync.whenData((orders) {
    final active = orders.where((o) => o.status.isActive).toList();
    active.sort(
      (a, b) => a.expectedDeliveryDate.compareTo(b.expectedDeliveryDate),
    );
    return active;
  });
});
