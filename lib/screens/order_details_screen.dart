import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/image_storage.dart';
import '../models/enums.dart';
import '../models/order.dart';
import '../models/order_item.dart';
import '../models/product.dart';
import '../providers/database_provider.dart';
import '../providers/orders_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/app_image.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/stock_badge.dart';
import 'order_form_screen.dart';

/// شاشة تفاصيل الطلب الكاملة مع جميع العمليات المالية والمخزنية والخط الزمني
class OrderDetailsScreen extends ConsumerWidget {
  final int orderId;

  const OrderDetailsScreen({super.key, required this.orderId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detailsAsync = ref.watch(orderDetailsProvider(orderId));
    final currency = ref.watch(settingsProvider).currencySymbol;

    return Scaffold(
      appBar: AppBar(
        title: Text('تفاصيل الطلب #$orderId'),
        actions: [
          if (detailsAsync.valueOrNull != null)
            PopupMenuButton<String>(
              onSelected: (action) {
                final details = detailsAsync.valueOrNull!;
                if (action == 'edit') {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => OrderFormScreen(existingDetails: details),
                    ),
                  );
                } else if (action == 'cancel') {
                  _handleCancelOrder(context, ref, details.order);
                } else if (action == 'delete') {
                  _handleDeleteOrder(context, ref, details.order);
                }
              },
              itemBuilder: (ctx) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined, size: 18),
                      SizedBox(width: 8),
                      Text('تعديل الطلب'),
                    ],
                  ),
                ),
                if (detailsAsync.valueOrNull!.order.status !=
                    OrderStatus.cancelled)
                  const PopupMenuItem(
                    value: 'cancel',
                    child: Row(
                      children: [
                        Icon(
                          Icons.cancel_outlined,
                          color: Colors.orange,
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Text('إلغاء الطلب وإرجاع المخزون'),
                      ],
                    ),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline, color: Colors.red, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'حذف نهائي',
                        style: TextStyle(color: Colors.red),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: detailsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('خطأ: $err')),
        data: (details) {
          if (details == null) {
            return const Center(child: Text('الطلب غير موجود أو تم حذفه.'));
          }

          final order = details.order;
          final overdue = order.isOverdue;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // بطاقة معلومات الزبون والحالة والاتصال
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  order.customerName,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  order.customerPhone,
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.location_on_outlined,
                                      size: 16,
                                      color: order.customerAddress
                                              .trim()
                                              .isNotEmpty
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                          : Colors.grey,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        order.customerAddress.trim().isNotEmpty
                                            ? order.customerAddress
                                            : 'لم يُحدد مكان التوصيل',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: order.customerAddress
                                                  .trim()
                                                  .isNotEmpty
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                          color: order.customerAddress
                                                  .trim()
                                                  .isNotEmpty
                                              ? null
                                              : Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<OrderStatus>(
                            onSelected: (s) =>
                                _handleStatusChange(context, ref, order, s),
                            itemBuilder: (ctx) => OrderStatus.values
                                .map(
                                  (s) => PopupMenuItem(
                                    value: s,
                                    child: Text(s.arabicLabel),
                                  ),
                                )
                                .toList(),
                            child: OrderStatusChip(
                              status: order.status,
                              isOverdue: overdue,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'تاريخ الطلب: ${AppFormatters.date(order.orderDate)}',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              'موعد التسليم: ${AppFormatters.date(order.expectedDeliveryDate)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: overdue
                                    ? FontWeight.w700
                                    : FontWeight.normal,
                                color: overdue ? AppTheme.dangerColor : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (order.notes.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'ملاحظات: ${order.notes}',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  AppFormatters.callPhone(order.customerPhone),
                              icon: const Icon(Icons.phone_outlined),
                              label: const Text('اتصال'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => AppFormatters.openWhatsApp(
                                order.customerPhone,
                                message:
                                    'مرحباً ${order.customerName}، بخصوص طلبك رقم #${order.id} من متجر الهوديز والتطريز.',
                              ),
                              icon: const Icon(
                                Icons.chat_outlined,
                                color: Colors.green,
                              ),
                              label: const Text('واتساب'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // أزرار العمليات السريعة على الطلب
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (order.status != OrderStatus.cancelled)
                    FilledButton.tonalIcon(
                      onPressed: () => _handleAddItems(context, ref, order),
                      icon: const Icon(Icons.add_box_outlined, size: 18),
                      label: const Text('إضافة قطع'),
                    ),
                  if (order.status != OrderStatus.cancelled)
                    FilledButton.tonalIcon(
                      onPressed: () => _handleAddExtra(context, ref, order),
                      icon: const Icon(Icons.add_circle_outline, size: 18),
                      label: const Text('مبلغ إضافي'),
                    ),
                  if (order.status != OrderStatus.cancelled)
                    FilledButton.tonalIcon(
                      onPressed: () => _handleRecordPayment(context, ref, order),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('تسجيل دفعة'),
                    ),
                  if (order.status.isActive)
                    FilledButton.tonalIcon(
                      onPressed: () => _handlePostpone(context, ref, order),
                      icon: const Icon(Icons.event_repeat_outlined, size: 18),
                      label: const Text('تأجيل الطلب'),
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // الملخص المالي
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'الملخص المالي',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _financeRow(
                        'قيمة القطع:',
                        AppFormatters.money(details.itemsTotal, currency),
                      ),
                      _financeRow(
                        'الرسوم والمبالغ الإضافية:',
                        AppFormatters.money(details.extrasTotal, currency),
                      ),
                      if ((order.totalPrice -
                                  (details.itemsTotal + details.extrasTotal))
                              .abs() >=
                          0.01)
                        _financeRow(
                          'تعديل يدوي على السعر:',
                          AppFormatters.money(
                            order.totalPrice -
                                (details.itemsTotal + details.extrasTotal),
                            currency,
                          ),
                          color: AppTheme.primaryColor,
                        ),
                      const Divider(),
                      _financeRow(
                        'الإجمالي النهائي:',
                        AppFormatters.money(order.totalPrice, currency),
                        bold: true,
                      ),
                      _financeRow(
                        'إجمالي المدفوع:',
                        AppFormatters.money(order.paidAmount, currency),
                        color: AppTheme.successColor,
                      ),
                      _financeRow(
                        'المتبقي على الزبون:',
                        AppFormatters.money(order.remainingBalance, currency),
                        bold: true,
                        color: order.remainingBalance > 0
                            ? AppTheme.dangerColor
                            : AppTheme.successColor,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // القطع المطلوبة
              const Text(
                'القطع المطلوبة',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ...details.items.map(
                (item) {
                  final localImg =
                      item.designImagePath ?? item.productImagePath;
                  final remoteImg =
                      item.designImageUrl ?? item.productImageUrl;
                  final hasImg = (localImg != null && localImg.isNotEmpty) ||
                      (remoteImg != null && remoteImg.isNotEmpty);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: hasImg
                          ? GestureDetector(
                              onTap: () => showImagePreviewDialog(
                                context,
                                localPath: localImg,
                                remoteUrl: remoteImg,
                                title:
                                    '${item.productName} (${item.productColor})',
                              ),
                              child: AppImage(
                                localPath: localImg,
                                remoteUrl: remoteImg,
                                width: 48,
                                height: 48,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            )
                          : CircleAvatar(child: Text(item.size.label)),
                      title: Text(
                        '${item.productName} (${item.productColor}) — مقاس ${item.size.label}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'الكمية: ${item.quantity} × ${AppFormatters.money(item.unitPrice, currency)} = ${AppFormatters.money(item.lineTotal, currency)}',
                          ),
                          if (item.embroideryDescription.isNotEmpty)
                            Text('التطريز: ${item.embroideryDescription}'),
                        ],
                      ),
                    ),
                  );
                },
              ),

              // الرسوم والمبالغ الإضافية (تظهر كبند منفصل واضح)
              if (details.extras.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'الرسوم والمبالغ الإضافية',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                ...details.extras.map(
                  (extra) => Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      leading: const Icon(
                        Icons.add_circle_outline,
                        color: AppTheme.primaryColor,
                      ),
                      title: Text(
                        extra.reason,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(AppFormatters.dateTime(extra.createdAt)),
                      trailing: Text(
                        '+ ${AppFormatters.money(extra.amount, currency)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppTheme.primaryColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ],

              // سجل الدفعات
              const SizedBox(height: 12),
              const Text(
                'الدفعات المالية',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (details.payments.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text('لا توجد دفعات مسجلة حتى الآن.'),
                  ),
                )
              else
                ...details.payments.map(
                  (p) => Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      leading: const Icon(
                        Icons.payments_outlined,
                        color: AppTheme.successColor,
                      ),
                      title: Text(
                        AppFormatters.money(p.amount, currency),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppTheme.successColor,
                        ),
                      ),
                      subtitle: Text(
                        p.note.isEmpty
                            ? AppFormatters.date(p.paymentDate)
                            : '${AppFormatters.date(p.paymentDate)} • ${p.note}',
                      ),
                    ),
                  ),
                ),

              // سجل التأجيلات السابقة
              if (details.postponements.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'سجل التأجيلات السابقة',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                ...details.postponements.map(
                  (post) => Card(
                    color: AppTheme.warningColor.withValues(alpha: 0.08),
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      leading: const Icon(
                        Icons.event_repeat,
                        color: AppTheme.warningColor,
                      ),
                      title: Text(post.description),
                      subtitle: Text(AppFormatters.dateTime(post.createdAt)),
                    ),
                  ),
                ),
              ],

              // الخط الزمني الكامل للطلب
              const SizedBox(height: 14),
              const Text(
                'الخط الزمني للطلب',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: details.history.map((h) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              margin: const EdgeInsets.only(top: 4),
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    h.actionType.arabicLabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  Text(h.description),
                                  Text(
                                    AppFormatters.dateTime(h.createdAt),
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
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  Widget _financeRow(
    String label,
    String value, {
    bool bold = false,
    Color? color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleStatusChange(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
    OrderStatus newStatus,
  ) async {
    if (order.id == null || order.status == newStatus) return;
    if (newStatus == OrderStatus.cancelled) {
      await _handleCancelOrder(context, ref, order);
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
      message: 'تم تغيير الحالة إلى "${newStatus.arabicLabel}"',
      onUndo: () {
        ref.read(ordersProvider.notifier).changeStatus(order.id!, oldStatus);
      },
    );
  }

  Future<void> _handleCancelOrder(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'إلغاء الطلب',
      message:
          'هل أنت متأكد من إلغاء هذا الطلب؟\nسيتم إرجاع جميع القطع إلى المخزون تلقائياً واستبعاد الطلب من إجمالي المبيعات النشطة.',
      confirmText: 'تأكيد الإلغاء',
    );
    if (!confirmed || order.id == null) return;
    await ref.read(ordersProvider.notifier).cancelOrder(order.id!);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم إلغاء الطلب وإرجاع المخزون بنجاح')),
    );
  }

  Future<void> _handleDeleteOrder(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
  ) async {
    final willRestore = order.status != OrderStatus.delivered &&
        order.status != OrderStatus.cancelled;
    final confirmed = await showConfirmDialog(
      context,
      title: 'حذف الطلب نهائياً',
      message: willRestore
          ? 'سيتم حذف الطلب وسجله نهائياً، مع إرجاع القطع إلى المخزون لأن الطلب لم يُسلم بعد.'
          : 'سيتم حذف الطلب وسجله نهائياً من قاعدة البيانات.',
      confirmText: 'حذف نهائي',
    );
    if (!confirmed || order.id == null) return;
    await ref.read(ordersProvider.notifier).deleteOrder(order.id!);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حذف الطلب نهائياً')),
    );
  }

  Future<void> _handleAddItems(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
  ) async {
    final products = await ref.read(inventoryRepositoryProvider).getAllProducts();
    if (!context.mounted) return;
    if (products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد منتجات في المخزون.')),
      );
      return;
    }

    Product selectedProduct = products.first;
    HoodieSize selectedSize = HoodieSize.m;
    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController(
      text: selectedProduct.sellingPrice.toString(),
    );
    final embCtrl = TextEditingController();
    String? designImg;
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('إضافة قطعة جديدة للطلب'),
          content: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: selectedProduct.id,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'الهودي'),
                    items: products
                        .map(
                          (p) => DropdownMenuItem<int>(
                            value: p.id,
                            child: Text('${p.name} (${p.color})'),
                          ),
                        )
                        .toList(),
                    onChanged: (id) {
                      final found = products.firstWhere((p) => p.id == id);
                      setDlgState(() {
                        selectedProduct = found;
                        priceCtrl.text = found.sellingPrice.toString();
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<HoodieSize>(
                    initialValue: selectedSize,
                    decoration: InputDecoration(
                      labelText:
                          'المقاس (متوفر: ${selectedProduct.qtyForSize(selectedSize)})',
                    ),
                    items: HoodieSize.values
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(
                              '${s.label} (متوفر: ${selectedProduct.qtyForSize(s)})',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (s) {
                      if (s != null) setDlgState(() => selectedSize = s);
                    },
                  ),
                  const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration:
                                const InputDecoration(labelText: 'الكمية'),
                            validator: (v) {
                              final n = AppFormatters.tryParseInt(v);
                              if (n == null || n <= 0) return 'غير صالح';
                              if (n > 100000) return 'كبير جداً';
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextFormField(
                            controller: priceCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration:
                                const InputDecoration(labelText: 'سعر الوحدة'),
                            validator: (v) {
                              final d = AppFormatters.tryParseDouble(v);
                              if (d == null || d < 0) return 'غير صالح';
                              if (d > 10000000) return 'كبير جداً';
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: embCtrl,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        labelText: 'وصف التطريز',
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final saved =
                                  await LocalImageStorage.pickAndSaveImage(
                                source: ImageSource.gallery,
                                folder: 'designs',
                              );
                              if (saved != null) {
                                setDlgState(() => designImg = saved);
                              }
                            },
                            icon: const Icon(Icons.photo_library_outlined),
                            label: Text(
                              designImg == null ? 'المعرض' : 'تغيير الصورة',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final saved =
                                  await LocalImageStorage.pickAndSaveImage(
                                source: ImageSource.camera,
                                folder: 'designs',
                              );
                              if (saved != null) {
                                setDlgState(() => designImg = saved);
                              }
                            },
                            icon: const Icon(Icons.camera_alt_outlined),
                            label: const Text('الكاميرا'),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('إضافة للطلب'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && context.mounted && order.id != null) {
      final parsedQty = AppFormatters.tryParseInt(qtyCtrl.text) ?? 1;
      final parsedPrice =
          AppFormatters.tryParseDouble(priceCtrl.text) ?? selectedProduct.sellingPrice;
      final newItem = OrderItem(
        productId: selectedProduct.id,
        productName: selectedProduct.name,
        productColor: selectedProduct.color,
        size: selectedSize,
        quantity: parsedQty,
        embroideryDescription: embCtrl.text.trim(),
        designImagePath: designImg,
        unitPrice: parsedPrice,
        unitCost: selectedProduct.costPrice,
      );

      try {
        if (order.status.hasStockDeducted) {
          final shortages = await ref
              .read(orderRepositoryProvider)
              .checkStockAvailability([newItem]);
          if (shortages.isNotEmpty && context.mounted) {
            final proceed =
                await showStockShortageWarningDialog(context, shortages);
            if (!proceed) {
              qtyCtrl.dispose();
              priceCtrl.dispose();
              embCtrl.dispose();
              return;
            }
          }
        }

        await ref.read(ordersProvider.notifier).addItemsToOrder(
              orderId: order.id!,
              newItems: [newItem],
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تمت إضافة القطعة وتحديث إجمالي الطلب')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('تعذر إضافة القطعة: $e')),
          );
        }
      }
    }

    qtyCtrl.dispose();
    priceCtrl.dispose();
    embCtrl.dispose();
  }

  Future<void> _handleAddExtra(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
  ) async {
    final amountCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('زيادة سعر الطلب (مبلغ إضافي)'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'المبلغ الإضافي *',
                  hintText: 'مثال: 25',
                ),
                validator: (v) {
                  final d = AppFormatters.tryParseDouble(v);
                  if (d == null || d <= 0) return 'أدخل مبلغاً أكبر من صفر';
                  if (d > 10000000) return 'المبلغ يتجاوز الحد المسموح';
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: reasonCtrl,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'السبب *',
                  hintText: 'مثل: تطريز إضافي أو رسوم توصيل',
                  counterText: '',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'يرجى كتابة سبب الزيادة'
                    : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(ctx).pop(true);
            },
            child: const Text('إضافة للسعر'),
          ),
        ],
      ),
    );

    if (confirmed == true && order.id != null) {
      final parsedAmount = AppFormatters.tryParseDouble(amountCtrl.text);
      if (parsedAmount != null) {
        try {
          await ref.read(ordersProvider.notifier).addExtraCharge(
                orderId: order.id!,
                amount: parsedAmount,
                reason: reasonCtrl.text.trim(),
              );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تمت إضافة المبلغ الإضافي وتحديث المتبقي'),
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('تعذر إضافة المبلغ: $e')),
            );
          }
        }
      }
    }

    amountCtrl.dispose();
    reasonCtrl.dispose();
  }

  Future<void> _handleRecordPayment(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
  ) async {
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    DateTime selectedDate = DateTime.now();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('تسجيل دفعة مالية'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'قيمة الدفعة *',
                    hintText:
                        'المتبقي الحالي: ${order.remainingBalance.toStringAsFixed(0)}',
                  ),
                  validator: (v) {
                    final d = AppFormatters.tryParseDouble(v);
                    if (d == null || d <= 0) return 'أدخل مبلغاً أكبر من صفر';
                    if (d > 10000000) return 'المبلغ يتجاوز الحد المسموح';
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: selectedDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                      locale: const Locale('ar'),
                    );
                    if (picked != null) {
                      setDlgState(() => selectedDate = picked);
                    }
                  },
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text('التاريخ: ${AppFormatters.date(selectedDate)}'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: noteCtrl,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظة (اختياري)',
                    hintText: 'مثل: دفعة ثانية نقداً',
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('تسجيل الدفعة'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && order.id != null) {
      final parsedAmount = AppFormatters.tryParseDouble(amountCtrl.text);
      if (parsedAmount != null) {
        try {
          await ref.read(ordersProvider.notifier).recordPayment(
                orderId: order.id!,
                amount: parsedAmount,
                paymentDate: selectedDate,
                note: noteCtrl.text.trim(),
              );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تم تسجيل الدفعة وتحديث الرصيد المتبقي'),
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('تعذر تسجيل الدفعة: $e')),
            );
          }
        }
      }
    }

    amountCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _handlePostpone(
    BuildContext context,
    WidgetRef ref,
    ShopOrder order,
  ) async {
    DateTime newDate = order.expectedDeliveryDate.add(const Duration(days: 3));
    final reasonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('تأجيل موعد التسليم'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: newDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                      locale: const Locale('ar'),
                    );
                    if (picked != null) {
                      setDlgState(() => newDate = picked);
                    }
                  },
                  icon: const Icon(Icons.event_outlined),
                  label: Text(
                    'الموعد الجديد: ${AppFormatters.date(newDate)}',
                  ),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: reasonCtrl,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'سبب التأجيل *',
                    hintText: 'مثل: طلب الزبون التأجيل / انتظار خيوط تطريز',
                    counterText: '',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'يرجى كتابة سبب التأجيل'
                      : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.of(ctx).pop(true);
              },
              child: const Text('تأكيد التأجيل'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && order.id != null) {
      await ref.read(ordersProvider.notifier).postponeOrder(
            orderId: order.id!,
            newDeliveryDate: newDate,
            reason: reasonCtrl.text.trim(),
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم تأجيل الطلب وحفظه في السجل')),
        );
      }
    }

    reasonCtrl.dispose();
  }
}
