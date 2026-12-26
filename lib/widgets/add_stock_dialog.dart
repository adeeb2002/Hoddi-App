import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../models/enums.dart';
import '../models/product.dart';

/// نتيجة مربع حوار إضافة كمية للمخزون
class AddStockResult {
  final int quantity;
  final String note;

  const AddStockResult({required this.quantity, required this.note});
}

/// مربع حوار لإدخال عدد القطع المستلمة لمقاس محدد مع ملاحظة
Future<AddStockResult?> showAddStockDialog(
  BuildContext context, {
  required Product product,
  required HoodieSize size,
}) async {
  final qtyController = TextEditingController();
  final noteController = TextEditingController(text: 'وصول شحنة جديدة');
  final formKey = GlobalKey<FormState>();

  final result = await showDialog<AddStockResult>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('إضافة كمية - مقاس ${size.label}'),
      content: Form(
        key: formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${product.name} (${product.color})',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              'الكمية الحالية: ${product.qtyForSize(size)}',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: qtyController,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'عدد القطع المستلمة',
                hintText: 'مثال: 10',
              ),
              validator: (val) {
                final parsed = AppFormatters.tryParseInt(val);
                if (parsed == null || parsed <= 0) {
                  return 'أدخل عدداً صحيحاً أكبر من صفر';
                }
                if (parsed > 100000) {
                  return 'الكمية كبيرة جداً';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: noteController,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'ملاحظة الحركة',
                hintText: 'مثل: وصول شحنة جديدة',
                counterText: '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () {
            if (!formKey.currentState!.validate()) return;
            Navigator.of(ctx).pop(
              AddStockResult(
                quantity: AppFormatters.tryParseInt(qtyController.text)!,
                note: noteController.text.trim(),
              ),
            );
          },
          child: const Text('إضافة للمخزون'),
        ),
      ],
    ),
  );

  qtyController.dispose();
  noteController.dispose();
  return result;
}
