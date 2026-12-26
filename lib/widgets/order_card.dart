import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/enums.dart';
import '../models/order.dart';
import 'app_image.dart';
import 'stock_badge.dart';

/// بطاقة عرض الطلب في قوائم الطلبات والطلبات المستحقة
class OrderCard extends StatelessWidget {
  final ShopOrder order;
  final String currencySymbol;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final void Function(OrderStatus newStatus) onStatusSelected;

  const OrderCard({
    super.key,
    required this.order,
    required this.currencySymbol,
    required this.onTap,
    this.onLongPress,
    required this.onStatusSelected,
  });

  @override
  Widget build(BuildContext context) {
    final overdue = order.isOverdue;
    final rem = order.remainingBalance;
    final hasAddress = order.customerAddress.trim().isNotEmpty;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: overdue
              ? AppTheme.dangerColor.withValues(alpha: 0.7)
              : Theme.of(context).dividerColor.withValues(alpha: 0.25),
          width: overdue ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // الصف العلوي: اسم صاحب الطلب + شارة الحالة (بعرض البطاقة الكامل لمنع أي ازدحام)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      '#${order.id ?? ''}  ${order.customerName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PopupMenuButton<OrderStatus>(
                    tooltip: 'تغيير الحالة',
                    onSelected: onStatusSelected,
                    itemBuilder: (ctx) => OrderStatus.values
                        .map(
                          (s) => PopupMenuItem(
                            value: s,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 10,
                                  color: orderStatusColor(s),
                                ),
                                const SizedBox(width: 8),
                                Text(s.arabicLabel),
                              ],
                            ),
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
              // الصف الأوسط: صورة الهودي المرفق في الطلب + الهاتف + مكان التوصيل + ملخص القطع
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GestureDetector(
                    onTap: () => showImagePreviewDialog(
                      context,
                      localPath: order.previewImagePath,
                      remoteUrl: order.previewImageUrl,
                      title: 'صورة الهودي - ${order.customerName}',
                    ),
                    child: AppImage(
                      localPath: order.previewImagePath,
                      remoteUrl: order.previewImageUrl,
                      width: 60,
                      height: 60,
                      borderRadius: BorderRadius.circular(12),
                      fallbackIcon: Icons.checkroom_rounded,
                      fallbackIconSize: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${order.customerPhone}  •  ${order.totalPieces} قطعة',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 15,
                              color: hasAddress
                                  ? Theme.of(context).colorScheme.primary
                                  : Colors.grey,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                hasAddress
                                    ? order.customerAddress
                                    : 'لم يُحدد مكان التوصيل',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: hasAddress
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                  color: hasAddress
                                      ? Theme.of(context).colorScheme.onSurface
                                      : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (order.itemsSummary.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            order.itemsSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // التواريخ والسعر
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_outlined,
                          size: 16,
                          color: overdue ? AppTheme.dangerColor : Colors.grey,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'التسليم: ${AppFormatters.date(order.expectedDeliveryDate)}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight:
                                  overdue ? FontWeight.w700 : FontWeight.w500,
                              color: overdue ? AppTheme.dangerColor : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    AppFormatters.money(order.totalPrice, currencySymbol),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // المدفوع والمتبقي + أزرار الاتصال والواتساب
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'المدفوع: ${AppFormatters.money(order.paidAmount, currencySymbol)}  |  '
                      'المتبقي: ${AppFormatters.money(rem, currencySymbol)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: rem > 0
                            ? AppTheme.warningColor
                            : AppTheme.successColor,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.phone_outlined, size: 20),
                    tooltip: 'اتصال مباشر',
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      final ok =
                          await AppFormatters.callPhone(order.customerPhone);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('تعذر فتح تطبيق الاتصال لهذا الرقم'),
                          ),
                        );
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.chat_outlined,
                      size: 20,
                      color: Colors.green,
                    ),
                    tooltip: 'مراسلة واتساب',
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      final ok = await AppFormatters.openWhatsApp(
                        order.customerPhone,
                        message:
                            'مرحباً ${order.customerName}، بخصوص طلبك رقم #${order.id ?? ''} من متجر الهوديز والتطريز.',
                      );
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('تعذر فتح واتساب لهذا الرقم'),
                          ),
                        );
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
