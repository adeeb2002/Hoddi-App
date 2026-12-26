import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../models/enums.dart';

/// دوال مساعدة لألوان حالة المخزون وحالات الطلب
Color stockStatusColor(int quantity, int threshold) {
  if (quantity <= 0) return AppTheme.dangerColor;
  if (quantity <= threshold) return AppTheme.warningColor;
  return AppTheme.successColor;
}

String stockStatusText(int quantity, int threshold) {
  if (quantity <= 0) return 'نفذ';
  if (quantity <= threshold) return 'منخفض';
  return 'متوفر';
}

Color orderStatusColor(OrderStatus status) {
  switch (status) {
    case OrderStatus.newOrder:
      return Colors.blue;
    case OrderStatus.inEmbroidery:
      return Colors.purple;
    case OrderStatus.readyForDelivery:
      return Colors.teal;
    case OrderStatus.delivered:
      return AppTheme.successColor;
    case OrderStatus.postponed:
      return AppTheme.warningColor;
    case OrderStatus.cancelled:
      return AppTheme.dangerColor;
  }
}

/// شارة ملونة لحالة الطلب
class OrderStatusChip extends StatelessWidget {
  final OrderStatus status;
  final bool isOverdue;

  const OrderStatusChip({
    super.key,
    required this.status,
    this.isOverdue = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isOverdue ? AppTheme.dangerColor : orderStatusColor(status);
    final label = isOverdue ? '${status.arabicLabel} (متأخر)' : status.arabicLabel;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
