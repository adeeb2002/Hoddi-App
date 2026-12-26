import 'package:flutter/material.dart';

import '../data/order_repository.dart';

/// مربع حوار تأكيد عربي موحد لعمليات الحذف والإلغاء والاستعادة
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = 'تأكيد',
  String cancelText = 'إلغاء',
  bool isDestructive = true,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(
            isDestructive ? Icons.warning_amber_rounded : Icons.help_outline,
            color: isDestructive ? Colors.red : Theme.of(ctx).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(title)),
        ],
      ),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelText),
        ),
        FilledButton(
          style: isDestructive
              ? FilledButton.styleFrom(backgroundColor: Colors.red)
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmText),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// تحذير نقص المخزون مع خيار المتابعة على أي حال
Future<bool> showStockShortageWarningDialog(
  BuildContext context,
  List<StockShortage> shortages,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.inventory_2_outlined, color: Colors.orange),
          SizedBox(width: 8),
          Expanded(child: Text('تنبيه: الكمية تتجاوز المخزون')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'القطع التالية لا تتوفر بالكمية المطلوبة في المخزون حالياً:',
            ),
            const SizedBox(height: 10),
            ...shortages.map(
              (s) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '• ${s.productName} (${s.productColor}) - مقاس ${s.size.label}: '
                  'المطلوب ${s.requestedQty}، المتوفر ${s.availableQty < 0 ? 0 : s.availableQty}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text('هل تريد متابعة الحفظ وخصم الكمية على أي حال؟'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('تعديل الكميات'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.orange.shade700),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('متابعة على أي حال'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// إظهار SnackBar مع زر تراجع لعمليات بسيطة
void showUndoSnackBar(
  BuildContext context, {
  required String message,
  required VoidCallback onUndo,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'تراجع',
          onPressed: onUndo,
        ),
      ),
    );
}
